import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'monitor.dart';

/// Maps a mouse position in a BoxFit.contain Flutter preview to the absolute
/// Windows virtual desktop, excluding the letterboxed regions.
DesktopPoint? previewToDesktop({
  required MonitorInfo monitor,
  required Offset local,
  required Size viewport,
}) {
  if (viewport.width <= 0 || viewport.height <= 0 ||
      monitor.width <= 0 || monitor.height <= 0) {
    return null;
  }
  final scale = math.min(viewport.width / monitor.width,
      viewport.height / monitor.height);
  final drawWidth = monitor.width * scale;
  final drawHeight = monitor.height * scale;
  final offsetX = (viewport.width - drawWidth) / 2;
  final offsetY = (viewport.height - drawHeight) / 2;
  final x = (local.dx - offsetX) / drawWidth;
  final y = (local.dy - offsetY) / drawHeight;
  if (!x.isFinite || !y.isFinite || x < 0 || y < 0 || x > 1 || y > 1) {
    return null;
  }
  return DesktopPoint(
    monitor.left + (x * (monitor.width - 1)).round(),
    monitor.top + (y * (monitor.height - 1)).round(),
  );
}
