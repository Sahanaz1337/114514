import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';
import 'package:m3_dual_screen/theme/app_theme.dart';
import 'package:m3_dual_screen/ui/dashboard.dart';

void main() {
  testWidgets('Material 3 dashboard is rendered without running Windows FFI',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final displays = DisplayController();
    addTearDown(displays.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.make(Brightness.dark),
      home: DashboardScreen(
        displays: displays,
        isDark: true,
        onThemeChanged: (_) {},
      ),
    ));
    expect(find.text('MATERIAL 3 DESKTOP'), findsOneWidget);
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('双屏'), findsWidgets);
    expect(find.text('扩展屏幕待连接'), findsNothing); // no enumerated screens
  });
}
