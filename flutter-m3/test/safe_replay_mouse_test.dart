import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/ui/monitor_surface.dart';

void main() {
  const target = MonitorInfo(
    id: 'HDMI',
    left: 1920,
    top: 0,
    width: 1920,
    height: 1080,
    primary: false,
  );

  testWidgets('safe mouse moves locally while held and replays only after up',
      (tester) async {
    final calls = <String>[];
    List<DesktopPoint>? lastPath;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 640,
          height: 360,
          child: MonitorSurface(
            monitor: target,
            enabled: true,
            onAction: (points, buttons) {
              calls.add('replay:$buttons');
              lastPath = points;
            },
            onScroll: (_, __) {},
            child: const ColoredBox(color: Colors.black),
          ),
        ),
      ),
    ));
    final surface = find.byType(MonitorSurface);
    final drag = await tester.startGesture(tester.getCenter(surface));
    await tester.pump();
    expect(calls, isEmpty);
    await drag.moveBy(const Offset(40, 20));
    await tester.pump();
    expect(calls, isEmpty);
    expect(find.byKey(const ValueKey('virtual-mouse-pointer')),
        findsOneWidget);
    await drag.moveBy(const Offset(50, 20));
    await tester.pump();
    expect(calls, isEmpty);
    await drag.up();
    await tester.pump();
    expect(calls, ['replay:1']);
    expect(lastPath, isNotNull);
    expect(lastPath!.length, greaterThanOrEqualTo(2));
    expect(lastPath!.first.x, inInclusiveRange(1920, 3839));
    expect(lastPath!.last.x, greaterThan(lastPath!.first.x));
  });

  testWidgets('tap sends a single bounded click on pointer up', (tester) async {
    final points = <DesktopPoint>[];
    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 640,
        height: 360,
        child: MonitorSurface(
          monitor: target,
          enabled: true,
          onAction: (path, _) => points.addAll(path),
          onScroll: (_, __) {},
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    ));
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(MonitorSurface)),
    );
    await tester.pump();
    expect(points, isEmpty);
    await drag.up();
    await tester.pump();
    expect(points.length, 1);
  });
}
