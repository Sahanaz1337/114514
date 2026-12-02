import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';

void main() {
  test('first thumbnail frame is rendered immediately', () {
    expect(DisplayController.thumbnailDecodeDue(null, 1000), isTrue);
  });

  test('thumbnails skip rapid frames while preserving a stable refresh', () {
    const first = 1000;
    expect(DisplayController.thumbnailDecodeDue(first, 1080), isFalse);
    expect(DisplayController.thumbnailDecodeDue(first, 1299), isFalse);
    expect(DisplayController.thumbnailDecodeDue(first, 1300), isTrue);
    expect(DisplayController.thumbnailDecodeDue(first, 1500), isTrue);
  });

  test('nonmonotonic clocks do not spuriously render extra frames', () {
    expect(DisplayController.thumbnailDecodeDue(2000, 1990), isFalse);
  });
}
