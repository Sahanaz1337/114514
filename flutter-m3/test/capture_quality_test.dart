import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';
import 'package:m3_dual_screen/native/capture_worker.dart';

void main() {
  test('clear DXGI quality is the default, profiles can switch at runtime', () {
    final displays = DisplayController();
    addTearDown(displays.dispose);
    expect(displays.highQuality, isTrue);
    expect(displays.fps, 16);

    displays.setHighQuality(false);
    expect(displays.highQuality, isFalse);

    displays.setHighQuality(true);
    expect(displays.highQuality, isTrue);
  });

  test('dashboard capture is limited to 3 FPS without an active child', () {
    expect(CaptureWorker.effectiveCaptureFps(
      interactive: false, dxgi: false, requestedFps: 16,
    ), 3);
    expect(CaptureWorker.effectiveCaptureFps(
      interactive: false, dxgi: true, requestedFps: 16,
    ), 3);
  });

  test('interactive GDI is bounded while DXGI uses the requested FPS', () {
    expect(CaptureWorker.effectiveCaptureFps(
      interactive: true, dxgi: false, requestedFps: 16,
    ), 10);
    expect(CaptureWorker.effectiveCaptureFps(
      interactive: true, dxgi: true, requestedFps: 16,
    ), 16);
  });

  test('GDI compatible profile can be selected without starting Win32', () {
    final displays = DisplayController();
    addTearDown(displays.dispose);
    displays.setHighQuality(false);
    displays.changeFps(12);
    expect(displays.fps, 12);
    expect(displays.highQuality, isFalse);
  });
}
