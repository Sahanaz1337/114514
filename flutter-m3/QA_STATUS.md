# QA 状态 (v0.5, 2026-12-01)

| 项目 | 状态 | 证据范围 |
|---|---|---|
| Dart 语法分隔符与相对导入静态检查 | PASS | 离线 Pygments 词法检查，不等同 Dart analyzer |
| 必需 Win32 API / 无驱动注入静态扫描 | PASS | 文本检查（不能证明未调用未列出的其他 API） |
| Material 3 / 15 项加粗 token | PASS | 源码静态检查 |
| 负坐标/letterbox 参考验算 | PASS | Python 5,000 组基准情形；Flutter 的 Dart 测试待运行 |
| Flutter analyze | NOT RUN | 环境无 Flutter SDK |
| Flutter test | NOT RUN | 环境无 Flutter SDK |
| Flutter Windows Release build | NOT RUN | 环境无 Windows + MSVC |
| HDMI 物理双屏、拖拽、热插拔、混合 DPI | NOT RUN | 无 Windows 实机双屏 |
| 闪烁彻底消除 | NOT VERIFIED | 代码防护有改进，仍待实测 |

成功运行 `build-and-run-m3.cmd` 后，PowerShell 应显示 `[PASS] FLUTTER_M3_EXE=...DualScreenStudio_M3.exe`，并自动启动 **这个** EXE。不能使用旧 Rust EXE 的 `[PASS]` 行来代表 Flutter M3 验证成功。
