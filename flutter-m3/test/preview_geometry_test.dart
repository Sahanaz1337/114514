import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/core/preview_geometry.dart';

void main() {
  const leftDisplay = MonitorInfo(
    id: r'\\.\DISPLAY2',
    left: -1920,
    top: 0,
    width: 1920,
    height: 1080,
    primary: false,
  );

  test('negative-coordinate monitor top-left maps to true virtual desktop', () {
    final p = previewToDesktop(
      monitor: leftDisplay,
      local: const Offset(0, 0),
      viewport: const Size(960, 540),
    );
    expect(p?.x, -1920);
    expect(p?.y, 0);
  });

  test('last physical pixel is within display bounds', () {
    final p = previewToDesktop(
      monitor: leftDisplay,
      local: const Offset(960, 540),
      viewport: const Size(960, 540),
    );
    expect(p?.x, -1);
    expect(p?.y, 1079);
  });

  test('letterbox margin is rejected instead of clicking wrong monitor', () {
    expect(previewToDesktop(
      monitor: leftDisplay,
      local: const Offset(500, 50),
      viewport: const Size(1000, 1000),
    ), isNull);
  });

  test('center of tall preview maps to screen center', () {
    final p = previewToDesktop(
      monitor: leftDisplay,
      local: const Offset(500, 500),
      viewport: const Size(1000, 1000),
    );
    expect(p?.x, closeTo(-960, 1));
    expect(p?.y, closeTo(540, 1));
  });

  test('empty preview returns null, not division by zero', () {
    expect(previewToDesktop(
      monitor: leftDisplay,
      local: Offset.zero,
      viewport: Size.zero,
    ), isNull);
  });

  test('monitor overlap detects own-window capture risk', () {
    expect(leftDisplay.overlaps(const DesktopRect(-500, 10, 200, 500)), isTrue);
    expect(leftDisplay.overlaps(const DesktopRect(0, 0, 800, 600)), isFalse);
  });
}
