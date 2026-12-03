import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';

import '../core/monitor.dart';
import 'display_model.dart';

class ScreenWindowArguments {
  const ScreenWindowArguments(this.hostId, this.monitorId, this.title);

  final String hostId;
  final String monitorId;
  final String title;

  static ScreenWindowArguments? parse(String arguments) {
    if (arguments.isEmpty) return null;
    final values = jsonDecode(arguments) as List<dynamic>;
    return ScreenWindowArguments(
      values[0] as String,
      values[1] as String,
      values[2] as String,
    );
  }

  String encode() => jsonEncode([hostId, monitorId, title]);
}

class ScreenWindows {
  ScreenWindows(this.host, this.displays);

  final WindowController host;
  final DisplayModel displays;
  final _opening = <String>{};

  Future<void> open(MonitorInfo monitor, String title) async {
    if (!_opening.add(monitor.id)) return;
    try {
      final windows = await WindowController.getAll();
      for (final window in windows) {
        final args = ScreenWindowArguments.parse(window.arguments);
        if (args?.hostId == host.windowId && args?.monitorId == monitor.id) {
          await window.show();
          return;
        }
      }
      final window = await WindowController.create(WindowConfiguration(
        hiddenAtLaunch: true,
        arguments:
            ScreenWindowArguments(host.windowId, monitor.id, title).encode(),
      ));
      await window.show();
    } finally {
      _opening.remove(monitor.id);
    }
  }

  Future<dynamic> handle(MethodCall call) async {
    final args = call.arguments as Map<dynamic, dynamic>;
    final id = args['id'] as String;
    if (call.method == 'screenClosed') {
      displays.markInteractiveWindow(id, false);
      await displays.cancelGesture();
      return null;
    }
    if (call.method == 'screenState') {
      displays.markInteractiveWindow(id, true);
    }
    final monitor = displays.monitors
        .where((entry) => entry.id == id && !entry.primary)
        .firstOrNull;
    final paused = !displays.liveCaptureEnabled || displays.pausedIds.contains(id);
    if (call.method == 'screenState') {
      final frame =
          paused || monitor == null ? null : displays.captureFrameFor(id);
      if (frame != null && frame.revision != args['revision']) {
        // Pace the capture worker at the child preview's consumption rate,
        // rather than regenerating huge BGRA frames on the main isolate.
        displays.markInteractiveFrameDelivered(id, frame.revision);
      }
      return {
        'monitor': monitor?.toMessage(),
        'paused': paused,
        'issue': displays.issueFor(id),
        'preview': displays.isPreview,
        // Child preview selects safe release-to-replay or experimental live
        // WM_MOUSE* without changing layout or adding another Windows cursor.
        'liveMessageMode': displays.virtualMessageInputEnabled,
        'revision': frame?.revision,
        if (frame != null && frame.revision != args['revision']) ...{
          'width': frame.width,
          'height': frame.height,
          if (frame.data case final bytes?) 'data': bytes,
          if (frame.sharedName case final name?) 'sharedName': name,
          if (frame.nativeSequence case final seq?) 'nativeSequence': seq,
        },
      };
    }
    // Release is unconditional: losing the monitor or pausing live capture
    // must never leave the real Windows left button held down.
    if (call.method == 'screenCancel' ||
        (call.method == 'screenRelease' && (monitor == null || paused))) {
      await displays.cancelGesture();
      return null;
    }
    if (call.method == 'screenKeepAlive') {
      displays.keepGestureAlive();
      return null;
    }
    if (monitor == null || paused) {
      throw PlatformException(code: 'unavailable', message: '当前屏幕无法操作');
    }

    DesktopPoint readPoint(List<dynamic> coords) {
      final point = DesktopPoint(coords[0] as int, coords[1] as int);
      if (!monitor.contains(point.x, point.y)) {
        throw PlatformException(code: 'outOfBounds', message: '屏幕位置已改变');
      }
      return point;
    }

    switch (call.method) {
      case 'screenPress':
        await displays.press(readPoint(args['point'] as List<dynamic>),
            args['buttons'] as int);
      case 'screenDrag':
        await displays.drag(readPoint(args['point'] as List<dynamic>));
      case 'screenRelease':
        await displays.release(readPoint(args['point'] as List<dynamic>));
      case 'screenAction':
        final points = (args['points'] as List<dynamic>).cast<List<dynamic>>();
        await displays.action(
            points.map(readPoint).toList(), args['buttons'] as int);
      case 'screenScroll':
        await displays.scrollAt(
            readPoint(args['point'] as List<dynamic>), args['delta'] as double);
      default:
        throw MissingPluginException(call.method);
    }
  }
}
