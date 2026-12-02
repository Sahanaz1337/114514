import 'dart:async';
import 'dart:isolate';

import '../core/monitor.dart';
import 'win32_api.dart';

/// Moves native mouse input away from Flutter's UI isolate.
///
/// Windows still has one shared system pointer: these operations temporarily
/// position that pointer on the target and restore it when safe. The separate
/// graphical pointer in MonitorSurface is virtual and driver-free.
class WindowsInputWorker {
  Isolate? _isolate;
  ReceivePort? _receive;
  StreamSubscription<dynamic>? _subscription;
  SendPort? _commands;
  final _pending = <int, Completer<void>>{};
  int _nextId = 1;
  bool _disposed = false;

  bool get ready => _commands != null && !_disposed;

  static List<List<int>> encodePath(List<DesktopPoint> points) => [
    for (final p in points) [p.x, p.y],
  ];

  Future<void> start() async {
    if (_disposed) {
      throw StateError('Input worker has been disposed');
    }
    if (_isolate != null) {
      return;
    }
    final readyPort = Completer<SendPort>();
    final inbound = ReceivePort();
    _receive = inbound;
    _subscription = inbound.listen((dynamic message) {
      if (message is! List || message.isEmpty) {
        return;
      }
      if (message[0] == 'ready' && message.length == 2) {
        if (!readyPort.isCompleted) {
          readyPort.complete(message[1] as SendPort);
        }
        return;
      }
      if (message[0] == 'fatal' && !readyPort.isCompleted) {
        readyPort.completeError(StateError('${message[1]}'));
        return;
      }
      if (message.length < 2 || message[1] is! int) {
        return;
      }
      final job = _pending.remove(message[1] as int);
      if (job == null || job.isCompleted) {
        return;
      }
      if (message[0] == 'done') {
        job.complete();
      } else {
        job.completeError(StateError(message.length >= 3
            ? '${message[2]}'
            : 'Mouse input failed'));
      }
    });

    try {
      _isolate = await Isolate.spawn(
        _inputWorkerEntry,
        inbound.sendPort,
        debugName: 'Windows remote mouse input',
      );
      final commands = await readyPort.future.timeout(
        const Duration(seconds: 5),
      );
      if (_disposed) {
        return;
      }
      _commands = commands;
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  Future<void> gesture(List<DesktopPoint> points, int buttons) =>
      _submit(['gesture', encodePath(points), buttons]);

  // Live press/move/release bypasses the old delayed drag replay.
  Future<void> begin(DesktopPoint p, int buttons) =>
      _submit(['begin', [p.x, p.y], buttons]);

  Future<void> move(DesktopPoint p) =>
      _submit(['move', [p.x, p.y]]);

  Future<void> end(DesktopPoint p) =>
      _submit(['end', [p.x, p.y]]);

  Future<void> cancel() => _submit(['cancel']);

  void keepAlive() {
    _commands?.send(['heartbeat']);
  }

  Future<void> wheel(DesktopPoint point, double delta) =>
      _submit(['wheel', [point.x, point.y], delta]);

  Future<void> _submit(List<Object> payload) {
    final commands = _commands;
    if (_disposed || commands == null) {
      return Future<void>.error(StateError('Mouse input worker not ready'));
    }
    final id = _nextId++;
    final done = Completer<void>();
    _pending[id] = done;
    commands.send([payload[0], id, ...payload.skip(1)]);
    return done.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('Mouse input took too long');
      },
    );
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _commands?.send(['stop']);
    _commands = null;
    for (final job in _pending.values) {
      if (!job.isCompleted) {
        job.completeError(StateError('Mouse worker closed'));
      }
    }
    _pending.clear();
    final subscription = _subscription;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    _subscription = null;
    _receive?.close();
    _receive = null;
    final stopping = _isolate;
    _isolate = null;
    if (stopping != null) {
      // Give the worker a short chance to send the final mouse button-up.
      // Kill is only a fallback for a hung native input call.
      unawaited(Future<void>.delayed(const Duration(seconds: 1), () {
        stopping.kill(priority: Isolate.immediate);
      }));
    }
  }
}

void _inputWorkerEntry(SendPort output) {
  final commands = ReceivePort();
  late final Win32Api win;
  try {
    win = Win32Api();
  } catch (e) {
    output.send(['fatal', e.toString()]);
    commands.close();
    return;
  }

  var queue = Future<void>.value();
  var lastHeartbeat = DateTime.now();
  var pressedAt = DateTime.now();
  final watchdog = Timer.periodic(const Duration(milliseconds: 300), (_) {
    final now = DateTime.now();
    if (win.remoteButtonHeld &&
        (now.difference(lastHeartbeat) > const Duration(milliseconds: 1600) ||
         now.difference(pressedAt) > const Duration(seconds: 8))) {
      try {
        win.remoteCancel();
      } catch (_) {
        // Watchdog must remain alive after a single failed release.
      }
    }
  });
  commands.listen((dynamic message) {
    if (message is! List || message.isEmpty) {
      return;
    }
    if (message[0] == 'stop') {
      watchdog.cancel();
      try {
        win.remoteCancel();
      } catch (_) {
        // Ensure shutdown continues even if a window vanished.
      }
      commands.close();
      return;
    }
    if (message[0] == 'heartbeat') {
      lastHeartbeat = DateTime.now();
      return;
    }
    if (message.length < 2 || message[1] is! int) {
      return;
    }
    final id = message[1] as int;
    queue = queue.then<void>((_) async {
      try {
        switch (message[0]) {
          case 'gesture':
            final path = (message[2] as List<dynamic>)
                .map((dynamic pair) {
                  final coords = pair as List<dynamic>;
                  return DesktopPoint(coords[0] as int, coords[1] as int);
                }).toList();
            await win.clickOrDrag(path, message[3] as int);
          case 'wheel':
            final coords = message[2] as List<dynamic>;
            await win.wheelAt(
              DesktopPoint(coords[0] as int, coords[1] as int),
              (message[3] as num).toDouble(),
            );
          case 'begin':
            final xy = message[2] as List<dynamic>;
            win.remoteBegin(
              DesktopPoint(xy[0] as int, xy[1] as int),
              message[3] as int,
            );
            pressedAt = DateTime.now();
            lastHeartbeat = pressedAt;
          case 'move':
            final xy = message[2] as List<dynamic>;
            win.remoteMove(DesktopPoint(xy[0] as int, xy[1] as int));
          case 'end':
            final xy = message[2] as List<dynamic>;
            await win.remoteEnd(DesktopPoint(xy[0] as int, xy[1] as int));
          case 'cancel':
            win.remoteCancel();
          default:
            throw StateError('Unknown input command');
        }
        output.send(['done', id]);
      } catch (e) {
        output.send(['error', id, e.toString()]);
      }
    });
  });
  output.send(['ready', commands.sendPort]);
}
