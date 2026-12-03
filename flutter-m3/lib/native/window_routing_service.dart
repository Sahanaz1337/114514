// Window routing runs on a dedicated Dart isolate rather than the Flutter
// UI isolate. Cross-process Win32 calls must never stall Material 3 animation.
// The worker controls ONLY ordinary desktop window positions; no hooks,
// injection, services, display-configuration changes, or drivers.
import 'dart:async';
import 'dart:isolate';

import '../core/monitor.dart';
import 'win32_api.dart';
import 'window_router.dart';

class WindowRoutingService {
  Isolate? _isolate;
  ReceivePort? _receive;
  StreamSubscription<dynamic>? _subscription;
  SendPort? _commands;
  bool _disposed = false;

  bool get isActive => _commands != null && !_disposed;

  static List<Map<String, Object>> monitorSnapshot(
      List<MonitorInfo> monitors) {
    return [
      for (final m in monitors)
        {
          'id': m.id,
          'left': m.left,
          'top': m.top,
          'width': m.width,
          'height': m.height,
          'primary': m.primary,
        },
    ];
  }

  Future<void> start(List<MonitorInfo> initialMonitors,
      {bool routeExisting = true}) async {
    if (_disposed) {
      throw StateError('Routing service already disposed');
    }
    if (_isolate != null) {
      return;
    }
    final ready = Completer<SendPort>();
    final port = ReceivePort();
    _receive = port;
    _subscription = port.listen((dynamic message) {
      if (message is! List || message.isEmpty) {
        return;
      }
      if (message[0] == 'ready' && message.length == 2 &&
          message[1] is SendPort && !ready.isCompleted) {
        ready.complete(message[1] as SendPort);
      } else if (message[0] == 'error' && !ready.isCompleted) {
        ready.completeError(StateError('Window router startup: ${message[1]}'));
      }
    });
    try {
      _isolate = await Isolate.spawn(
        _windowRouterIsolate,
        port.sendPort,
        debugName: 'Windows async HWND router',
      );
      final commands = await ready.future.timeout(
        const Duration(seconds: 5),
      );
      if (_disposed) {
        return;
      }
      _commands = commands;
      // Only a genuine first app start routes existing windows. Resuming
      // Ctrl+Shift+R must never re-grab windows the user moved back.
      commands.send(['monitors', monitorSnapshot(initialMonitors),
        routeExisting]);
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  void updateMonitors(List<MonitorInfo> monitors) {
    if (_disposed) {
      return;
    }
    _commands?.send(['monitors', monitorSnapshot(monitors)]);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _commands?.send(['stop']);
    _commands = null;
    final subscription = _subscription;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    _subscription = null;
    _receive?.close();
    _receive = null;
    // An unresponsive third-party window cannot block this shutdown.
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }
}

// Top-level function so Isolate.spawn works in Windows AOT release builds.
void _windowRouterIsolate(SendPort output) {
  final port = ReceivePort();
  final displays = <MonitorInfo>[];
  late final WindowRouter router;
  try {
    final api = Win32Api();
    router = WindowRouter(
      Win32WindowRouteBackend(api),
      () => List<MonitorInfo>.unmodifiable(displays),
    );
  } catch (e) {
    output.send(['error', e.toString()]);
    port.close();
    return;
  }
  var started = false;
  port.listen((dynamic message) {
    if (message is! List || message.isEmpty) {
      return;
    }
    if (message[0] == 'stop') {
      router.dispose();
      port.close();
      return;
    }
    if (message[0] != 'monitors' || message.length < 2) {
      return;
    }
    try {
      final snapshots = message[1] as List<dynamic>;
      displays
        ..clear()
        ..addAll([
          for (final entry in snapshots)
            MonitorInfo(
              id: (entry as Map)['id'] as String,
              left: entry['left'] as int,
              top: entry['top'] as int,
              width: entry['width'] as int,
              height: entry['height'] as int,
              primary: entry['primary'] as bool,
            ),
        ]);
      if (!started) {
        started = true;
        final routeExisting =
            message.length >= 3 && message[2] is bool
                ? message[2] as bool
                : false;
        router.start(routeExisting: routeExisting);
      }
    } catch (_) {
      // A malformed monitor snapshot cannot bring down the Flutter UI.
    }
  });
  output.send(['ready', port.sendPort]);
}
