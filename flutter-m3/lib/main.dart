import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'controller/display_controller.dart';
import 'controller/display_model.dart';
import 'controller/preview_display_controller.dart';
import 'controller/screen_windows.dart';
import 'native/win32_api.dart';
import 'native/window_router.dart';
import 'core/monitor.dart';
import 'theme/app_theme.dart';
import 'ui/dashboard.dart';
import 'ui/mac_preview_shell.dart';
import 'ui/screen_window.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isWindows && !Platform.isMacOS) {
    runApp(
      MaterialDualScreenApp(
        displays: DisplayController(),
        onOpen: (_, _) async => throw UnsupportedError('Desktop window'),
      ),
    );
    return;
  }

  await windowManager.ensureInitialized();
  await windowManager.setTitleBarStyle(
    TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );
  await windowManager.setMinimumSize(const Size(600, 420));

  final current = await WindowController.fromCurrentEngine();
  // Prefer primary monitor before either Flutter engine paints its first frame.
  // The controller also periodically enforces this after startup.
  _pinOwnWindowsToPrimaryAtStartup();
  final arguments = ScreenWindowArguments.parse(current.arguments);
  if (arguments != null) {
    await windowManager.setTitle(arguments.title);
    runApp(ScreenWindow(arguments: arguments));
    return;
  }

  final displays = Platform.isMacOS
      ? PreviewDisplayController()
      : DisplayController();
  final windows = ScreenWindows(current, displays);
  await current.setWindowMethodHandler(windows.handle);
  await LiquidGlassWidgets.initialize();
  runApp(
    LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialDualScreenApp(
        displays: displays,
        onOpen: windows.open,
        windowsChrome: true,
      ),
    ),
  );
}

void _pinOwnWindowsToPrimaryAtStartup() {
  if (!Platform.isWindows) return;
  try {
    final api = Win32Api();
    final native = Win32WindowRouteBackend(api);
    final primary = api.monitors().where((m) => m.primary).firstOrNull;
    if (primary == null) return;
    for (final window in native.windows()) {
      if (window.processId == native.selfPid &&
          !WindowRouter.withinPrimary(window.bounds, primary, margin: 12)) {
        native.move(window, primary);
      }
    }
  } catch (_) {
    // Failure of window placement must not stop the Material 3 application.
  }
}

class MaterialDualScreenApp extends StatefulWidget {
  const MaterialDualScreenApp({
    super.key,
    required this.displays,
    required this.onOpen,
    this.windowsChrome = false,
  });

  final DisplayModel displays;
  final Future<void> Function(MonitorInfo, String) onOpen;
  final bool windowsChrome;

  @override
  State<MaterialDualScreenApp> createState() => _MaterialDualScreenAppState();
}

class _MaterialDualScreenAppState extends State<MaterialDualScreenApp> {
  final _snackbarKey = GlobalKey<ScaffoldMessengerState>();

  bool _handleSafetyShortcut(KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.keyL &&
            event.logicalKey != LogicalKeyboardKey.keyR &&
            event.logicalKey != LogicalKeyboardKey.keyQ &&
            event.logicalKey != LogicalKeyboardKey.keyM)) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed || !keyboard.isShiftPressed) {
      return false;
    }
    final isRouting = event.logicalKey == LogicalKeyboardKey.keyR;
    final isQuality = event.logicalKey == LogicalKeyboardKey.keyQ;
    final isMouseMode = event.logicalKey == LogicalKeyboardKey.keyM;
    final bool enabled;
    final String message;
    if (isMouseMode) {
      widget.displays.setVirtualMessageInputEnabled(
        !widget.displays.virtualMessageInputEnabled,
      );
      enabled = widget.displays.virtualMessageInputEnabled;
      message = enabled
          ? '虚拟输入：主屏指针不再跳往扩展屏（部分应用可能不响应）'
          : '兼容输入：使用 Windows 共享光标（可能中断拖拽）';
    } else if (isQuality) {
      widget.displays.setHighQuality(!widget.displays.highQuality);
      enabled = widget.displays.highQuality;
      message = enabled
          ? '高清模式：优先 Rust DXGI，失败时使用 GDI'
          : '流畅模式：GDI 低分辨率';
    } else if (isRouting) {
      if (!Platform.isWindows) return false;
      widget.displays.setWindowRoutingEnabled(
        !widget.displays.windowRoutingEnabled,
      );
      enabled = widget.displays.windowRoutingEnabled;
      message = enabled ? '自动窗口路由已开启' : '自动窗口路由已暂停';
    } else {
      widget.displays.setLiveCaptureEnabled(
        !widget.displays.liveCaptureEnabled,
      );
      enabled = widget.displays.liveCaptureEnabled;
      message = enabled ? '实时画面已开启' : '实时画面已暂停';
    }
    final messenger = _snackbarKey.currentState;
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
    return true;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleSafetyShortcut);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.displays.start();
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleSafetyShortcut);
    widget.displays.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displays = widget.displays;
    return MaterialApp(
      title: '双屏工作台',
      scaffoldMessengerKey: _snackbarKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.make(Brightness.light),
      darkTheme: AppTheme.make(Brightness.dark),
      home: DashboardScreen(
        displays: displays,
        onOpen: widget.onOpen,
        showWindowControls: widget.windowsChrome,
        previewTools: displays is PreviewDisplayController
            ? MacPreviewScenarioMenu(displays: displays)
            : null,
      ),
    );
  }
}
