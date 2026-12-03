import 'dart:async';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import '../core/monitor.dart';
import 'frame_change_filter.dart';
import 'capture_source.dart';
import 'dxgi_capture.dart';
import 'native_frame_channel.dart';
import 'win32_api.dart';

sealed class CaptureEvent {}

class CaptureFrame extends CaptureEvent {
  CaptureFrame(this.monitorId, this.width, this.height, this.data);
  final String monitorId;
  final int width;
  final int height;
  final Uint8List data;
}

// Light-weight metadata only. The BGRA stays in a Rust Windows shared mapping.
class CaptureSharedFrame extends CaptureEvent {
  CaptureSharedFrame(
    this.monitorId, this.width, this.height, this.channelName, this.sequence,
  );
  final String monitorId;
  final int width;
  final int height;
  final String channelName;
  final int sequence;
}

class CaptureFailure extends CaptureEvent {
  CaptureFailure(this.monitorId, this.message);
  final String monitorId;
  final String message;
}

/// Dedicated isolate keeps the UI smooth while GDI copies screenshot pixels.
class CaptureWorker {
  // The main dashboard needs only periodic thumbnails; GDI screen grabs are
  // much more expensive than DXGI desktop duplication on most systems.
  static int effectiveCaptureFps({
    required bool interactive,
    required bool dxgi,
    required int requestedFps,
  }) {
    if (!interactive) return 3;
    return dxgi ? requestedFps : requestedFps.clamp(2, 10);
  }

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
      } else if (message[0] == 'shared_frame' && message.length == 6) {
        _events.add(CaptureSharedFrame(
          message[1] as String,
          message[2] as int,
          message[3] as int,
          message[4] as String,
          message[5] as int,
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

  void markInteractiveMonitor(String monitorId, bool active) {
    _commands?.send(['priority', monitorId, active]);
  }

  void configure(List<MonitorInfo> monitors, Set<String> paused, int fps,
      {bool highQuality = true}) {
    _commands?.send([
      'config',
      monitors.map((e) => e.toMessage()).toList(),
      paused.toList(),
      fps.clamp(2, 20),
      highQuality,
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
  final sessions = <String, CaptureSource>{};
  final shares = <String, NativeFrameChannel>{};
  final sharedUnavailable = <String>{};
  final runToken = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
  var nextChannel = 0;
  final dxgiRetryAfter = <String, int>{};
  var highQuality = true;
  final awaitingAck = <String>{};
  final lastCaptureMs = <String, int>{};
  final interactiveUntilMs = <String, int>{};
  final observedCaptureMs = <String, int>{};
  final sentFrames = <String, int>{};
  final suppressedByAck = <String, int>{};
  final nativeSharedFrames = <String, int>{};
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
    for (final channel in shares.values) {
      channel.dispose();
    }
    shares.clear();
    sharedUnavailable.clear();
  }

  NativeFrameChannel? channelFor(String monitorId) {
    if (sharedUnavailable.contains(monitorId)) return null;
    final existing = shares[monitorId];
    if (existing != null) return existing;
    final name = 'Local\\SpanPilotFrame_${pid}_${runToken}_${nextChannel++}';
    final channel = NativeFrameChannel.createWriter(name);
    if (channel == null) {
      sharedUnavailable.add(monitorId);
      return null;
    }
    shares[monitorId] = channel;
    return channel;
  }

  void recordBackend(String monitorId, String backend, int width, int height) {
    try {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData == null || localAppData.isEmpty) {
        return;
      }
      final path = File(
        '$localAppData\\DualScreenStudio\\capture-backend.log',
      );
      path.parent.createSync(recursive: true);
      path.writeAsStringSync(
        '${DateTime.now().toIso8601String()} | $monitorId | '
        '$backend | ${width}x$height${String.fromCharCode(10)}',
        mode: FileMode.append,
        flush: false,
      );
    } catch (_) {
      // Diagnostics must not block capture or require administrator rights.
    }
  }

  void flushPerformance() {
    try {
      final root = Platform.environment['LOCALAPPDATA'];
      if (root == null || root.isEmpty) return;
      final file = File('$root\\DualScreenStudio\\capture-performance.log');
      file.parent.createSync(recursive: true);
      final now = DateTime.now();
      final rows = <String>[];
      for (final m in displays) {
        final count = sentFrames[m.id] ?? 0;
        final drops = suppressedByAck[m.id] ?? 0;
        final ms = observedCaptureMs[m.id] ?? 0;
        final nativeCount = nativeSharedFrames[m.id] ?? 0;
        final backend = sessions[m.id] is DxgiCaptureSession ? 'DXGI' : 'GDI';
        final resolution = sessions[m.id];
        final size = resolution == null
            ? 'no-session'
            : '${resolution.width}x${resolution.height}';
        final fps = (count / 10).toStringAsFixed(1);
        final avgMs = count == 0 ? '0.0' : (ms / count).toStringAsFixed(1);
        rows.add('${now.toIso8601String()} | ${m.id} | $backend | '
            '$size | sent_fps=$fps | capture_avg_ms=$avgMs | '
            'ack_blocked=$drops | native_shared_frames=$nativeCount | '
            'active=${now.millisecondsSinceEpoch < (interactiveUntilMs[m.id] ?? 0)}');
      }
      if (rows.isNotEmpty) {
        file.writeAsStringSync(
          '${rows.join(String.fromCharCode(10))}${String.fromCharCode(10)}',
          mode: FileMode.append,
        );
      }
    } catch (_) {
      // Diagnostics are strictly best effort and do not touch Flutter UI.
    } finally {
      observedCaptureMs.clear();
      sentFrames.clear();
      suppressedByAck.clear();
      nativeSharedFrames.clear();
    }
  }
  final performanceTimer = Timer.periodic(
    const Duration(seconds: 10), (_) => flushPerformance(),
  );

  CaptureSource openSession(MonitorInfo monitor) {
    if (highQuality) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now >= (dxgiRetryAfter[monitor.id] ?? 0)) {
        final dxgi = DxgiCaptureSession.tryOpen(monitor);
        if (dxgi != null) {
          recordBackend(monitor.id, 'RUST_DXGI', dxgi.width, dxgi.height);
          return dxgi;
        }
        dxgiRetryAfter[monitor.id] = now + 15000;
      }
    }
    final gdi = Win32GdiCaptureSession(win, monitor,
      maxWidth: highQuality ? 1600 : 1280,
      maxHeight: highQuality ? 900 : 720,
    );
    recordBackend(monitor.id, highQuality ? 'GDI_FALLBACK' : 'GDI_BALANCED',
        gdi.width, gdi.height);
    return gdi;
  }

  void frameTick() {
    for (final m in displays) {
      if (pausedIds.contains(m.id)) {
        continue;
      }
      if (awaitingAck.contains(m.id)) {
        suppressedByAck[m.id] = (suppressedByAck[m.id] ?? 0) + 1;
        continue;
      }
      try {
        final session = sessions.putIfAbsent(m.id,
            () => openSession(m));
        final now = DateTime.now().millisecondsSinceEpoch;
        final interactive = now < (interactiveUntilMs[m.id] ?? 0);
        // The home page thumbnails decode at ~3Hz. Capturing 16 full-size
        // frames for them only wastes memory and GPU/CPU bandwidth. GDI is
        // capped at 10Hz even while interactive to avoid stalls.
        final allowedFps = CaptureWorker.effectiveCaptureFps(
          interactive: interactive,
          dxgi: session is DxgiCaptureSession,
          requestedFps: activeFps,
        );
        final interval = (1000 / allowedFps).ceil();
        final last = lastCaptureMs[m.id] ?? 0;
        if (now - last < interval) {
          continue;
        }
        lastCaptureMs[m.id] = now;
        // TransferableTypedData copies immediately. Reading directly from
        // the live DIB avoids a redundant 1-2 MiB heap allocation per frame.
        final measured = Stopwatch()..start();
        final bgra = session.capture(copyPixels: false);
        measured.stop();
        if (bgra == null) {
          continue; // DXGI: no changed desktop image.
        }
        if (session is! DxgiCaptureSession && !changes.shouldSend(
          m.id,
          bgra,
          session.width,
          session.height,
          DateTime.now().millisecondsSinceEpoch,
        )) {
          continue;
        }
        observedCaptureMs[m.id] =
            (observedCaptureMs[m.id] ?? 0) + measured.elapsedMilliseconds;
        sentFrames[m.id] = (sentFrames[m.id] ?? 0) + 1;
        // Only an ACTIVE child uses the native mapping. Home thumbnails
        // remain low-rate Dart frames and preserve existing card rendering.
        if (interactive) {
          final channel = channelFor(m.id);
          if (channel != null) {
            final sequence = channel.publish(
              session.nativePixels, session.width, session.height,
            );
            if (sequence > 0) {
              nativeSharedFrames[m.id] =
                  (nativeSharedFrames[m.id] ?? 0) + 1;
              awaitingAck.add(m.id);
              toMain.send([
                'shared_frame', m.id, session.width, session.height,
                channel.name, sequence,
              ]);
              continue;
            }
          }
        }
        // Fall back to original IPC if native mapping cannot open. This is
        // intentionally logged by the capture QA metrics as a slow path.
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
        if (sessions[m.id] is DxgiCaptureSession) {
          // AccessLost / D3D device failures should fall back to compatible
          // GDI for a while instead of continually restarting the GPU.
          dxgiRetryAfter[m.id] =
              DateTime.now().millisecondsSinceEpoch + 15000;
        }
        sessions.remove(m.id)?.dispose();
      }
    }
  }

  commands.listen((dynamic message) {
    if (message is! List || message.isEmpty) return;
    if (message[0] == 'stop') {
      ticker?.cancel();
      performanceTimer.cancel();
      disposeSessions();
      awaitingAck.clear();
      changes.clear();
      dxgiRetryAfter.clear();
      lastCaptureMs.clear();
      interactiveUntilMs.clear();
      commands.close();
      return;
    }
    if (message[0] == 'ack') {
      if (message.length > 1 && message[1] is String) {
        awaitingAck.remove(message[1] as String);
      }
      return;
    }
    if (message[0] == 'priority') {
      if (message.length == 3 &&
          message[1] is String && message[2] is bool) {
        final id = message[1] as String;
        if (message[2] as bool) {
          interactiveUntilMs[id] =
              DateTime.now().millisecondsSinceEpoch + 3000;
        } else {
          interactiveUntilMs.remove(id);
        }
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
    final nextQuality = message.length >= 5
        ? message[4] as bool
        : true;
    final qualityChanged = nextQuality != highQuality;
    highQuality = nextQuality;
    final nextById = {for (final m in nextDisplays) m.id: m};
    final currentById = {for (final m in displays) m.id: m};
    // Hot-plug and pause changes invalidate only the affected DIB sessions.
    // The old worker destroyed all sessions on every UI configuration event,
    // which could cause a visible blank interval after a monitor poll.
    for (final id in sessions.keys.toList()) {
      if (qualityChanged || nextPaused.contains(id) || nextById[id] == null ||
          currentById[id] != nextById[id]) {
        sessions.remove(id)?.dispose();
        shares.remove(id)?.dispose();
        sharedUnavailable.remove(id);
        changes.forget(id);
        dxgiRetryAfter.remove(id);
        lastCaptureMs.remove(id);
      }
    }
    // Discard ack debt for displays no longer being captured.
    awaitingAck.removeWhere((id) => nextPaused.contains(id) ||
        !nextById.containsKey(id) || currentById[id] != nextById[id]);
    displays = nextDisplays;
    pausedIds = nextPaused;
    final fps = (message[3] as int).clamp(2, 20);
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
