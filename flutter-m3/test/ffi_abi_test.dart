import 'dart:ffi';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/native/win32_api.dart';

void main() {
  test('Win32 rectangle and monitor structures match x64 layout', () {
    expect(sizeOf<WinRect>(), 16);
    expect(sizeOf<WinPoint>(), 8);
    expect(sizeOf<WinMonitorInfoEx>(), 104);
    expect(sizeOf<WinBitmapInfoHeader>(), 40);
  });

  test('SendInput expects x64 INPUT (40) / MOUSEINPUT (32) bytes', () {
    if (sizeOf<IntPtr>() == 8) {
      expect(sizeOf<WinMouseInput>(), 32);
      expect(sizeOf<WinInput>(), 40);
    }
  });
}
