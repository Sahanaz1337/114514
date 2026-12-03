import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';

void main() {
  test('the mirror-safe mode is enabled by default', () {
    final controller = DisplayController();
    expect(controller.forceSafePreview, isTrue);
    expect(controller.recordingMode, isFalse);
    // v0.6.0 defaults to 16 FPS with a supported range of 2..20.
    // Safe preview stays enabled; FPS alone must not start capture.
    expect(controller.fps, 16);
    expect(controller.fps, inInclusiveRange(2, 20));
    controller.dispose();
  });

  test('capture FPS remains bounded to the configured 2..20 range', () {
    final controller = DisplayController();
    addTearDown(controller.dispose);
    controller.changeFps(100);
    expect(controller.fps, 20);
    controller.changeFps(-10);
    expect(controller.fps, 2);
    expect(controller.forceSafePreview, isTrue);
    expect(controller.liveCaptureEnabled, isFalse);
  });
}
