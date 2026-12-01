# 修复报告 — v0.5 (2026-12-01)

## 版本错误来源

用户执行 `rust-dual-monitor-fixed\build-windows.cmd` 得到 `dist\dual-screen-console-dxgi.exe` / `dist\dual-screen-console-gdi.exe`，这两个是 v0.2 Rust Win32 项目。它们不会自动出现 Flutter Material 3 界面。新增独立 `build-m3.cmd`、`run-m3.cmd` 和 `build-and-run-m3.cmd`，产出明确命名的 `DualScreenStudio_M3.exe`，并在日志中提示旧 EXE 的身份。

## 代码变化

1. **M3 真正入口**：从 Flutter SDK 生成 Windows runner，使用 `windows/CMakeLists.txt` 的 `BINARY_NAME` 生成独立 M3 EXE，不覆盖 Rust 产物。
2. **UI**：保留 Flutter Material 3 圆角、深浅主题与统一粗体，将界面版本标识改为 v0.5。
3. **防递归**：`_forceSafePreview` 默认 `true`。即使 Windows 接受 `SetWindowDisplayAffinity`，仍暂停控制台自身所在显示器，避免你截图中的无限镜像。
4. **捕获重建**：在 isolate 上对新旧显示器几何和暂停状态做差异比较，不因频繁配置而删除全部 DIB session；刷新率不变时不重建定时器。
5. **输入串行化**：加入输入 Future 队列，连续点击、滚轮、延迟光标恢复按顺序执行。
6. **设备变更**：显示器尺寸/位置改变时清除旧帧并重新捕获，保留原有坐标校正和离线数学测试。
7. **发布检查**：必须依次通过 Flutter analyzer、测试、Windows Release 构建，且输出目录含 `DualScreenStudio_M3.exe`、`flutter_windows.dll` 与 `data/`，才发布完整目录。

## 未解决或未声明成功的部分

没有 Windows 实机编译；DXGI 后端尚未移植到 Flutter；无法保证 UAC、安全桌面、DRM、独占全屏，无法保证独立双系统鼠标；真实双屏的拖拽和高 DPI 仍需要验证。静态检查不是运行时证明。
