import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import '../core/monitor.dart';
import '../native/capture_worker.dart';
import '../native/child_frame_gate.dart';
import '../native/win32_api.dart';
import '../native/window_routing_service.dart';
import '../native/windows_input_worker.dart';
import 'display_model.dart';

export 'display_model.dart' show PreviewLayout;

class DisplayController extends DisplayModel {
  Win32Api? _win;
  CaptureWorker? _worker;
  WindowsInputWorker? _inputWorker;
  WindowRoutingService? _windowRouterService;
  bool _windowRoutingEnabled = true;
  StreamSubscription<CaptureEvent>? _events;
  Timer? _screenPoll;
  final Map<String, ui.Image> _frames = {};
  final Map<String, ScreenFrame> _captureFrames = {};
  // At most one native frame may be outstanding for a live child. Wait for
  // its screenState request before asking the capture isolate for more pixels.
  final ChildFrameGate _childFrameGate = ChildFrameGate();
  final Map<String, int> _childPreviewActiveUntil = {};
  final Map<String, int> _childPriorityPulseMs = {};
  int _frameRevision = 0;
  final Map<String, String> _errors = {};
  final Set<String> _decoding = {};
  final Map<String, int> _frameEpoch = {};
  // Card thumbnails don't need to rebuild the entire M3 dashboard at the
  // same rate as an independently controlled screen window.
  final Map<String, int> _lastThumbnailDecodeMs = {};
  static const _thumbnailIntervalMs = 300;

  @visibleForTesting
  static bool thumbnailDecodeDue(int? previousMs, int currentMs) =>
      previousMs == null ||
      currentMs - previousMs >= _thumbnailIntervalMs;
  Set<String> _paused = {};
  List<MonitorInfo> _monitors = const [];
  String? _activeMonitorId;
  bool _closed = false;
  bool _ready = false;
  bool _liveCaptureEnabled = false;
  bool _recordingMode = false;
  // Safety first: the window hosting the control panel is not captured by
  // default, even when WDA_EXCLUDEFROMCAPTURE reports success. GDI/screen
  // recorders do not all honor the exclusion policy consistently.
  bool _forceSafePreview = true;
  bool _affinityAccepted = false;
  String? _startupError;
  // The previous 4 FPS default was visibly laggy; safe capture stays opt-in.
  int _fps = 16;
  bool _highQuality = true;
  // Safe default: keep the preview cursor local; replay clicks/drag after up.
  // Live WM_MOUSE* messages are opt-in because some desktop apps ignore them.
  bool _virtualMessageInputEnabled = false;
  PreviewLayout _layout = PreviewLayout.overview;
  // Windows exposes one shared cursor. Queue gestures so a second click cannot
  // interleave with a previous delayed cursor restoration / drag replay.
  Future<void> _inputTail = Future<void>.value();

  @override
  List<MonitorInfo> get monitors => _monitors;
  @override
  String? get activeMonitorId => _activeMonitorId;
  @override
  ui.Image? frameFor(String id) => _liveCaptureEnabled ? _frames[id] : null;
  @override
  ScreenFrame? captureFrameFor(String id) =>
      _liveCaptureEnabled ? _captureFrames[id] : null;

  @override
  void markInteractiveWindow(String monitorId, bool active) {
    if (active) {
      final now = DateTime.now().millisecondsSinceEpoch;
      _childPreviewActiveUntil[monitorId] = now + 2500;
      final lastPulse = _childPriorityPulseMs[monitorId] ?? 0;
      if (now - lastPulse >= 800) {
        _childPriorityPulseMs[monitorId] = now;
        _worker?.markInteractiveMonitor(monitorId, true);
      }
    } else {
      _childPreviewActiveUntil.remove(monitorId);
      _childPriorityPulseMs.remove(monitorId);
      _worker?.markInteractiveMonitor(monitorId, false);
      _releasePendingChildFrame(monitorId);
    }
  }

  @override
  void markInteractiveFrameDelivered(String monitorId, int revision) {
    if (_childFrameGate.delivered(monitorId, revision)) {
      _worker?.acknowledge(monitorId);
    }
  }

  void _releasePendingChildFrame(String id) {
    if (_childFrameGate.release(id)) {
      _worker?.acknowledge(id);
    }
  }

  void _releaseStaleChildFrames() {
    final now = DateTime.now().millisecondsSinceEpoch;
    // A child may close/crash while decoding. Recover without leaving the
    // capture isolate permanently blocked by an abandoned frame.
    for (final id in _childFrameGate.expired(now)) {
      _releasePendingChildFrame(id);
    }
  }

  @override
  String? issueFor(String id) => _errors[id];
  @override
  Set<String> get pausedIds => _liveCaptureEnabled
      ? _paused
      : {for (final monitor in _monitors) monitor.id};
  @override
  bool get recordingMode => _recordingMode;
  @override
  bool get forceSafePreview => _forceSafePreview;
  bool get affinityAccepted => _affinityAccepted;
  bool get ready => _ready;
  @override
  bool get liveCaptureEnabled => _liveCaptureEnabled;
  @override
  bool get windowRoutingEnabled => _windowRoutingEnabled;
  @override
  String? get startupError => _startupError;
  bool get supported => Platform.isWindows;
  @override
  int get fps => _fps;
  @override
  bool get highQuality => _highQuality;
  @override
  bool get virtualMessageInputEnabled => _virtualMessageInputEnabled;
  @override
  PreviewLayout get layout => _layout;

  @override
  Future<void> start() async {
    if (_closed || _ready) return;
    if (!Platform.isWindows) {
      _startupError = '当前系统不是 Windows。请在 Windows 10/11 构建运行。';
      notifyListeners();
      return;
    }
    try {
      _win = Win32Api();
      _refreshMonitors();
      // Enumerating other programs' HWNDs can block synchronously. All
      // routing runs in its own isolate, never on the Flutter UI isolate.
      try {
        final routing = WindowRoutingService();
        _windowRouterService = routing;
        await routing.start(_monitors);
        if (_closed) {
          routing.dispose();
          return;
        }
      } catch (e) {
        _windowRouterService?.dispose();
        _windowRouterService = null;
        _windowRoutingEnabled = false;
        debugPrint('Windows window routing unavailable: $e');
      }
      // Remote gestures do not belong on the Flutter UI isolate.
      try {
        final input = WindowsInputWorker();
        _inputWorker = input;
        await input.start();
        if (_closed) {
          input.dispose();
          return;
        }
      } catch (e) {
        _inputWorker?.dispose();
        _inputWorker = null;
        debugPrint('Windows input worker unavailable: $e');
      }
      _worker = CaptureWorker();
      await _worker!.start();
      if (_closed) return;
      _events = _worker!.events.listen(_onCaptureEvent);
      _ready = true;
      _updateProtection();
      // Always start streaming even when capture exclusion already succeeds.
      _configureCapture();
      _screenPoll = Timer.periodic(const Duration(seconds: 2), (_) {
        if (_closed) return;
        _releaseStaleChildFrames();
        _refreshMonitors();
        _updateProtection();
      });
      notifyListeners();
    } catch (e) {
      _startupError = 'Windows 初始化失败：$e';
      notifyListeners();
    }
  }

  void _refreshMonitors() {
    final api = _win;
    if (api == null) return;
    try {
      final found = api.monitors();
      if (listEquals(found, _monitors)) return;
      final oldById = {for (final monitor in _monitors) monitor.id: monitor};
      _monitors = found;
      _windowRouterService?.updateMonitors(found);
      for (final monitor in found) {
        if (oldById[monitor.id] != null &&
            oldById[monitor.id] != monitor) {
          _retireImage(_frames.remove(monitor.id));
          _captureFrames.remove(monitor.id);
          _errors.remove(monitor.id);
          // A pending asynchronous decode must not publish a stale frame.
          _frameEpoch[monitor.id] = (_frameEpoch[monitor.id] ?? 0) + 1;
          _lastThumbnailDecodeMs.remove(monitor.id);
        }
      }
      if (!found.any((m) => m.id == _activeMonitorId)) {
        _activeMonitorId = found.where((m) => !m.primary).firstOrNull?.id ??
            found.firstOrNull?.id;
      }
      final names = found.map((m) => m.id).toSet();
      for (final id in _frames.keys.toList()) {
        if (!names.contains(id)) {
          _retireImage(_frames.remove(id));
          _captureFrames.remove(id);
          _errors.remove(id);
          _frameEpoch[id] = (_frameEpoch[id] ?? 0) + 1;
          _lastThumbnailDecodeMs.remove(id);
        }
      }
      _startupError = null;
      _configureCapture();
      notifyListeners();
    } catch (e) {
      _startupError = '显示器重新检测失败：$e';
      notifyListeners();
    }
  }

  void _updateProtection() {
    final api = _win;
    // Avoid changing capture affinity or touching the preview pipeline in
    // safe UI mode. This is the default on Windows.
    if (api == null || !_liveCaptureEnabled) return;
    final windows = api.ownWindowHandles();
    _affinityAccepted = windows.isNotEmpty;
    final newPaused = <String>{};
    for (final hwnd in windows) {
      final accepted = api.setCaptureExclusion(hwnd, recordingMode: _recordingMode);
      _affinityAccepted = _affinityAccepted && accepted;
      if (_recordingMode || !accepted || _forceSafePreview || _monitors.length <= 1) {
        final rect = api.windowBounds(hwnd);
        if (rect != null) {
          newPaused.addAll(_monitors.where((m) => m.overlaps(rect)).map((m) => m.id));
        }
      }
    }
    if (windows.isEmpty && _monitors.isNotEmpty) newPaused.add(_monitors.first.id);
    if (!setEquals(_paused, newPaused)) {
      for (final id in newPaused.difference(_paused)) {
        _captureFrames.remove(id);
        _retireImage(_frames.remove(id));
        _frameEpoch[id] = (_frameEpoch[id] ?? 0) + 1;
      }
      _paused = newPaused;
      _configureCapture();
      notifyListeners();
    }
  }

  void _configureCapture() => _worker?.configure(
        _monitors, pausedIds, _fps, highQuality: _highQuality,
      );

  void _onCaptureEvent(CaptureEvent event) {
    if (_closed || !_liveCaptureEnabled) {
      if (event is CaptureFrame || event is CaptureSharedFrame) {
        final id = event is CaptureFrame
            ? event.monitorId
            : (event as CaptureSharedFrame).monitorId;
        _worker?.acknowledge(id);
      }
      return;
    }
    switch (event) {
      case CaptureSharedFrame(
          :final monitorId,
          :final width,
          :final height,
          :final channelName,
          :final sequence,
        ):
        if (!_monitors.any((m) => m.id == monitorId) ||
            _paused.contains(monitorId)) {
          _worker?.acknowledge(monitorId);
          return;
        }
        if (width <= 0 || height <= 0 ||
            width * height * 4 > 1920 * 1080 * 4) {
          _worker?.acknowledge(monitorId);
          _errors[monitorId] = '原生共享画面尺寸无效';
          notifyListeners();
          return;
        }
        final revision = ++_frameRevision;
        _captureFrames[monitorId] = (
          revision: revision,
          width: width,
          height: height,
          data: null,
          sharedName: channelName,
          nativeSequence: sequence,
        );
        _childFrameGate.hold(
          monitorId, revision, DateTime.now().millisecondsSinceEpoch,
        );
        // Do not trigger a dashboard repaint or clone any BGRA bytes.
        // The independent child polls screenState for the shared channel.
      case CaptureFailure(:final monitorId, :final message):
        _childFrameGate.release(monitorId);
        _errors[monitorId] = message;
        notifyListeners();
      case CaptureFrame(:final monitorId, :final width, :final height, :final data):
        if (!_monitors.any((m) => m.id == monitorId) ||
            _paused.contains(monitorId)) {
          _worker?.acknowledge(monitorId);
          return;
        }
        final bytes = width * height * 4;
        if (width <= 0 || height <= 0 ||
            bytes != data.lengthInBytes || bytes > 12 * 1024 * 1024) {
          _worker?.acknowledge(monitorId);
          _errors[monitorId] = '屏幕帧大小异常';
          notifyListeners();
          return;
        }
        // Keep the newest raw frame available to the separate control window.
        // This is independent of the slower dashboard thumbnail repaints.
        _captureFrames[monitorId] = (
          revision: ++_frameRevision,
          width: width,
          height: height,
          data: data,
          sharedName: null,
          nativeSequence: null,
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now < (_childPreviewActiveUntil[monitorId] ?? 0)) {
          // Child preview decodes this frame. Do not keep generating BGRA
          // buffers faster than the child window can request/decode them.
          // Host returns ACK upon delivering this revision via screenState.
          _childFrameGate.hold(monitorId, _frameRevision, now);
          return;
        }
        final previous = _lastThumbnailDecodeMs[monitorId];
        if (_decoding.contains(monitorId) ||
            !thumbnailDecodeDue(previous, now)) {
          _worker?.acknowledge(monitorId);
          return;
        }
        _lastThumbnailDecodeMs[monitorId] = now;
        _decoding.add(monitorId);
        final frameEpoch = _frameEpoch[monitorId] ?? 0;
        try {
          ui.decodeImageFromPixels(data, width, height,
              ui.PixelFormat.bgra8888, (ui.Image decoded) {
            _decoding.remove(monitorId);
            _worker?.acknowledge(monitorId);
            if (_closed || !_liveCaptureEnabled ||
                (_frameEpoch[monitorId] ?? 0) != frameEpoch ||
                _paused.contains(monitorId) ||
                !_monitors.any((m) => m.id == monitorId)) {
              decoded.dispose();
              return;
            }
            final old = _frames[monitorId];
            _frames[monitorId] = decoded;
            _errors.remove(monitorId);
            notifyListeners();
            _retireImage(old);
          });
        } catch (e) {
          _decoding.remove(monitorId);
          _worker?.acknowledge(monitorId);
          _errors[monitorId] = '画面解码失败：$e';
          notifyListeners();
        }
    }
  }

  void _retireImage(ui.Image? previous) {
    if (previous == null) return;
    // Do not dispose an image until the frame that referenced it is painted.
    // Dashboard thumbnails rebuild at most once per 300ms. Retain the old
    // GPU image across a delayed Flutter frame to avoid black flashes.
    Future<void>.delayed(const Duration(seconds: 1), previous.dispose);
  }

  @override
  void chooseMonitor(String id) {
    if (_monitors.any((m) => m.id == id)) {
      _activeMonitorId = id;
      notifyListeners();
    }
  }

  @override
  void changeLayout(PreviewLayout value) {
    _layout = value;
    notifyListeners();
  }

  @override
  void changeFps(int value) {
    final next = value.clamp(2, 20);
    if (next == _fps) return;
    _fps = next;
    _configureCapture();
    notifyListeners();
  }

  @override
  void setVirtualMessageInputEnabled(bool enabled) {
    if (_closed || _virtualMessageInputEnabled == enabled) return;
    _virtualMessageInputEnabled = enabled;
    final worker = _inputWorker;
    if (worker != null) {
      unawaited(_queueInput(() => worker.setVirtualMessageMode(enabled))
          .catchError((Object e) {
        debugPrint('Mouse input mode change failed: $e');
      }));
    }
    notifyListeners();
  }

  @override
  void setHighQuality(bool enabled) {
    if (_highQuality == enabled) return;
    _highQuality = enabled;
    _configureCapture();
    notifyListeners();
  }

  @override
  void setWindowRoutingEnabled(bool enabled) {
    if (_closed || _windowRoutingEnabled == enabled) return;
    if (!enabled) {
      _windowRoutingEnabled = false;
      _windowRouterService?.dispose();
      _windowRouterService = null;
    } else {
      if (_win == null) return;
      _windowRoutingEnabled = true;
      final routing = WindowRoutingService();
      _windowRouterService = routing;
      unawaited(routing.start(_monitors, routeExisting: false).then((_) {
        if (_closed || !identical(_windowRouterService, routing)) {
          routing.dispose();
        }
      }).catchError((Object e) {
        if (!identical(_windowRouterService, routing)) return;
        routing.dispose();
        _windowRouterService = null;
        _windowRoutingEnabled = false;
        debugPrint('Cannot resume window routing: $e');
        if (!_closed) notifyListeners();
      }));
    }
    notifyListeners();
  }

  @override
  void setLiveCaptureEnabled(bool enabled) {
    if (_closed || _liveCaptureEnabled == enabled) return;
    _liveCaptureEnabled = enabled;
    if (!enabled) {
      // Capturing may be paused while a remote button is held. Release it
      // even if the child-window "pointer up" never reaches the host.
      unawaited(cancelGesture().catchError((Object _) {}));
      // Immediately stop the worker and release buffered preview images.
      // The normal desktop and Windows display settings remain untouched.
      final api = _win;
      if (api != null) {
        try {
          for (final hwnd in api.ownWindowHandles()) {
            api.setWindowDisplayAffinity(hwnd, 0);
          }
        } catch (_) {
          // Pausing capture must still work even if a window just closed.
        }
      }
      _paused.clear();
      _affinityAccepted = false;
      for (final image in _frames.values) {
        _retireImage(image);
      }
      _frames.clear();
      _captureFrames.clear();
      _errors.clear();
      _lastThumbnailDecodeMs.clear();
      _childPreviewActiveUntil.clear();
      _childPriorityPulseMs.clear();
      _childFrameGate.clear();
      for (final monitor in _monitors) {
        _frameEpoch[monitor.id] = (_frameEpoch[monitor.id] ?? 0) + 1;
      }
    } else {
      _updateProtection();
    }
    _configureCapture();
    notifyListeners();
  }

  @override
  void setRecordingMode(bool value) {
    if (_recordingMode == value) return;
    _recordingMode = value;
    _updateProtection();
    notifyListeners();
  }

  @override
  void setForceSafePreview(bool value) {
    if (_forceSafePreview == value) return;
    _forceSafePreview = value;
    _updateProtection();
    notifyListeners();
  }

  @override
  void detectNow() {
    _refreshMonitors();
    _updateProtection();
  }

  Future<void> _queueInput(Future<void> Function() command) {
    final result = _inputTail.then((_) => command());
    // Keep the serialization tail alive even if this one action fails. The
    // returned result still propagates the error to the UI snackbar.
    _inputTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  @override
  Future<void> press(DesktopPoint point, int buttons) {
    final worker = _inputWorker;
    if (worker == null) {
      return Future<void>.error(StateError('输入线程尚未启动'));
    }
    return _queueInput(() => worker.begin(point, buttons));
  }

  @override
  Future<void> drag(DesktopPoint point) {
    final worker = _inputWorker;
    if (worker == null) {
      return Future<void>.error(StateError('输入线程尚未启动'));
    }
    return _queueInput(() => worker.move(point));
  }

  @override
  Future<void> release(DesktopPoint point) {
    final worker = _inputWorker;
    if (worker == null) {
      return Future<void>.error(StateError('输入线程尚未启动'));
    }
    return _queueInput(() => worker.end(point));
  }

  @override
  Future<void> cancelGesture() {
    final worker = _inputWorker;
    if (worker == null) return Future<void>.value();
    return _queueInput(worker.cancel);
  }

  @override
  void keepGestureAlive() => _inputWorker?.keepAlive();

  @override
  Future<void> action(List<DesktopPoint> points, int buttons) {
    if (points.isEmpty) return Future<void>.value();
    final worker = _inputWorker;
    if (worker == null) {
      return Future<void>.error(StateError('Windows 输入线程还未就绪'));
    }
    return _queueInput(() => worker.gesture(points, buttons));
  }

  @override
  Future<void> scrollAt(DesktopPoint point, double deltaY) {
    final worker = _inputWorker;
    if (worker == null) {
      return Future<void>.error(StateError('Windows 输入线程还未就绪'));
    }
    return _queueInput(() => worker.wheel(point, deltaY));
  }

  @override
  void dispose() {
    _closed = true;
    _screenPoll?.cancel();
    _windowRouterService?.dispose();
    _windowRouterService = null;
    _events?.cancel();
    _inputWorker?.dispose();
    _inputWorker = null;
    _worker?.dispose();
    // Re-enable ordinary capture when closing the app.
    final api = _win;
    if (api != null) {
      for (final hwnd in api.ownWindowHandles()) {
        api.setWindowDisplayAffinity(hwnd, 0);
      }
    }
    for (final frame in _frames.values) {
      _retireImage(frame);
    }
    _frames.clear();
    _captureFrames.clear();
    _lastThumbnailDecodeMs.clear();
    _childPreviewActiveUntil.clear();
    _childPriorityPulseMs.clear();
    _childFrameGate.clear();
    super.dispose();
  }
}
