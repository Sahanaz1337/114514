import 'dart:async';
import 'dart:ui' as ui;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/screen_windows.dart';
import '../core/monitor.dart';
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
  bool _paused = false;
  bool _preview = false;
  String? _issue;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(milliseconds: 70), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_polling) return;
    _polling = true;
    try {
      final state = await _host.invokeMethod<Map<dynamic, dynamic>>(
        'screenState',
        {'id': widget.arguments.monitorId, 'revision': _revision},
      );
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
      final issue = state['issue'] as String?;
      final revision = state['revision'] as int?;
      if (monitor == _monitor &&
          paused == _paused &&
          preview == _preview &&
          issue == _issue &&
          revision == _revision) {
        return;
      }

      final oldFrame = _frame;
      final data = state['data'] as Uint8List?;
      ui.Image? nextFrame = revision == null ? null : oldFrame;
      if (data != null) {
        final image = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          data,
          state['width'] as int,
          state['height'] as int,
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
        _issue = issue;
        _revision = revision;
        _frame = nextFrame;
      });
      if (!identical(nextFrame, oldFrame)) oldFrame?.dispose();
    } on WindowChannelException {
      if (mounted && _issue != '设备窗口已断开连接') {
        setState(() {
          _issue = '设备窗口已断开连接';
          _revision = null;
          _frame?.dispose();
          _frame = null;
        });
      }
    } finally {
      _polling = false;
    }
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
    _poll?.cancel();
    _frame?.dispose();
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
