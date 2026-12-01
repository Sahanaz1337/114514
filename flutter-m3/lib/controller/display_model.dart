import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../core/monitor.dart';

enum PreviewLayout { overview, focus }

abstract class DisplayModel extends ChangeNotifier {
  bool get isPreview => false;
  List<MonitorInfo> get monitors;
  int get connectedCount => monitors.length;
  String? get activeMonitorId;
  Set<String> get pausedIds;
  String? get startupError;
  bool get recordingMode;
  bool get forceSafePreview;
  int get fps;
  PreviewLayout get layout;

  ui.Image? frameFor(String id);
  String? issueFor(String id);
  Future<void> start();
  void chooseMonitor(String id);
  void changeLayout(PreviewLayout value);
  void changeFps(int value);
  void setRecordingMode(bool value);
  void setForceSafePreview(bool value);
  void detectNow();
  Future<void> action(List<DesktopPoint> points, int buttons);
  Future<void> scrollAt(DesktopPoint point, double deltaY);
}
