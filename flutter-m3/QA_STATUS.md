# QA 状态：v0.5.2 Windows 黑屏防护（2026-12-02）

| 检查项 | 状态 | 证据与限制 |
|---|---|---|
| 用户反馈：PR #1 使用一段时间后黑屏/无法切换 | REPORTED | 用户 Windows 机器运行现象，尚无崩溃日志 |
| 安全 UI 模式默认关闭截图 | SOURCE VERIFIED | `DisplayController` 初始 `liveCaptureEnabled=false`，仅显示真实显示器 |
| 用户手动开启和暂停捕获 | SOURCE VERIFIED | 新增 M3 开关；禁用后暂停 worker、清空帧缓冲 |
| 移除第三方 GPU 着色器 | SOURCE VERIFIED | 移除 `liquid_glass_widgets`，原生 Material 3 收藏按钮 |
| 独立窗口通道超时和帧大小保护 | SOURCE VERIFIED | 200ms 轮询；3s 超时；12MiB 单帧上限 |
| 旧图像在绘制完成后释放 | SOURCE VERIFIED | `WidgetsBinding.addPostFrameCallback` |
| Windows Flutter analyze | NOT RUN | 当前环境无 Flutter SDK |
| Windows Flutter test | NOT RUN | 新增安全模式回归测试，仍需 Windows/Dart 运行 |
| Windows Release 构建 | NOT RUN | 无 Windows + MSVC |
| HDMI 双屏、GPU 驱动兼容、长时间无黑屏 | NOT VERIFIED | 必须在用户 Windows 主机复测 |

**注意：** SOURCE VERIFIED 仅指已读取并核对修改过的 GitHub 源码，不代表功能测试通过。不要把测试未执行写成 PASS。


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
