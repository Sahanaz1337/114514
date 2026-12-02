# 2026-12-02：MobaXterm 自动路由与严重卡顿修复（原 M3 布局不变）

当前版本已针对 **MobaXterm 打开后没有进入扩展屏** 和 Flutter 控制台卡顿做源代码修复：

- **已存在的应用重新激活**：旧版把控制台启动前的所有窗口列为永久排除。现在在用户重新激活 MobaXterm 等单实例窗口时，也会尝试将其送到第一个 Windows 扩展显示器；不主动移动从未重新激活的旧窗口。
- **异步移动**：旧版对最大化的外部程序使用同步 `ShowWindow` / `SetWindowPos`，若目标软件无响应，可能拖住 Flutter UI。现在使用 `ShowWindowAsync` 与 `SWP_ASYNCWINDOWPOS`，并延迟恢复最大化状态；该过程仍可能被目标软件拒绝。
- **减少窗口扫描**：1200ms/轮（此前 650ms），每轮最多移动一个新的外部窗口；失败最多尝试三次。对自身窗口位置纠正加了退避，避免最大化窗口被不停恢复/重放。
- **截图背压**：GDI worker 每个显示器最多保留一张待解码帧，Flutter 完成解码/丢帧后才 ACK 下一帧，防止排队堆积大量 BGRA 像素。
- **快捷键安全停止（不加可见按钮）**：主窗口获焦后 `Ctrl+Shift+R` 暂停/重新开启自动窗口路由，`Ctrl+Shift+L` 暂停/开启实时捕获。卡死无法切换时，请先任务管理器结束 `DualScreenStudio_M3.exe`。
- **手动诊断**：关闭控制台后，选中 MobaXterm，按 `Win+Shift+←` 或 `Win+Shift+→` 可使用 Windows 原生功能移动活动窗口。若原生操作失败，也应检查 MobaXterm 的窗口权限、最大化状态或 HDMI 扩展设置。

**交付边界**：继续保持 PR #1 的 M3 界面文件原样（8 个 Git blob 一致），不安装驱动、不修改 Windows 显示配置；源码已提交，但 Windows Flutter `analyze/test`、Release 构建、MobaXterm 实机和长时间压力测试均未完成，不能承诺已经彻底解决卡顿。

在已有克隆中使用 Windows PowerShell 5.1：
```powershell
taskkill /F /IM DualScreenStudio_M3.exe
cd "$env:USERPROFILE\Downloads\114514-M3-SAFE"
git pull --ff-only origin fix/m3-blackscreen-safe-ui-20261202
.\build-and-run-m3.cmd
```

---

# 2026-12-02 兼容窗口路由（保持原 M3 布局）

当软件运行时，新打开的普通应用会自动移动到第一个扩展屏（如果存在）。控制台的主窗口及独立预览窗都固定在主屏。原来的 M3 侧栏、收藏、卡片、搜索和玻璃效果不动。

实现只用用户态 Win32 的 `EnumWindows`、`GetWindowThreadProcessId`、`GetWindowRect`、`GetWindowLongPtrW`、`SetWindowPos`，不会安装驱动、注入进程或改变 Windows 显示模式。过滤任务栏、桌面、菜单、已有窗口和工具/弹窗，不持续抢夺其他应用位置。主屏约束约 650ms 执行一次，因此不是强隔离，敏感画面并不能保证零帧泄漏。由于不同权限与独占全屏，不能保证所有程序都能移动。

现在默认预览 8 FPS（此前 4 FPS）、独立操作窗口以 125ms 周期检查更新。Ctrl+Shift+L 仍为隐形的实时画面开关；真实系统指针仍是一个，独立硬件级双指针无法在零驱动前提下实现。

**测试**：加入 `test/window_router_test.dart`（6 项纯逻辑测试）；尚未运行 Windows Flutter analyze/test、Release 构建或 HDMI 物理双屏验收。

---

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
