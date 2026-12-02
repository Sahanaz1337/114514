# QA 补充：窗口自动路由 + 主屏约束（2026-12-02）

| 项目 | 状态 | 说明 |
|---|---|---|
| 新出现的普通应用窗口 → 第一块扩展屏 | CODE ADDED | 不重排启动前已经存在的窗口，排除工具窗、菜单与任务栏 |
| 控制台及插件创建的窗口 → 主屏 | CODE ADDED | 启动前一轮检查 + 每 650ms 尽力重定位，非零帧强隔离 |
| 最大化目标窗口 | CODE ADDED | 移动时恢复再最大化；仍需 Windows DPI/应用实测 |
| 只有一块屏幕 | CODE TEST ADDED | 不移动其他程序，保留主屏约束 |
| 用户态 Win32 调用范围 | SOURCE VERIFIED | EnumWindows / SetWindowPos 等，不注入、不修改显示拓扑 |
| 窗口路由回归 | TEST ADDED, NOT EXECUTED | 6 项 FakeWindowBackend Dart 测试待 Flutter 运行 |
| 8 FPS + 125ms 独立窗口刷新 | SOURCE VERIFIED | 相比原 4FPS 加快；安全模式仍默认暂停 |
| Dart analyze + test + Windows Release | NOT RUN | 当前环境没有 Flutter Windows SDK/编译工具 |
| 双屏 HDMI 自动路由 + 真实鼠标 + 长时运行 | NOT VERIFIED | 需用户 Windows 实机验收 |
| PR #1 界面布局 | SOURCE MATCH | dashboard、windows_chrome、device_card_grid、app_theme 未改变 |

注意：Windows 仅有一个原生系统鼠标光标。任何“独立第二个真实鼠标”和“绝对阻止控制窗口瞬时出现在扩展屏”的保证，都不能从这些标准用户态 API 得出。

---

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
