import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/native/frame_change_filter.dart';

void main() {
  test('first frame is sent, unchanged frames do not flood the UI', () {
    final filter = FrameChangeFilter(maxQuietMilliseconds: 500);
    final image = Uint8List(16 * 16 * 4);
    expect(filter.shouldSend('HDMI', image, 16, 16, 1000), isTrue);
    expect(filter.shouldSend('HDMI', image, 16, 16, 1100), isFalse);
    expect(filter.shouldSend('HDMI', image, 16, 16, 1499), isFalse);
    expect(filter.shouldSend('HDMI', image, 16, 16, 1500), isTrue);
  });

  test('changed sampled pixels are delivered immediately', () {
    final filter = FrameChangeFilter();
    final image = Uint8List(16 * 16 * 4);
    expect(filter.shouldSend('HDMI', image, 16, 16, 0), isTrue);
    image[32] = 128;
    expect(filter.shouldSend('HDMI', image, 16, 16, 10), isTrue);
    expect(filter.shouldSend('HDMI', image, 16, 16, 11), isFalse);
  });

  test('unobserved pixel changes still recover on forced refresh', () {
    final filter = FrameChangeFilter(maxQuietMilliseconds: 500);
    final image = Uint8List(16 * 16 * 4);
    expect(filter.shouldSend('HDMI', image, 16, 16, 0), isTrue);
    image[31] = 255; // Not on the sparse sampling grid.
    expect(filter.shouldSend('HDMI', image, 16, 16, 100), isFalse);
    expect(filter.shouldSend('HDMI', image, 16, 16, 500), isTrue);
  });

  test('different monitors and changed geometry maintain independent state', () {
    final filter = FrameChangeFilter();
    final image = Uint8List(16 * 16 * 4);
    expect(filter.shouldSend('A', image, 16, 16, 0), isTrue);
    expect(filter.shouldSend('B', image, 16, 16, 10), isTrue);
    expect(filter.shouldSend('A', image, 16, 16, 10), isFalse);
    expect(filter.shouldSend('A', Uint8List(8 * 16 * 4), 8, 16, 11),
        isTrue);
    filter.forget('B');
    expect(filter.shouldSend('B', image, 16, 16, 12), isTrue);
  });

  test('reject corrupted dimensions safely', () {
    final filter = FrameChangeFilter();
    expect(filter.shouldSend('A', Uint8List(12), 2, 2, 0), isFalse);
    expect(filter.shouldSend('A', Uint8List(0), 0, 0, 0), isFalse);
  });
}
