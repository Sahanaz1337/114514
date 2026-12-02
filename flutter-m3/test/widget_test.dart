import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:m3_dual_screen/controller/display_controller.dart';
import 'package:m3_dual_screen/controller/preview_display_controller.dart';
import 'package:m3_dual_screen/controller/screen_windows.dart';
import 'package:m3_dual_screen/main.dart';
import 'package:m3_dual_screen/ui/dashboard.dart';
import 'package:m3_dual_screen/ui/empty_state.dart';
import 'package:m3_dual_screen/ui/monitor_surface.dart';
import 'package:m3_dual_screen/ui/screen_window.dart';
import 'package:m3_dual_screen/ui/windows_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Ctrl+Shift+L toggles capture without changing the M3 layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final displays = _SafetyShortcutPreview();
    await tester.pumpWidget(
      MaterialDualScreenApp(
        displays: displays,
        onOpen: (_, _) async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GlassButton), findsNWidgets(2));
    expect(displays.liveCaptureEnabled, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyL);
    await tester.pump();
    expect(displays.liveCaptureEnabled, isTrue);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyL);
    await tester.pump();
    expect(displays.liveCaptureEnabled, isFalse);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Device home renders without running Windows FFI', (
    tester,
  ) async {
    final displays = DisplayController();
    addTearDown(displays.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: DashboardScreen(displays: displays, onOpen: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('设备'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('双屏工作台'), findsNothing);
    expect(find.text('偏好设置'), findsNothing);
    final empty = find.byType(EmptyState);
    expect(
      find.descendant(of: empty, matching: find.text('无显示器')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: empty,
        matching: find.byIcon(Icons.desktop_windows_outlined),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: empty, matching: find.text('暂无收藏')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: empty,
        matching: find.byIcon(Icons.star_outline_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'Capture failure is shown inside the screen below a stable title',
    (tester) async {
      const windowManager = MethodChannel('window_manager');
      const screenChannel = MethodChannel(
        'mixin.one/desktop_multi_window/channels',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(windowManager, (_) async => false);
      String? issue = '模拟捕获失败';
      messenger.setMockMethodCallHandler(
        screenChannel,
        (_) async => {
          'monitor': {
            'id': 'DEMO-2',
            'left': 0,
            'top': 0,
            'width': 1600,
            'height': 900,
          },
          'paused': false,
          'preview': true,
          'issue': issue,
        },
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(windowManager, null);
        messenger.setMockMethodCallHandler(screenChannel, null);
      });

      await tester.pumpWidget(
        const ScreenWindow(
          arguments: ScreenWindowArguments('host', 'DEMO-2', '扩展屏 1'),
        ),
      );
      await tester.pump();
      final toolbar = find.byType(WindowsWindowToolbar);
      final unavailable = find.text('画面暂不可用');
      final icon = find.byIcon(Icons.videocam_off_outlined);
      expect(
        find.descendant(of: toolbar, matching: find.text('扩展屏 1')),
        findsOneWidget,
      );
      expect(find.descendant(of: toolbar, matching: unavailable), findsNothing);
      expect(unavailable, findsOneWidget);
      expect(
        tester.getBottomLeft(icon).dy,
        lessThan(tester.getTopLeft(unavailable).dy),
      );
      expect(find.byType(MonitorSurface), findsNothing);

      issue = null;
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump();
      expect(unavailable, findsNothing);
      expect(find.byType(MonitorSurface), findsOneWidget);
      expect(find.text('扩展屏 1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('The preview opens only extended displays and saves favorites', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final opened = <String>[];
    await tester.pumpWidget(
      MaterialDualScreenApp(
        displays: PreviewDisplayController(),
        onOpen: (monitor, _) async => opened.add(monitor.id),
      ),
    );
    final firstCard = find.byKey(const ValueKey('DEMO-2'));
    final secondCard = find.byKey(const ValueKey('DEMO-3'));
    double opacity(Finder card) => tester
        .widget<Opacity>(
          find.descendant(of: card, matching: find.byType(Opacity)).first,
        )
        .opacity;
    final firstTitle = find.text('扩展屏 1');
    final entranceTop = tester.getTopLeft(firstTitle).dy;
    expect(opacity(firstCard), 0);
    expect(opacity(secondCard), 0);
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(firstCard), inExclusiveRange(0, 1));
    expect(opacity(secondCard), 0);
    await tester.pump(const Duration(milliseconds: 80));
    expect(opacity(secondCard), inExclusiveRange(0, opacity(firstCard)));
    await tester.pumpAndSettle();
    expect(entranceTop - tester.getTopLeft(firstTitle).dy, closeTo(42, 1));
    expect(find.byKey(const ValueKey('DEMO-1')), findsNothing);
    expect(find.text('扩展屏 1'), findsOneWidget);
    expect(find.text('扩展屏 2'), findsOneWidget);
    expect(find.byType(GlassButton), findsNWidgets(2));
    final card = tester.getRect(firstCard);
    final name = tester.getRect(find.text('扩展屏 1'));
    expect(name.top, greaterThan(card.center.dy));
    expect(name.bottom, lessThan(card.bottom));

    await tester.tap(find.text('收藏'));
    await tester.pump();
    expect(firstCard, findsNothing);
    expect(secondCard, findsNothing);
    expect(find.text('暂无收藏'), findsOneWidget);
    await tester.tap(find.text('设备'));
    await tester.pumpAndSettle();

    await tester.tap(firstCard);
    await tester.pumpAndSettle();
    expect(opened, ['DEMO-2']);

    final favorite = find.byTooltip('收藏扩展屏 2');
    expect(tester.getSize(favorite), const Size.square(44));
    await tester.tapAt(tester.getCenter(favorite) + const Offset(19, 0));
    await tester.pumpAndSettle();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getStringList('favoriteDisplays'), ['DEMO-3']);
    final leavingStart = tester.getCenter(firstCard);
    final favoriteStart = tester.getCenter(secondCard);
    await tester.tap(find.text('收藏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final leaving = tester.getCenter(firstCard);
    expect(leaving.dx, greaterThan(leavingStart.dx));
    expect(leaving.dx, lessThan(favoriteStart.dx));
    expect(firstCard.hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('扩展屏 1'), findsNothing);
    expect(find.text('扩展屏 2'), findsOneWidget);

    await tester.tap(find.text('设备'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2560');
    await tester.pumpAndSettle();
    expect(find.text('扩展屏 1'), findsOneWidget);
    expect(find.text('扩展屏 2'), findsNothing);
  });

  testWidgets('Sidebar follows dragging and settles by position and speed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialDualScreenApp(
        displays: PreviewDisplayController(),
        onOpen: (_, _) async {},
      ),
    );
    await tester.pumpAndSettle();

    final thumb = find.byKey(const ValueKey('sidebar-thumb'));
    final arrow = find.byKey(const ValueKey('sidebar-arrow'));
    final expand = find.byTooltip('展开侧栏');
    final heading = find.text('扩展显示器');
    final expandedLeft = tester.getTopLeft(heading).dx;
    final start = tester.getCenter(thumb);
    expect(start.dy, greaterThan(750));
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(
      const Offset(-52, 0),
      timeStamp: const Duration(milliseconds: 180),
    );
    await tester.pump();
    expect(tester.getTopLeft(heading).dx, closeTo(expandedLeft - 52, 1));
    await gesture.up(timeStamp: const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading).dx, expandedLeft);
    expect(thumb, findsOneWidget);
    expect(tester.widget<Transform>(arrow).transform.entry(0, 0), 1);

    await tester.timedDrag(
      thumb,
      const Offset(-125, 0),
      const Duration(milliseconds: 800),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      tester.widget<Transform>(arrow).transform.entry(0, 0),
      inExclusiveRange(-1, 1),
    );
    await tester.pumpAndSettle();
    expect(thumb, findsOneWidget);
    expect(
      tester.widget<Transform>(arrow).transform.entry(0, 0),
      closeTo(-1, .001),
    );
    expect(find.text('设备'), findsNothing);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading).dx, expandedLeft);
    expect(tester.widget<Transform>(arrow).transform.entry(0, 0), 1);

    await tester.fling(thumb, const Offset(-55, 0), 1450);
    await tester.pumpAndSettle();
    expect(expand, findsOneWidget);
  });

  testWidgets('Windows caption sends frame commands to its native window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const channel = MethodChannel('window_manager');
    final messenger = tester.binding.defaultBinaryMessenger;
    final commands = <String>[];
    var maximized = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isMaximized':
          return maximized;
        case 'isFullScreen':
          // The Windows drag handler checks full-screen state before dragging.
          return false;
        case 'maximize':
          maximized = true;
        case 'unmaximize':
          maximized = false;
      }
      commands.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialDualScreenApp(
        displays: PreviewDisplayController(),
        onOpen: (_, _) async {},
        windowsChrome: true,
      ),
    );
    await tester.pumpAndSettle();
    final toolbar = find.byType(WindowsWindowToolbar);
    final search = find.byType(TextField);
    final minimize = tester.getRect(find.byTooltip('最小化'));
    final searchRect = tester.getRect(search);
    expect(minimize.left - searchRect.right, closeTo(24, 1));
    expect(minimize.center.dy, closeTo(searchRect.center.dy, 4));
    await tester.enterText(search, '2560');
    await tester.pumpAndSettle();
    expect(find.text('扩展屏 1'), findsOneWidget);
    expect(find.text('扩展屏 2'), findsNothing);
    await tester.tap(find.byTooltip('最小化'));
    await tester.tap(find.byTooltip('最大化'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('还原窗口'));
    await tester.pumpAndSettle();
    await tester.dragFrom(
      tester.getTopLeft(toolbar) + const Offset(24, 20),
      const Offset(100, 0),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byTooltip('关闭窗口'));
    expect(commands, [
      'minimize',
      'maximize',
      'unmaximize',
      'startDragging',
      'close',
    ]);
    tester.view.physicalSize = const Size(600, 480);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _SafetyShortcutPreview extends PreviewDisplayController {
  bool _live = false;

  @override
  bool get liveCaptureEnabled => _live;

  @override
  void setLiveCaptureEnabled(bool value) {
    _live = value;
    notifyListeners();
  }
}
