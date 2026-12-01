import 'dart:io';

import 'package:flutter/material.dart';

import 'controller/display_controller.dart';
import 'controller/display_model.dart';
import 'controller/preview_display_controller.dart';
import 'theme/app_theme.dart';
import 'ui/dashboard.dart';
import 'ui/mac_preview_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialDualScreenApp(preview: Platform.isMacOS));
}

class MaterialDualScreenApp extends StatefulWidget {
  const MaterialDualScreenApp({super.key, this.preview = false});

  final bool preview;

  @override
  State<MaterialDualScreenApp> createState() => _MaterialDualScreenAppState();
}

class _MaterialDualScreenAppState extends State<MaterialDualScreenApp> {
  late final DisplayModel _displays =
      widget.preview ? PreviewDisplayController() : DisplayController();
  ThemeMode _themeMode = ThemeMode.dark;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _displays.start();
    });
  }

  @override
  void dispose() {
    _displays.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displays = _displays;
    final dashboard = DashboardScreen(
      displays: displays,
      isDark: _themeMode == ThemeMode.dark,
      onThemeChanged: (dark) => setState(
        () => _themeMode = dark ? ThemeMode.dark : ThemeMode.light,
      ),
    );
    return MaterialApp(
      title: '双屏工作台 · M3',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.make(Brightness.light),
      darkTheme: AppTheme.make(Brightness.dark),
      themeMode: _themeMode,
      home: displays is PreviewDisplayController
          ? MacPreviewShell(displays: displays, child: dashboard)
          : dashboard,
    );
  }
}
