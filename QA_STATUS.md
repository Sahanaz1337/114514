# v0.5 交付验证摘要

源代码重写/升级包已准备；静态检查通过。没有本地 Windows Flutter 构建结果，不能将 ZIP 称为可直接运行的 EXE。

新文件：`flutter-m3/`、`build-m3.cmd`、`run-m3.cmd`、`build-and-run-m3.cmd`。

必须在 Windows 完成：Flutter SDK/Visual Studio C++ 环境检查、`flutter analyze`、`flutter test`、`flutter build windows --release`、外接扩展屏及输入功能验收。

旧 `dist\dual-screen-console-dxgi.exe` 和 `dist\dual-screen-console-gdi.exe` 均不会被覆盖，它们继续是旧 Win32 UI。
