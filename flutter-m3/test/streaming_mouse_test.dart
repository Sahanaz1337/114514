import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/ui/monitor_surface.dart';

void main() {
  const monitor = MonitorInfo(
    id: 'HDMI', left: -1920, top: 0,
    width: 1920, height: 1080, primary: false,
  );

  testWidgets('left button is sent on down, not replayed after release', (
    tester,
  ) async {
    final operations = <String>[];
    final points = <DesktopPoint>[];
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 640, height: 360,
          child: MonitorSurface(
            monitor: monitor,
            enabled: true,
            onPress: (p, buttons) {
              operations.add('down:$buttons');
              points.add(p);
            },
            onDrag: (p) {
              operations.add('move');
              points.add(p);
            },
            onRelease: (p) {
              operations.add('up');
              points.add(p);
            },
            onCancel: () => operations.add('cancel'),
            onKeepAlive: () => operations.add('heartbeat'),
            onAction: (_, __) => operations.add('legacy'),
            onScroll: (_, __) {},
            child: const ColoredBox(color: Colors.black),
          ),
        ),
      ),
    ));

    final surface = find.byType(MonitorSurface);
    final start = tester.getCenter(surface);
    final held = await tester.startGesture(start);
    await tester.pump();
    expect(operations.first, 'down:1');
    expect(operations.where((x) => x == 'legacy'), isEmpty);
    expect(points.first.x, inInclusiveRange(-1920, -1));

    await held.moveBy(const Offset(60, 30));
    await tester.pump();
    expect(operations, contains('move'));
    expect(operations, isNot(contains('up')));

    await tester.pump(const Duration(milliseconds: 500));
    expect(operations, contains('heartbeat'));
    await held.up();
    await tester.pump();
    expect(operations.last, 'up');
    expect(operations, isNot(contains('legacy')));
  });

  testWidgets('pointer cancellation releases remote button immediately', (
    tester,
  ) async {
    final operations = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 640, height: 360,
        child: MonitorSurface(
          monitor: monitor,
          enabled: true,
          onPress: (_, __) => operations.add('down'),
          onDrag: (_) {},
          onRelease: (_) => operations.add('up'),
          onCancel: () => operations.add('cancel'),
          onAction: (_, __) {},
          onScroll: (_, __) {},
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    ));
    final held = await tester.startGesture(
      tester.getCenter(find.byType(MonitorSurface)),
    );
    await tester.pump();
    await held.cancel();
    await tester.pump();
    expect(operations, ['down', 'cancel']);
  });
}
