import 'package:flutter/material.dart';

import 'controller/display_controller.dart';
import 'theme/app_theme.dart';
import 'ui/dashboard.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialDualScreenApp());
}

class MaterialDualScreenApp extends StatefulWidget {
  const MaterialDualScreenApp({super.key});

  @override
  State<MaterialDualScreenApp> createState() => _MaterialDualScreenAppState();
}

class _MaterialDualScreenAppState extends State<MaterialDualScreenApp> {
  final DisplayController _displays = DisplayController();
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
  Widget build(BuildContext context) => MaterialApp(
        title: '双屏工作台 · M3',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.make(Brightness.light),
        darkTheme: AppTheme.make(Brightness.dark),
        themeMode: _themeMode,
        home: DashboardScreen(
          displays: _displays,
          isDark: _themeMode == ThemeMode.dark,
          onThemeChanged: (dark) => setState(
            () => _themeMode = dark ? ThemeMode.dark : ThemeMode.light,
          ),
        ),
      );
}
