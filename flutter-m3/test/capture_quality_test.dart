import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';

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

  test('GDI compatible profile can be selected without starting Win32', () {
    final displays = DisplayController();
    addTearDown(displays.dispose);
    displays.setHighQuality(false);
    displays.changeFps(12);
    expect(displays.fps, 12);
    expect(displays.highQuality, isFalse);
  });
}
