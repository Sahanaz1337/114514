# Dual Screen Studio — Flutter M3 v0.5.2 (原布局保留版)

## 黑屏防护不改变 PR #1 UI

本分支完整恢复了 PR #1 的主界面布局、玻璃收藏按钮、顶部搜索工具栏、侧栏动画、字体和圆角。对于黑屏风险，仅在 Windows 的捕获与多窗口代码中增加安全防护：默认不进行高频屏幕截图；有界轮询、3 秒超时、像素帧有效性检查，以及在 Flutter 绘制结束后释放旧 `ui.Image`。

**操作方式：** 启动后仍显示原有 M3 页面与设备卡片。默认是安全预览（不显示实时截图）。聚焦主窗口，按 **Ctrl + Shift + L** 开始实时捕获；再按一次暂停并清空帧缓冲。使用快捷键时会出现短暂提示，不会新增、删除或移动任何原有按钮。

Windows PowerShell 5.1 从仓库根目录运行：

```powershell
.\build-and-run-m3.cmd
```

**注意：** 因保留原玻璃控件，GPU 着色器相关风险尚未排除。任何“黑屏已经彻底修复”的表述都要以用户 Windows 电脑实机压力测试为准；当前没有 Flutter Windows/MSVC 实测回执。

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
