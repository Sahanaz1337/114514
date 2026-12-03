import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/native/child_frame_gate.dart';

void main() {
  test('only the requested child revision releases one in-flight frame', () {
    final gate = ChildFrameGate()..hold('HDMI', 21, 1000);
    expect(gate.pendingRevision('HDMI'), 21);
    expect(gate.delivered('HDMI', 20), isFalse);
    expect(gate.pendingRevision('HDMI'), 21);
    expect(gate.delivered('HDMI', 21), isTrue);
    expect(gate.delivered('HDMI', 21), isFalse);
    expect(gate.pendingRevision('HDMI'), isNull);
  });

  test('different monitors have independent delivery acknowledgements', () {
    final gate = ChildFrameGate()
      ..hold('DISPLAY2', 1, 1000)
      ..hold('DISPLAY3', 2, 1200);
    expect(gate.delivered('DISPLAY2', 1), isTrue);
    expect(gate.pendingRevision('DISPLAY3'), 2);
    expect(gate.release('DISPLAY3'), isTrue);
    expect(gate.release('DISPLAY3'), isFalse);
  });

  test('abandoned child frame expires, but recent frames remain blocked', () {
    final gate = ChildFrameGate()
      ..hold('OLD', 12, 1000)
      ..hold('NEW', 13, 3000);
    expect(gate.expired(3199), isEmpty);
    expect(gate.expired(3200), ['OLD']);
    expect(gate.release('OLD'), isTrue);
    expect(gate.expired(3200), isEmpty);
    expect(gate.pendingRevision('NEW'), 13);
  });

  test('clear on capture pause cannot retain a stale deadline', () {
    final gate = ChildFrameGate()..hold('HDMI', 10, 1000);
    gate.clear();
    expect(gate.expired(9000), isEmpty);
    expect(gate.pendingRevision('HDMI'), isNull);
  });
}
