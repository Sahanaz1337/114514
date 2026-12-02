import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../core/monitor.dart';
import 'frame_change_filter.dart';
import 'win32_api.dart';

sealed class CaptureEvent {}

class CaptureFrame extends CaptureEvent {
  CaptureFrame(this.monitorId, this.width, this.height, this.data);
  final String monitorId;
  final int width;
  final int height;
  final Uint8List data;
}

class CaptureFailure extends CaptureEvent {
  CaptureFailure(this.monitorId, this.message);
  final String monitorId;
  final String message;
}

/// Dedicated isolate keeps the UI smooth while GDI copies screenshot pixels.
class CaptureWorker {
  Isolate? _isolate;
  ReceivePort? _receivePort;
  StreamSubscription<dynamic>? _subscription;
  SendPort? _commands;
  final _events = StreamController<CaptureEvent>.broadcast();

  Stream<CaptureEvent> get events => _events.stream;

  Future<void> start() async {
    if (_isolate != null) return;
    final ready = Completer<void>();
    final inbound = ReceivePort();
    _receivePort = inbound;
    _subscription = inbound.listen((dynamic message) {
      if (message is! List || message.isEmpty) return;
      if (message[0] == 'ready') {
        _commands = message[1] as SendPort;
        if (!ready.isCompleted) ready.complete();
      } else if (message[0] == 'frame' && message.length == 5) {
        final transferred = message[4] as TransferableTypedData;
        _events.add(CaptureFrame(
          message[1] as String,
          message[2] as int,
          message[3] as int,
          transferred.materialize().asUint8List(),
        ));
      } else if (message[0] == 'error' && message.length >= 3) {
        _events.add(CaptureFailure(message[1] as String, message[2] as String));
      }
    });
    try {
      _isolate = await Isolate.spawn(_captureWorkerEntry, inbound.sendPort,
          debugName: 'Windows GDI preview worker');
      await ready.future.timeout(const Duration(seconds: 8));
    } catch (_) {
      await dispose();
      rethrow;
    }
  }

  // Backpressure: a frame is not produced again until the UI has decoded or
  // discarded its predecessor. This prevents unbounded pixel-transfer queues.
  void acknowledge(String monitorId) {
    _commands?.send(['ack', monitorId]);
  }

  void configure(List<MonitorInfo> monitors, Set<String> paused, int fps) {
    _commands?.send([
      'config',
      monitors.map((e) => e.toMessage()).toList(),
      paused.toList(),
      fps.clamp(2, 15),
    ]);
  }

  Future<void> dispose() async {
    _commands?.send(['stop']);
    _commands = null;
    await _subscription?.cancel();
    _subscription = null;
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    await _events.close();
  }
}

// Isolate entry must be top level for AOT builds.
void _captureWorkerEntry(SendPort toMain) {
  final commands = ReceivePort();
  final win = Win32Api();
  final sessions = <String, Win32GdiCaptureSession>{};
  final awaitingAck = <String>{};
  final changes = FrameChangeFilter();
  var displays = <MonitorInfo>[];
  var pausedIds = <String>{};
  Timer? ticker;
  var activeFps = 0;
  final lastIssue = <String, DateTime>{};

  void disposeSessions() {
    for (final session in sessions.values) {
      session.dispose();
    }
    sessions.clear();
  }

  void frameTick() {
    for (final m in displays) {
      if (pausedIds.contains(m.id) || awaitingAck.contains(m.id)) continue;
      try {
        final session = sessions.putIfAbsent(m.id,
            () => Win32GdiCaptureSession(win, m));
        // TransferableTypedData copies immediately. Reading directly from
        // the live DIB avoids a redundant 1-2 MiB heap allocation per frame.
        final bgra = session.capture(copyPixels: false);
        if (!changes.shouldSend(
          m.id,
          bgra,
          session.width,
          session.height,
          DateTime.now().millisecondsSinceEpoch,
        )) {
          continue;
        }
        awaitingAck.add(m.id);
        toMain.send([
          'frame', m.id, session.width, session.height,
          TransferableTypedData.fromList([bgra]),
        ]);
      } catch (e) {
        final now = DateTime.now();
        final previous = lastIssue[m.id];
        if (previous == null || now.difference(previous).inSeconds >= 3) {
          lastIssue[m.id] = now;
          toMain.send(['error', m.id, e.toString()]);
        }
        awaitingAck.remove(m.id);
        changes.forget(m.id);
        sessions.remove(m.id)?.dispose();
      }
    }
  }

  commands.listen((dynamic message) {
    if (message is! List || message.isEmpty) return;
    if (message[0] == 'stop') {
      ticker?.cancel();
      disposeSessions();
      awaitingAck.clear();
      changes.clear();
      commands.close();
      return;
    }
    if (message[0] == 'ack') {
      if (message.length > 1 && message[1] is String) {
        awaitingAck.remove(message[1] as String);
      }
      return;
    }
    if (message[0] != 'config') return;
    final nextDisplays = (message[1] as List).map((dynamic e) {
      final m = e as Map;
      return MonitorInfo(
        id: m['id'] as String,
        left: m['left'] as int,
        top: m['top'] as int,
        width: m['width'] as int,
        height: m['height'] as int,
        primary: false,
      );
    }).toList();
    final nextPaused = (message[2] as List).cast<String>().toSet();
    final nextById = {for (final m in nextDisplays) m.id: m};
    final currentById = {for (final m in displays) m.id: m};
    // Hot-plug and pause changes invalidate only the affected DIB sessions.
    // The old worker destroyed all sessions on every UI configuration event,
    // which could cause a visible blank interval after a monitor poll.
    for (final id in sessions.keys.toList()) {
      if (nextPaused.contains(id) || nextById[id] == null ||
          currentById[id] != nextById[id]) {
        sessions.remove(id)?.dispose();
        changes.forget(id);
      }
    }
    // Discard ack debt for displays no longer being captured.
    awaitingAck.removeWhere((id) => nextPaused.contains(id) ||
        !nextById.containsKey(id) || currentById[id] != nextById[id]);
    displays = nextDisplays;
    pausedIds = nextPaused;
    final fps = (message[3] as int).clamp(2, 15);
    if (ticker == null || activeFps != fps) {
      ticker?.cancel();
      activeFps = fps;
      ticker = Timer.periodic(
          Duration(milliseconds: (1000 / fps).round()), (_) => frameTick());
    }
    frameTick();
  });
  toMain.send(['ready', commands.sendPort]);
}
