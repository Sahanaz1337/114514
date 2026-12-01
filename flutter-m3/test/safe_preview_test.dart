import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';

void main() {
  test('the mirror-safe mode is enabled by default', () {
    final controller = DisplayController();
    expect(controller.forceSafePreview, isTrue);
    expect(controller.recordingMode, isFalse);
    expect(controller.fps, inInclusiveRange(2, 15));
    controller.dispose();
  });
}
