import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/native/win32_api.dart';
import 'package:m3_dual_screen/native/windows_input_worker.dart';

void main() {
  test('virtual input preserves Windows extended desktop signed coordinates',
      () {
    final path = [
      const DesktopPoint(-2500, -200),
      const DesktopPoint(-2000, 100),
      const DesktopPoint(1300, 850),
    ];
    expect(WindowsInputWorker.encodePath(path), [
      [-2500, -200],
      [-2000, 100],
      [1300, 850],
    ]);
  });

  test('long drags keep both endpoints and are bounded', () {
    final points = [
      for (var i = 0; i < 200; i++) DesktopPoint(i - 80, 400 + i),
    ];
    final sampled = Win32Api.sampleDragPath(points);
    expect(sampled.length, lessThanOrEqualTo(24));
    expect(sampled.first.x, points.first.x);
    expect(sampled.last.y, points.last.y);
    for (var i = 1; i < sampled.length; i++) {
      expect(sampled[i].x, greaterThan(sampled[i - 1].x));
    }
  });

  test('short drags and clicks preserve the exact original path', () {
    final points = [
      const DesktopPoint(10, 20),
      const DesktopPoint(21, 31),
    ];
    expect(Win32Api.sampleDragPath(points), points);
    expect(Win32Api.sampleDragPath([points.first]), [points.first]);
  });

  test('input worker may be safely disposed before starting', () {
    final worker = WindowsInputWorker();
    expect(worker.ready, isFalse);
    worker.dispose();
    worker.dispose();
    expect(worker.ready, isFalse);
  });
}
