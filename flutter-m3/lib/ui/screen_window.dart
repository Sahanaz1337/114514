import 'dart:async';
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/screen_windows.dart';
import '../core/monitor.dart';
import '../native/native_frame_channel.dart';
import '../theme/app_theme.dart';
import 'empty_state.dart';
import 'monitor_surface.dart';
import 'screen_artwork.dart';
import 'windows_chrome.dart';

class ScreenWindow extends StatefulWidget {
  const ScreenWindow({super.key, required this.arguments});

  final ScreenWindowArguments arguments;

  @override
  State<ScreenWindow> createState() => _ScreenWindowState();
}

class _ScreenWindowState extends State<ScreenWindow> {
  late final _host = WindowController.fromWindowId(widget.arguments.hostId);
  late final _messenger = GlobalKey<ScaffoldMessengerState>();
  Timer? _poll;
  bool _polling = false;
  MonitorInfo? _monitor;
  int? _revision;
  ui.Image? _frame;
  NativeFrameReader? _nativeReader;
  bool _paused = false;
  bool _preview = false;
  // Default is safe local drag replay; live PostMessage is opt-in.
  bool _liveMessageMode = false;
  String? _issue;

  bool _onEmergencyRelease(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      unawaited(_send('screenCancel', {}));
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onEmergencyRelease);
    _refresh();
    // Render fresh native/GDI frames at up to ~12.5 Hz. _polling prevents
    // overlapping IPC and the 3-second timeout still applies.
    _poll = Timer.periodic(const Duration(milliseconds: 80), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_polling) return;
    _polling = true;
    try {
      final state = await _host.invokeMethod<Map<dynamic, dynamic>>(
        'screenState',
        {'id': widget.arguments.monitorId, 'revision': _revision},
      ).timeout(const Duration(seconds: 3));
      if (!mounted || state == null) return;
      final info = state['monitor'] as Map<dynamic, dynamic>?;
      final monitor = info == null
          ? null
          : MonitorInfo(
              id: info['id'] as String,
              left: info['left'] as int,
              top: info['top'] as int,
              width: info['width'] as int,
              height: info['height'] as int,
              primary: false,
            );
      final paused = state['paused'] as bool;
      final preview = state['preview'] as bool;
      final liveMessageMode = state['liveMessageMode'] as bool? ?? false;
      final issue = state['issue'] as String?;
      final revision = state['revision'] as int?;
      if (monitor == _monitor &&
          paused == _paused &&
          preview == _preview &&
          liveMessageMode == _liveMessageMode &&
          issue == _issue &&
          revision == _revision) {
        return;
      }

      final oldFrame = _frame;
      final sharedName = state['sharedName'] as String?;
      Uint8List? data = state['data'] as Uint8List?;
      int? nativeWidth;
      int? nativeHeight;
      if (sharedName != null) {
        if (_nativeReader?.name != sharedName) {
          _nativeReader?.dispose();
          _nativeReader = NativeFrameReader.tryOpen(sharedName);
        }
        if (_nativeReader == null) {
          _recordRefreshFailure('Rust 原生共享画面不可用，请检查 DLL');
          return;
        }
        final sample = _nativeReader!.read();
        if (sample == null) {
          // Writer may not yet have published the first image. Keep the last
          // good frame and retry the same revision on the next poll.
          return;
        }
        data = sample.pixels;
        nativeWidth = sample.width;
        nativeHeight = sample.height;
      } else if (data != null && _nativeReader != null) {
        _nativeReader?.dispose();
        _nativeReader = null;
      }
      ui.Image? nextFrame = revision == null ? null : oldFrame;
      if (data != null) {
        final width = nativeWidth ?? state['width'] as int;
        final height = nativeHeight ?? state['height'] as int;
        // Refuse malformed or unexpectedly huge frames before GPU decode.
        if (width <= 0 ||
            height <= 0 ||
            data.lengthInBytes != width * height * 4 ||
            data.lengthInBytes > 12 * 1024 * 1024) {
          throw StateError('Invalid captured frame size');
        }
        final image = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          data,
          width,
          height,
          ui.PixelFormat.bgra8888,
          image.complete,
        );
        nextFrame = await image.future;
      }
      if (!mounted) {
        if (!identical(nextFrame, oldFrame)) nextFrame?.dispose();
        return;
      }
      setState(() {
        _monitor = monitor;
        _paused = paused;
        _preview = preview;
        _liveMessageMode = liveMessageMode;
        _issue = issue;
        _revision = revision;
        _frame = nextFrame;
      });
      if (!identical(nextFrame, oldFrame)) _retireFrame(oldFrame);
    } on WindowChannelException {
      _recordRefreshFailure('设备窗口已断开连接');
    } catch (_) {
      // A bad platform reply or image decode must not become an uncaught
      // asynchronous exception that leaves the whole Flutter window blank.
      _recordRefreshFailure('画面通信或解码异常，请暂停实时画面');
    } finally {
      _polling = false;
    }
  }

  void _retireFrame(ui.Image? previous) {
    if (previous == null) return;
    // RawImage may still reference the old frame during the current paint.
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  void _recordRefreshFailure(String message) {
    if (!mounted || _issue == message) return;
    final previous = _frame;
    setState(() {
      _issue = message;
      _revision = null;
      _frame = null;
    });
    _retireFrame(previous);
  }

  Future<void> _send(String method, Map<String, Object> args) async {
    try {
      await _host.invokeMethod(method, {
        'id': widget.arguments.monitorId,
        ...args,
      });
    } catch (_) {
      if (!mounted) return;
      _messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('暂时无法操作此屏幕')));
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onEmergencyRelease);
    _poll?.cancel();
    _nativeReader?.dispose();
    _nativeReader = null;
    // Release any held input AND re-enable dashboard thumbnail decoding.
    unawaited(_send('screenClosed', {}));
    _retireFrame(_frame);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final monitor = _monitor;
    final frame = _frame;
    final title = widget.arguments.title;
    final picture =
        monitor == null ||
            _paused ||
            _issue != null ||
            (frame == null && !_preview)
        ? _emptyScreen()
        : MonitorSurface(
            monitor: monitor,
            enabled: true,
            onPress: !_liveMessageMode ? null : (point, buttons) => _send('screenPress', {
              'point': [point.x, point.y],
              'buttons': buttons,
            }),
            onDrag: !_liveMessageMode ? null : (point) => _send('screenDrag', {
              'point': [point.x, point.y],
            }),
            onRelease: !_liveMessageMode ? null : (point) => _send('screenRelease', {
              'point': [point.x, point.y],
            }),
            onCancel: () => _send('screenCancel', {}),
            onKeepAlive: !_liveMessageMode ? null
                : () => _send('screenKeepAlive', {}),
            onAction: (points, buttons) => _send('screenAction', {
              'points': [
                for (final p in points) [p.x, p.y],
              ],
              'buttons': buttons,
            }),
            onScroll: (p, delta) => _send('screenScroll', {
              'point': [p.x, p.y],
              'delta': delta,
            }),
            child: frame != null
                ? RawImage(image: frame, fit: BoxFit.contain)
                : Center(
                    child: AspectRatio(
                      aspectRatio: monitor.width / monitor.height,
                      child: const ScreenArtwork(),
                    ),
                  ),
          );

    return MaterialApp(
      title: title,
      scaffoldMessengerKey: _messenger,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.make(Brightness.dark),
      home: Scaffold(
        backgroundColor: const Color(0xFF101614),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
              child: WindowsWindowToolbar(
                content: SizedBox(
                  height: 36,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: IgnorePointer(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: picture),
          ],
        ),
      ),
    );
  }

  Widget _emptyScreen() {
    if (_paused) {
      return const EmptyState(icon: Icons.pause_circle_outline, label: '画面已暂停');
    }
    if (_issue != null) {
      return const EmptyState(
        icon: Icons.videocam_off_outlined,
        label: '画面暂不可用',
      );
    }
    return EmptyState(
      icon: Icons.desktop_windows_outlined,
      label: _monitor == null ? '等待显示器连接' : '等待屏幕画面',
    );
  }
}
