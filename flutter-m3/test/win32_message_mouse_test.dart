import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/native/win32_message_mouse.dart';

void main() {
  test('client coordinate packing preserves signed virtual coordinates', () {
    expect(Win32MessageMouse.coordinateParam(20, 30), 0x001e0014);
    expect(Win32MessageMouse.coordinateParam(-1, -2), 0xfffeffff);
    expect(Win32MessageMouse.coordinateParam(32767, -32768), 0x80007fff);
  });

  test('left held mouse messages and wparam bit stay consistent', () {
    expect(Win32MessageMouse.flags(1), 0x0001);
    expect(Win32MessageMouse.downMessage(1), 0x0201);
    expect(Win32MessageMouse.upMessage(1), 0x0202);
  });

  test('right/middle buttons generate their respective window messages', () {
    expect(Win32MessageMouse.flags(2), 0x0002);
    expect(Win32MessageMouse.downMessage(2), 0x0204);
    expect(Win32MessageMouse.upMessage(2), 0x0205);
    expect(Win32MessageMouse.flags(4), 0x0010);
    expect(Win32MessageMouse.downMessage(4), 0x0207);
    expect(Win32MessageMouse.upMessage(4), 0x0208);
  });
}
