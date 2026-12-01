import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'controller/display_controller.dart';
import 'controller/display_model.dart';
import 'controller/preview_display_controller.dart';
import 'controller/screen_windows.dart';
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.displays.start();
    });
  }

  @override
  void dispose() {
    widget.displays.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displays = widget.displays;
    return MaterialApp(
      title: '双屏工作台',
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
