# Windows 排查指南

### 构建提示：`flutter` 未找到
安装 Flutter stable Windows SDK，把 `flutter\bin` 加入 PATH，打开新的 PowerShell，运行 `flutter doctor -v`。Windows 编译还需 Visual Studio 2022 C++ 桌面开发工作负载。

### 只检测到 1 台显示器
检查 HDMI/DP 是否实际连接第二台显示器，并由用户手动按 `Win + P` 选择 **扩展**。程序不会主动更改 Windows 显示拓扑。可运行 `scripts\read-only-displays.ps1` 输出硬件只读诊断，注意 WMI 列表与活动桌面数量不总一致。

### 预览显示“安全暂停”
这不是黑屏故障。默认模式下捕获排除不可用，或开启了“录屏兼容”时，控制台所在屏幕暂停采集，防止自己的窗口无限嵌套。移动控制台至主屏，重点预览扩展屏。

### 有画面但鼠标点击没有反应
Windows 有 UIPI 权限边界。管理员窗口、UAC 安全桌面或部分游戏不能由普通应用控制。试普通记事本窗口、确认两个屏幕确实是“扩展”而不是“复制”。

### 软件中的预览画面闪烁
先在设置中把预览速度调到 5–10 FPS。区分 Flutter 控制台的预览闪烁和物理显示器信号闪烁。若物理 HDMI 显示器在关闭本程序时也闪，需检查 HDMI 线、显示器刷新率和驱动，不能靠预览应用修复。

### 硬件上的 60/120/144Hz 显示器为什么只有 10 FPS？
这是 Flutter v0.4 软件的 GDI 采样速率，**不会改变物理显示器帧率**。当前主要目标为安全和兼容；高性能 GPU 捕获属于后续独立验收路径。

### EXE 单独复制后打不开
Flutter Windows Release 需要 `flutter_windows.dll` 及 data 目录。复制 `dist\m3-dual-screen-windows-x64` **整个目录**。
