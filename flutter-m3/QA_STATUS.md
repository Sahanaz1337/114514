# QA 状态：v0.5.2 原布局保持 + 黑屏防护（2026-12-02）

| 检查项 | 状态 | 证据与限制 |
|---|---|---|
| PR #1 原始 dashboard 布局 | SOURCE MATCH | `flutter-m3/lib/ui/dashboard.dart` Git blob 与 PR #1 完全相同 |
| 侧栏/窗口控制/设备卡片布局 | SOURCE MATCH | 这些文件未被本修复改动 |
| 原液态玻璃效果和依赖 | RESTORED | `GlassButton` 及 `LiquidGlassWidgets.wrap` 恢复，GPU 兼容风险尚存 |
| 安全 UI 默认关闭截图 | SOURCE VERIFIED | `DisplayController.liveCaptureEnabled=false` |
| 用户手动启停捕获 | SOURCE VERIFIED | Ctrl+Shift+L 热键，不增加 UI 控件 |
| 独立窗口通信超时/帧校验 | SOURCE VERIFIED | 200ms 轮询、3s 超时、12MiB 单帧上限 |
| 延迟释放旧图像 | SOURCE VERIFIED | `addPostFrameCallback`，仍需 GPU 压力测试 |
| 原界面 Widget 断言与热键测试 | CODE ADDED | 保留 GlassButton、Window Caption 回归断言，新增快捷键测试 |
| Windows Flutter analyze/test | NOT RUN | 当前无 Flutter Windows/Dart 工具链 |
| Windows Release 编译 | NOT RUN | 当前无 Windows + MSVC |
| HDMI 实测、长时间黑屏复现 | NOT VERIFIED | 需要用户 Windows 机器验收 |

*SOURCE MATCH* 只证明 GitHub 源码/哈希一致；不表示运行截图、真实 GPU 渲染或长期稳定性已验收。

---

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
