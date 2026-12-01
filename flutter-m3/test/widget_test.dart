import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';
import 'package:m3_dual_screen/controller/preview_display_controller.dart';
import 'package:m3_dual_screen/main.dart';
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

  testWidgets('macOS preview can switch display scenarios and theme',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialDualScreenApp(preview: true));
    await tester.pumpAndSettle();

    expect(find.text('macOS UI 预览 · 模拟数据'), findsOneWidget);
    expect(find.text('主屏幕'), findsOneWidget);
    expect(find.text('扩展屏幕'), findsOneWidget);
    expect(find.text('安全暂停'), findsOneWidget);
    expect(find.text('示例画面'), findsOneWidget);
    await tester.tap(find.byTooltip('切换浅色模式'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('切换深色模式'), findsOneWidget);

    final focusPrimary = find.descendant(
      of: find.byKey(const ValueKey('DEMO-1')),
      matching: find.widgetWithText(TextButton, '聚焦'),
    );
    await tester.ensureVisible(focusPrimary);
    await tester.tap(focusPrimary);
    await tester.pumpAndSettle();
    expect(find.text('主屏幕'), findsOneWidget);
    expect(find.text('扩展屏幕'), findsNothing);

    final scenarioMenu = find.byType(DropdownButton<PreviewScenario>);
    Future<void> chooseScenario(String label) async {
      await tester.tap(scenarioMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await chooseScenario('单屏');
    expect(find.textContaining('当前仅识别到 1 台显示器'), findsOneWidget);
    await chooseScenario('无显示器');
    expect(find.text('等待 Windows 显示器'), findsOneWidget);
    await chooseScenario('捕获失败');
    expect(find.text('画面暂时不可用，系统会自动重试'), findsOneWidget);

  });
}
