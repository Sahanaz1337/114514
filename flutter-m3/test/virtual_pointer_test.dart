import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/ui/monitor_surface.dart';

void main() {
  const monitor = MonitorInfo(
    id: 'HDMI', left: 1920, top: 0,
    width: 1920, height: 1080, primary: false,
  );

  testWidgets('virtual cursor appears on hover without changing layout', (
    tester,
  ) async {
    final clicks = <List<DesktopPoint>>[];
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 640, height: 360,
          child: MonitorSurface(
            monitor: monitor,
            enabled: true,
            onAction: (points, buttons) => clicks.add(points),
            onScroll: (_, __) {},
            child: const ColoredBox(color: Colors.black),
          ),
        ),
      ),
    ));

    final surface = find.byType(MonitorSurface);
    final before = tester.getSize(surface);
    expect(before, const Size(640, 360));
    expect(find.byKey(const ValueKey('virtual-mouse-pointer')), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(surface));
    await tester.pump();

    expect(find.byKey(const ValueKey('virtual-mouse-pointer')),
        findsOneWidget);
    expect(tester.getSize(surface), before);
    await tester.tapAt(tester.getCenter(surface));
    await tester.pump();
    expect(clicks, isNotEmpty);
    expect(clicks.single.single.x, inInclusiveRange(1920, 3839));
    await mouse.removePointer();
  });

  testWidgets('disabled previews do not create virtual cursors', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 640, height: 360,
        child: MonitorSurface(
          monitor: monitor,
          enabled: false,
          onAction: (_, __) {},
          onScroll: (_, __) {},
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    ));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(MonitorSurface)));
    await tester.pump();
    expect(find.byKey(const ValueKey('virtual-mouse-pointer')), findsNothing);
    await mouse.removePointer();
  });
}
