# Dual Screen Studio — Flutter Material 3 v0.5.2 (safe UI)

## Windows 黑屏防护说明 (2026-12-02)

此分支针对 PR #1 运行一段时间后出现黑色界面或无法切换窗口的报告进行**保守性修复**。当前无法在发生故障的 Windows 电脑上复现，不能声称已找到唯一根因。

- **默认启动为安全 UI 模式**：仍然检测真实显示器，但不会捕获画面、发出鼠标输入，也不会初始化第三方 GPU 液态玻璃着色器。
- 先查看新的 Material 3 界面是否稳定；需要操作扩展屏时，再点击右上方 **“启动实时画面”**。可以随时点击 **“暂停实时画面”**，停止截图流并丢弃缓冲帧。
- 屏幕窗口每 200ms 进行一次受控请求，3 秒超时，拒绝无效/过大的像素帧；替换图像时等待 Flutter 完成当前绘制后才释放旧图像。
- 默认捕获速率 4 FPS，仅影响预览，**不更改 HDMI 显示器刷新率**；系统、显卡驱动和注册表均保持原样。
- 出现软件无法退出时，按 `Ctrl + Alt + Delete` 打开任务管理器，结束 `DualScreenStudio_M3.exe`；或在可用的 PowerShell 中执行 `taskkill /F /IM DualScreenStudio_M3.exe`。

在 Windows PowerShell 5.1 从仓库根目录执行 `.\\build-and-run-m3.cmd`。请先测试安全 UI 5–10 分钟，再单独验证实时画面及独立窗口。构建仍保留 `flutter analyze` 和 `flutter test`，不会跳过失败的 QA。

**验证状态**：源代码提交完成；由于当前无 Windows/Flutter/MSVC 环境，本次补丁尚未通过 Windows 编译、长期压力运行或 HDMI 实机测试。

---

# 原始 v0.5 说明（历史参考）

这是 Windows 10/11 x64 Flutter Material 3 完整源码工程（`pubspec.yaml`、`lib/`、`test/`、`scripts/`）。如果它位于升级包 `flutter-m3/` 目录中，请使用上一级的 **`build-and-run-m3.cmd`**，确保新 exe 被输出到旧工程旁的 `dist\DualScreenStudio_M3\`，而不是误启动 Rust Win32 的 `dual-screen-console-*.exe`。

## M3 UI

- `ThemeData(useMaterial3: true)`，深浅色 `ColorScheme`、圆角卡片、导航栏、分段按钮。
- 15 项 TextTheme 字重至少 w700，中文 `Microsoft YaHei UI`；标题 w800/w900。
- 首页显示扩展屏和收藏。单击扩展屏打开独立窗口，可以在窗口内点击、滚动和拖拽 Windows 扩展桌面。
- Windows 的窗口按钮位于右上角。拖动顶部空白区可移动窗口，双击可最大化或还原。侧栏底部可以收起导航。
- 安全优先：v0.5.2 默认暂停所有实时捕获，明确开启后仍避免捕获控制窗口所在屏幕。

## macOS UI 预览

使用 Flutter 3.41 或更新版本，在 `flutter-m3/` 中运行 `flutter run -d macos`。首页工具栏的预览场景菜单可切换连接状态。单击扩展屏可打开原生窗口，画面与操作由模拟数据提供。编辑 `lib/ui/` 或 `lib/theme/` 后，在运行终端按 `r` 热重载。

## 直接在 Flutter 工程构建

```powershell
.\build-windows.cmd
```

仅源码验证（不能代替 Windows 实测）：

```powershell
flutter create --platforms=windows --project-name=m3_dual_screen .
flutter pub get
flutter analyze
flutter test
```

Windows Release 输出：`dist\DualScreenStudio_M3\DualScreenStudio_M3.exe`（含完整 Flutter dll/data 目录）。请遵守 Windows 权限和受保护画面的限制。

## 实现细节

- Flutter UI 与用户态 Win32 调用由 Dart FFI 连接，不安装驱动/服务，不修改 Windows 显示设置。
- 捕获在独立 isolate 使用 `EnumDisplayMonitors` / `CreateDIBSection` / `StretchBlt`；操作由 `SetCursorPos` 与 `SendInput` 完成。
- 连续输入被序列化；监视器或预览暂停改变时只重建受影响的 GDI 捕获 session。
- `SetWindowDisplayAffinity` 用于尝试排除控制窗口，但 GDI/录屏软件不保证全部遵守，默认额外暂停窗口所在屏幕。
- 当 Windows 只枚举到一块屏幕时，不虚构扩展屏。先 `Win + P → 扩展`。

**验证**：静态结构和坐标参考测试通过；本环境无法运行 Windows Flutter/MSVC/HDMI，不能保证 Windows Release 已通过。详见 `QA_STATUS.md`。
