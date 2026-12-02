# v0.5.2 — Windows 黑屏安全预览修复（未实机验收）

本分支基于新 UI PR #1 和此前的窗口测试修复。在 Windows 上默认只展示 **Material 3 UI 与真实显示器列表**，不会自动启动实时屏幕截图。确认界面稳定后，点击 **启动实时画面** 才开始捕获；可用 **暂停实时画面** 随时停止。暂时移除了第三方 GPU 玻璃着色器，改为原生 Material 3 按钮；独立窗口已加入帧传输超时、大小校验与安全释放。

Windows PowerShell 5.1 构建：`\\.\\build-and-run-m3.cmd`（运行的是 Flutter M3，不是 Rust 旧版）。

黑屏且无法关闭时，先按 `Ctrl+Alt+Delete` 进入任务管理器，结束 `DualScreenStudio_M3.exe`；或在 PowerShell 执行 `taskkill /F /IM DualScreenStudio_M3.exe`。不需要修改显卡驱动或注册表。

**当前状态**：源代码安全修复，尚未完成 Windows Flutter/MSVC 构建、长时间测试和物理 HDMI 双屏验证；不能保证彻底消除黑屏。

---

> GitHub 源码仓库：Flutter M3 v0.5.1（包含前次 6 项 analyzer hotfix）。

# Dual Screen Studio M3 — Flutter 修复/升级包 v0.5.1

> **请不要运行**旧版 `dist\dual-screen-console-dxgi.exe` 和 `dist\dual-screen-console-gdi.exe` 来判断 Material 3 UI 是否生效。这两个是 Rust v0.2 的 Win32 原生窗口，不能通过重新编译自动变成 Flutter。

## 最省事的用法：直接升级你原来的目录

1. 把本 ZIP **里面的文件**解压到 `C:\Users\Administrator\Downloads\rust-dual-monitor-fixed\`，允许新建 `flutter-m3` 目录。不会覆盖原来的 Rust 文件或 `build-windows.cmd`。
2. 确认已安装 Flutter SDK（命令行执行 `flutter --version` 能显示版本）和 Visual Studio 的 **Desktop development with C++** 工作负载（不是仅装 VS Code）。
3. 打开 Windows PowerShell 5.1，进入原来的 `rust-dual-monitor-fixed` 目录，执行：

   ```powershell
   .\build-and-run-m3.cmd
   ```

**成功后**的新程序位于：

`dist\DualScreenStudio_M3\DualScreenStudio_M3.exe`

Flutter 发行物是**整个目录**：exe、`flutter_windows.dll`、`data` 等必须放在一起。不要只单独复制 EXE。

**原来的两个 Rust 可执行文件不会被删除或覆盖。** 想再次启动 Flutter 新版，执行 `.\run-m3.cmd`（这里是英文反斜杠命令 `run-m3.cmd`）。旧版命令 `.\build-windows.cmd` 仍只会构建旧 Rust 界面。

## 不想修改旧目录？

把 ZIP 解压到一个新目录，直接执行 `build-and-run-m3.cmd`，也能构建独立 Flutter M3 应用。更新包是自包含的 Flutter 源码，不依赖原 Rust DLL/EXE。

## 视觉与功能

- 真正的 Flutter `MaterialApp` / `ThemeData(useMaterial3: true)`，不是用 Rust 绘制一个类似 M3 的皮肤。
- 大圆角预览卡片、Material 3 `ColorScheme`、深浅主题、`NavigationRail`、`SegmentedButton`。
- 所有 15 种标准文字样式均加粗，中文默认尝试 `Microsoft YaHei UI`，标题 800–900，普通文本 700。字体轮廓以本机可用字体为准，未嵌入需要许可的 Google Sans。
- 支持 Windows 枚举显示器（`EnumDisplayMonitors`），GDI 实时捕获与缩略图查看（2–15 FPS）、点击/右键/滚轮/拖拽（松开后回放）、负坐标和不同屏幕尺寸。
- **默认安全 UI 模式（v0.5.2）**：只显示已连接设备，不自动截图；点击“启动实时画面”后才捕获扩展屏，主控制台所在屏幕依然暂停预览以避免套娃。
- 自动刷新显示器列表；捕获缓冲仅在显示器移除/尺寸变化/暂停时重建，减少不必要的闪屏。连续输入操作排队执行，避免鼠标回位相互干扰。
- 未识别到扩展屏时显示连接提示，不会模拟第二台屏幕。请在 Windows 自行按 `Win + P` 选择“扩展”。

## 不动底层

不使用驱动/服务/注入，不修改 Windows 显示器拓扑、注册表、系统设置。利用 Win32 GDI 和 `SendInput` 用户态接口；Flutter Windows runner 的 PerMonitorV2 属性属于**应用自身进程的 DPI 声明**，不是修改操作系统。

## 明确限制

- **本包是源码升级包，不是编译好的 Windows EXE。** 我当前没有 Windows + Flutter + MSVC + HDMI 双屏，不能声称实机编译/功能已经通过；在你的电脑上，`build-and-run-m3.cmd` 会先跑 `flutter analyze`、`flutter test` 和 Release 构建，失败即停止，不发布不完整 EXE。
- Flutter 版当前只实现 GDI 捕获，**未移植**旧 Rust 版的 DXGI 加速模块，最多 15 FPS。此限制只影响预览流畅度，不改变实体屏幕刷新率。
- Windows 共用一个系统鼠标与焦点，无法同时创建两个独立光标；拖拽为回放，不是实时第二鼠标。
- 某些 UAC 安全桌面、独占全屏、DRM 内容及更高完整性进程无法被预览或操作。
- `SetWindowDisplayAffinity` 的行为取决于 Windows/DWM/捕获路径，因此防套娃优先采用暂停所在屏幕，而不是把 API 返回成功当作画面已被排除的证明。

项目结构：`flutter-m3/` 为完整 Flutter 工程；`build-m3.cmd` 负责构建并隔离发布目录；`run-m3.cmd` 只启动 Flutter M3 可执行文件；`build-and-run-m3.cmd` 一键构建并运行。`flutter-m3/scripts/verify_static.py` 是离线静态检查，不能替代 Flutter analyzer。

## v0.5.1 analyzer hotfix

See `HOTFIX_0.5.1.md` for six lint fixes and how to apply this update over the old Windows extraction.
