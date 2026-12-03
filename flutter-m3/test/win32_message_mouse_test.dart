import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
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

  test('a rejected BUTTONUP retains the hold for watchdog retry', () {
    final hold = VirtualMouseHoldState()
      ..begin(123, 1, const DesktopPoint(30, 40));
    var attempts = 0;
    void postUp(int hwnd, int buttons, DesktopPoint point) {
      attempts++;
      expect(hwnd, 123);
      expect(buttons, 1);
      if (attempts == 1) {
        throw StateError('PostMessageW rejected the button-up');
      }
      expect(point.x, 40);
    }

    expect(
      () => hold.release(
        const DesktopPoint(40, 50), postUp, targetExists: true,
      ),
      throwsStateError,
    );
    expect(hold.isHeld, isTrue);
    expect(hold.lastPoint?.x, 40);
    hold.cancel(postUp, targetExists: true);
    expect(attempts, 2);
    expect(hold.isHeld, isFalse);
  });

  test('cancel failure remains retryable; missing target clears safely', () {
    final hold = VirtualMouseHoldState()
      ..begin(400, 2, const DesktopPoint(-50, -20));
    expect(
      () => hold.cancel(
        (_, __, ___) => throw StateError('UIPI failure'),
        targetExists: true,
      ),
      throwsStateError,
    );
    expect(hold.isHeld, isTrue);
    hold.cancel(
      (_, __, ___) => fail('Should not post to destroyed HWND'),
      targetExists: false,
    );
    expect(hold.isHeld, isFalse);
  });

  test('successful button-up only clears the correct held state', () {
    final hold = VirtualMouseHoldState();
    expect(hold.isHeld, isFalse);
    hold.begin(20, 4, const DesktopPoint(10, 20));
    hold.move(const DesktopPoint(100, 200));
    var seen = false;
    hold.release(const DesktopPoint(110, 210), (hwnd, button, point) {
      seen = true;
      expect(hwnd, 20);
      expect(button, 4);
      expect(point.y, 210);
      expect(hold.isHeld, isTrue); // Not cleared before posting.
    }, targetExists: true);
    expect(seen, isTrue);
    expect(hold.isHeld, isFalse);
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
