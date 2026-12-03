import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../core/monitor.dart';

enum PreviewLayout { overview, focus }

// Only one of data/sharedName is populated. A shared frame's raw pixels
// remain inside a Rust Windows mapping and never enter Flutter MethodChannel.
typedef ScreenFrame = ({
  int revision,
  int width,
  int height,
  Uint8List? data,
  String? sharedName,
  int? nativeSequence,
});

abstract class DisplayModel extends ChangeNotifier {
  bool get isPreview => false;
  // Preview controllers can remain simulated; real Windows capture is opt-in.
  bool get liveCaptureEnabled => true;
  void setLiveCaptureEnabled(bool enabled) {}
  // Emergency opt-out for window routing, without changing the UI layout.
  bool get windowRoutingEnabled => false;
  void setWindowRoutingEnabled(bool enabled) {}
  List<MonitorInfo> get monitors;
  int get connectedCount => monitors.length;
  String? get activeMonitorId;
  Set<String> get pausedIds;
  String? get startupError;
  bool get recordingMode;
  bool get forceSafePreview;
  int get fps;
  bool get highQuality => true;
  void setHighQuality(bool enabled) {}
  // A virtual pointer does not teleport the physical Windows cursor; not
  // every legacy program responds to posted WM_MOUSE messages.
  bool get virtualMessageInputEnabled => false;
  void setVirtualMessageInputEnabled(bool enabled) {}
  PreviewLayout get layout;

  ui.Image? frameFor(String id);
  ScreenFrame? captureFrameFor(String id) => null;
  // A separate interactive child should own frame decoding while it is open.
  void markInteractiveWindow(String monitorId, bool active) {}
  // A child window asks for a specific raw BGRA revision. This gates the
  // native worker until the child has actually requested the previous frame.
  void markInteractiveFrameDelivered(String monitorId, int revision) {}
  String? issueFor(String id);
  Future<void> start();
  void chooseMonitor(String id);
  void changeLayout(PreviewLayout value);
  void changeFps(int value);
  void setRecordingMode(bool value);
  void setForceSafePreview(bool value);
  void detectNow();
  // Streaming operations are optional for preview-only controllers.
  // In production these are implemented by the isolated Win32 input worker.
  Future<void> press(DesktopPoint point, int buttons) async {}
  Future<void> drag(DesktopPoint point) async {}
  Future<void> release(DesktopPoint point) async {}
  Future<void> cancelGesture() async {}
  void keepGestureAlive() {}

  Future<void> action(List<DesktopPoint> points, int buttons);
  Future<void> scrollAt(DesktopPoint point, double deltaY);
}
