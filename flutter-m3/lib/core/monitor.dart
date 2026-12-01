import 'dart:math' as math;
import 'package:flutter/foundation.dart';

/// Coordinates are Windows virtual-desktop physical pixels; x/y can be negative.
@immutable
class MonitorInfo {
  const MonitorInfo({
    required this.id,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.primary,
  });

  final String id;
  final int left;
  final int top;
  final int width;
  final int height;
  final bool primary;

  int get right => left + width;
  int get bottom => top + height;
  String get label => primary ? '主屏幕' : '扩展屏幕';
  String get subtitle => '$width × $height · $id';

  Map<String, Object> toMessage() => {
        'id': id,
        'left': left,
        'top': top,
        'width': width,
        'height': height,
      };

  bool contains(int x, int y) =>
      x >= left && y >= top && x < right && y < bottom;

  bool overlaps(DesktopRect other) =>
      math.max(left, other.left) < math.min(right, other.right) &&
      math.max(top, other.top) < math.min(bottom, other.bottom);

  @override
  bool operator ==(Object other) =>
      other is MonitorInfo &&
      other.id == id &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height &&
      other.primary == primary;

  @override
  int get hashCode => Object.hash(id, left, top, width, height, primary);
}

@immutable
class DesktopRect {
  const DesktopRect(this.left, this.top, this.right, this.bottom);
  final int left;
  final int top;
  final int right;
  final int bottom;
}

@immutable
class DesktopPoint {
  const DesktopPoint(this.x, this.y);
  final int x;
  final int y;

  @override
  String toString() => '($x, $y)';
}
