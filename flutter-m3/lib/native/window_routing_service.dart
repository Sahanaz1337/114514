// Window routing runs on a dedicated Dart isolate rather than the Flutter
// UI isolate. Cross-process Win32 calls must never stall Material 3 animation.
// The worker controls ONLY ordinary desktop window positions; no hooks,
// injection, services, display-configuration changes, or drivers.
import 'dart:async';
import 'dart:isolate';
import 'dart:io';

import '../core/monitor.dart';
import 'native_window_router.dart';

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
      {bool routeExisting = false}) async {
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
        debugName: 'Rust process-creation window router',
      );
      final commands = await ready.future.timeout(
        const Duration(seconds: 5),
      );
      if (_disposed) {
        return;
      }
      _commands = commands;
      // Preserve the old API argument for caller compatibility. The Rust
      // router never routes preexisting PIDs, regardless of this flag.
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
// Native Rust only: no fallback to the old Dart HWND-appearance algorithm.
void _windowRouterIsolate(SendPort output) {
  final port = ReceivePort();
  final displays = <MonitorInfo>[];
  final router = NativeWindowRouter.tryOpen();
  if (router == null) {
    output.send(['error',
      'spanpilot_core.dll is missing or incompatible. '
      'Auto-routing is disabled to prevent old windows being stolen.']);
    port.close();
    return;
  }

  Timer? ticker;
  var polling = false;
  var lastLog = 0;

  void recordNativeRouter(String message) {
    try {
      final root = Platform.environment['LOCALAPPDATA'];
      if (root == null || root.isEmpty) return;
      final file = File('$root\\DualScreenStudio\\native-router.log');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        '${DateTime.now().toIso8601String()} | $message'
        '${String.fromCharCode(10)}',
        mode: FileMode.append,
      );
    } catch (_) {
      // Diagnostics must never interrupt moving or rendering windows.
    }
  }

  void tick() {
    if (polling) return;
    final primary = displays.where((m) => m.primary).firstOrNull;
    final extension = displays.where((m) => !m.primary).firstOrNull;
    if (primary == null || extension == null) return;
    polling = true;
    try {
      // Rust uses immutable PROCESS CREATION TIME, not activation/HWND birth.
      // Old MobaXterm/tray apps and old windows never become "new" after recall.
      final count = router.poll(primary, extension);
      final now = DateTime.now().millisecondsSinceEpoch;
      if (count > 0 || now - lastLog > 10000) {
        lastLog = now;
        final stats = router.stats();
        if (stats != null) {
          recordNativeRouter(
            'RUST_CORE | old_pid_skipped=${stats.oldSkipped} | '
            'new_windows_moved=${stats.newMoved} | '
            'own_windows_recovered=${stats.ownRecovered} | '
            'unqueryable_pid=${stats.unqueryable}',
          );
        }
      }
    } catch (e) {
      recordNativeRouter('ROUTER_ERROR | $e');
      output.send(['poll_error', e.toString()]);
    } finally {
      polling = false;
    }
  }

  port.listen((dynamic message) {
    if (message is! List || message.isEmpty) {
      return;
    }
    if (message[0] == 'stop') {
      ticker?.cancel();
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
      ticker ??= Timer.periodic(
        const Duration(milliseconds: 950), (_) => tick(),
      );
      tick();
    } catch (e) {
      output.send(['poll_error', 'Monitor update rejected: $e']);
    }
  });
  output.send(['ready', port.sendPort]);
}
