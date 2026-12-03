# QA：SpanPilot v0.7.0 Rust 原生后端（2026-12-03）

| 项目 | 源码状态 | Windows 实际验证 |
|---|---|---|
| 旧 PID 永不自动迁移（含重启、托盘恢复、重建 HWND） | Rust GetProcessTimes 创建时间戳判定；旧 Dart 路由不再用于运行时 | NOT RUN |
| 仅 SpanPilot 启动后创建的新进程移动一次 | Rust `sp_router_poll`，进程时间 + 普通 HWND 资格过滤 + 单次 SetWindowPos | NOT RUN |
| 自身窗口防误迁移 | 当前 PID + 完整 EXE 路径/文件名检查 | NOT RUN |
| Cargo 缺失或 core DLL 缺失不冒充功能成功 | PowerShell Rust 必须编译并打包；Dart 缺 DLL 关闭自动路由 | SOURCE PASS / HOST NOT RUN |
| 鼠标主屏按下后不瞬移系统指针 | Rust titlebar WM_NCHITTEST + SetWindowPos，其他操作本地缓存后回放 | NOT RUN |
| 兼容模式清理及 Esc | Win32 UI/worker 取消路径保留，Rust drag 释放状态 | NOT RUN |
| Windows 原生共享 BGRA 帧 | Rust FileMapping/Mutex，主捕获 isolate 同步发布，子 Flutter engine 直接读取 | SOURCE PASS / HOST NOT RUN |
| 原 BGRA Flutter Engine→Engine 数 MB IPC | 活跃子预览不再通过 MethodChannel 传完整字节数组（失败有慢路径回退） | SOURCE PASS / HOST NOT RUN |
| Rust Windows mapping 测试 | cargo test 包括 create/write/read/close、名字边界、1080p 容量 | TEST ADDED / NOT RUN |
| Rust 旧进程及标题栏测试 | cargo test 包含时间界限、负坐标和窗口边缘保护 | TEST ADDED / NOT RUN |
| Flutter analyze / flutter test / Windows Release | 必须运行 `build-and-run-m3.cmd`；未提供主机回执 | NOT RUN |
| Rust Core Cargo x64 MSVC | std-only 新 crate，构建 required | NOT RUN |
| 原 Rust DXGI DLL / GPU provider | 仍是独立可选 crate；查看 RUST_DXGI_DLL_INCLUDED | NOT RUN |
| GDI 和 Flutter CPU→GPU image decode | 仍可能占 CPU/GPU，不能宣称 60 FPS | NOT OPTIMIZED TO ZERO-COPY |
| 实机 HDMI / MobaXterm / 30分钟长按/新旧窗口 | Windows 主机必须验证 | NOT RUN |
| M3 原 UI | dashboard、主题、卡片、sidebar、chrome 不在本轮改动 | SOURCE COMPARE PENDING |
| 合并 main | draft QA 门禁，不覆盖稳定 main | BLOCKED UNTIL QA |

**运行时诊断：** `%LOCALAPPDATA%\DualScreenStudio\native-router.log`（old_pid_skipped/new_windows_moved/own_windows_recovered）；
`capture-performance.log`（native_shared_frames/sent_fps/capture_avg_ms/ack_blocked）；
`capture-backend.log`（RUST_DXGI/GDI_FALLBACK/GDI_BALANCED）。

**准确边界：** Windows 只有一套系统真实光标。Rust 可以可靠控制普通 HWND 位置和标题栏拖动，却不能无驱动、无注入地制造适用于所有软件的实时第二鼠标。原生 BGRA 映射减轻了 Flutter 多窗口 IPC，但 GPU readback 与 ui.Image 解码仍存在；Windows Flutter ExternalTexture+D3D11 shared GPU surface 是后续真正消除这部分复制的方向。

---

# QA 门槛：v0.6.2 反馈专项修复（2026-12-03）

| 验收项 | 本轮代码 | 是否已在 Windows 实机通过 |
|---|---|---|
| 启动时旧的可见窗口只自动迁移一次 | WindowRouter 每 HWND 第一次只尝试一次 | 未验收 |
| 用户手动把窗口移回主屏时不抢回 | 外部路由命中后立即标记完成 | 未验收 |
| Ctrl+Shift+R 暂停恢复不重新迁移旧窗口 | routeExisting:false 跨 isolate 传递 | 未验收 |
| 新启动真正不同 PID 的应用进入扩展屏 | 新 PID 首次可见窗口继续路由 | 未验收 |
| 默认鼠标在主屏预览里保持可移动 | 默认安全模式不在 PointerDown 传送真实 Windows 光标 | 未验收 |
| 普通点击和拖拽在松开时执行 | 非实时安全回放，Win32 输入后台 isolate | 未验收 |
| 实验性即时 WM_MOUSE 模式 | Ctrl+Shift+M 显式选择；依赖目标窗口支持 | 未验收 |
| 物理光标发生输入错误时仍恢复 | clickOrDrag 使用嵌套 finally | 未验收 |
| 对操作子窗口的 BGRA 生产按消费速率限流 | ChildFrameGate ACK / 2.2 秒异常恢复 | 未验收 |
| 原 M3 主界面布局和 LiquidGlass 外观 | 不修改主页面、主题或收藏卡片 | 哈希待复核 |
| Rust DXGI 是否真实启用 | 保留 RUST_DXGI_DLL_INCLUDED 与 capture-backend.log | 未验收 |
| Flutter analyze/test、Windows x64 Release | Windows 需要执行、不能冒充 PASS | 未验收 |
| 长时 30 分钟 HDMI、MobaXterm、原生鼠标以及 GC/GPU 压力 | 未执行 | 未验收 |

结论：本次是可验证的稳定性候选分支，**不是已经完成实机验收的发行版**。默认安全回放的拖拽目标只有在松键后响应；如果用户要求真正独立的硬件级第二鼠标且所有 Windows 程序实时拖拽，当前零驱动/零注入的架构不能保证。

---

# QA：v0.6.1 鼠标拖动 / 新旧窗口判定 / 截图卡顿（2026-12-02）

| 验收维度 | 状态 | 证据/限制 |
|---|---|---|
| 旧窗口只在启动时处理一次 | SOURCE UPDATED + TEST ADDED | PID + HWND 路由历史在隐藏/恢复期间保留 |
| 托盘旧进程恢复不当作新程序 | SOURCE UPDATED + TEST ADDED | K32EnumProcesses 快照包括初始无可见 HWND 的 PID；进程重建新 HWND 不自动搬迁 |
| 真正新进程进入 HDMI | SOURCE UPDATED + TEST ADDED | 后台 WindowRouter 首次看到新 PID 的可见 HWND 才移向扩展 |
| 物理 Windows 光标不会在虚拟拖拽时跳屏 | SOURCE ADDED / WIN32 NOT TESTED | 默认 WindowFromPoint + ScreenToClient + PostMessageW，避免 SetCursorPos |
| 传统输入兼容模式 | SOURCE UPDATED / NOT TESTED | Ctrl+Shift+M 切换到原 SendInput 模式（会移动共享光标） |
| 普通鼠标按键与滚轮映射 | TEST ADDED / NOT RUN | win32_message_mouse_test.dart 验证 L/R/M 与负坐标 LPARAM |
| 拖动期间丢失 PointerUp 的保护 | SOURCE UPDATED / NOT TESTED | 预览 MouseRegion.onExit、PointerCancel、Esc、关闭、看门狗 |
| 首页 3FPS、独立窗口 GDI10/DXGI 配置 FPS | SOURCE UPDATED / TEST ADDED | CaptureWorker.effectiveCaptureFps；实际值受 ACK 与帧时长影响 |
| 活动操作窗抑制首页重复图像解码 | SOURCE UPDATED / NOT TESTED | screenState 心跳标识、主窗跳过 GPU 解码；关闭后恢复 |
| 性能日志 | SOURCE UPDATED / NOT TESTED | %LOCALAPPDATA%\DualScreenStudio\capture-performance.log 每10秒 sent_fps/capture_avg_ms/ack_blocked |
| Flutter analyze、flutter test | NOT RUN HERE | 需要 Windows Flutter 工具链；请勿将源码检查标为 PASS |
| Rust DXGI 真实构建/实际是否启用 | NOT VERIFIED | 以 build 输出 RUST_DXGI_DLL_INCLUDED 及 capture-backend.log 为准 |
| MobaXterm、新开/旧软件、拖动、30分钟稳定性 | NOT VERIFIED | 需要本机实测、尤其目标软件是否处理虚拟 WM_MOUSE 消息 |
| 原 PR #1 M3 侧栏/卡片/字体/玻璃按钮布局 | PRESERVED | 不修改 dashboard、theme、device card 等原文件 |

**兼容性限制**：Windows 用户态并不能提供两支完全独立的物理鼠标；部分 Raw Input、游戏、提升权限、需真实鼠标焦点/位置的应用会忽略 PostMessage，需切换兼容模式；兼容模式仍有真实光标跳屏和拖拽失焦风险。仅靠 GDI + Flutter 原始 BGRA 画面传输并不保证 60 FPS 或原生桌面延迟。

---

# QA：v0.6.0 三项用户故障修复（2026-12-02）

| 故障/验收项目 | 当前状态 | 证据与未解决边界 |
|---|---|---|
| 控制台启动前已打开的普通程序迁移扩展屏 | SOURCE UPDATED / TEST ADDED | 移除 baseline 排除，后台队列每轮搬迁最多 3 窗口；模拟旧窗口启动迁移和队列排空 |
| 新打开的软件继续自动迁移 | SOURCE UPDATED / TEST ADDED | WindowRouter 仍对新 HWND 路由，避免抢系统菜单、任务栏与自有窗口 |
| 左键真实 DOWN/MOVE/UP | SOURCE UPDATED / TEST ADDED | MonitorSurface、screen_windows、DisplayController、WindowsInputWorker、Win32Api 连通 |
| 松键安全性 | SOURCE UPDATED | PointerCancel、暂停捕获、关闭窗口、Esc、1.6 秒失联 watchdog、8 秒硬超时 |
| 画面 GDI 960×600 模糊问题 | SOURCE UPDATED | GDI 清晰档最多 1600×900，平衡档 1280×720 |
| Rust DXGI GPU 捕获 | SOURCE ADDED / BUILD NOT RUN | Rust windows-capture 2.0.1，D3D11 staging，1920×1080 输出上限，错误自动退回 GDI |
| 清晰档与平衡档切换 | SOURCE UPDATED | Ctrl+Shift+Q，默认高质量，Ctrl+Shift+L/R 保留 |
| Rust 构建打包 | SOURCE UPDATED / NOT EXECUTED | 若 cargo 可用则构建 DLL，输出 RUST_DXGI_DLL_INCLUDED；失败 GDI 回退 |
| 运行时实际后端日志 | SOURCE UPDATED | %LOCALAPPDATA%\DualScreenStudio\capture-backend.log |
| Material 3 原布局 | SOURCE CHECK PENDING | Dashboard、字体主题、侧栏、玻璃按钮与窗口标题栏未在本次改动 |
| Flutter analyze / flutter test | NOT RUN | 当前没有 Flutter SDK，不能把静态检查当通过 |
| cargo build（Windows MSVC） | NOT RUN | 当前没有 Windows Rust/MSVC 工具链 |
| Windows Release 包、双 HDMI/1440p/4K 实机、MobaXterm、长按、30min 流畅度 | NOT VERIFIED | 必须用户 Windows 构建和操作验收 |

**重要限制：** 用户态 Win32 有一个共享的系统指针；本程序虚拟箭头不是第二套原生 HID。若 Flutter 预览因为共享指针跨屏丢失 PointerUp，watchdog/取消保护会尽力释放按键。高质量帧送入 Flutter 仍存在 GPU→CPU staging 和 Dart 解码成本，不能凭源码宣称 60 FPS。

---

# QA：v0.5.4 独立虚拟指针与不卡顿链路（2026-12-02）

| 检查 | 状态 | 具体证据/限制 |
|---|---|---|
| 预览内绘制独立光标 | SOURCE VERIFIED | MonitorSurface 内 MouseRegion + ValueNotifier + RepaintBoundary |
| 不增加新窗口、不改变 M3 控件布局 | SOURCE VERIFIED | 仅在现有扩展屏预览 Stack 中添加 IgnorePointer 画层 |
| 鼠标事件异步执行 | SOURCE VERIFIED | WindowsInputWorker 使用独立 Isolate.spawn，主 Flutter 控制器不再直接执行 SendInput |
| 拖拽路径长度限制和还原光标 | SOURCE VERIFIED | sampleDragPath ≤24，移动延迟 5ms、恢复等待 75ms |
| 静止画面过滤与定期强刷 | SOURCE VERIFIED | FrameChangeFilter 逐屏采样比较，最大静止间隔 500ms |
| 帧过滤测试 | TEST ADDED, NOT RUN | 5 项 Dart 测试 |
| 虚拟指针 Widget 测试 | TEST ADDED, NOT RUN | 2 项 Flutter test Widgets |
| 输入 worker & 拖拽测试 | TEST ADDED, NOT RUN | 4 项 Dart 测试 |
| Windows Flutter analyze / test / Release Build | NOT RUN | 运行环境没有 Flutter SDK / MSVC |
| 实体 HDMI 30 分钟运行、GPU 平滑性与输入 | NOT VERIFIED | 必须在 Windows 双屏主机验收 |
| 原 8 个 PR #1 UI 文件 | PRESERVED EXCEPT 1 | 只改 MonitorSurface 添加虚拟箭头叠层；其他 UI 文件布局未改 |
| 原生第二个独立硬件鼠标光标 | NOT SUPPORTED | Windows 用户态共享同一光标；本版是预览内图形虚拟指针 |

**不要把 SOURCE VERIFIED、TEST ADDED 写成 Windows 功能已验收。** GDI 实时捕获仍限 8 FPS；要获得接近原生 60 FPS 的流畅度需要另行引入可靠的 GPU 采集路径并实测。

---

# QA：v0.5.3 性能隔离修复（2026-12-02）

| 检查 | 状态 | 证据 |
|---|---|---|
| 周期性 Win32 窗口扫描移至 Dart isolate | SOURCE VERIFIED | 新增 `window_routing_service.dart`，控制器只发送显示器快照 |
| Windows 宿主不再直接调用 WindowRouter.scan | SOURCE VERIFIED | DisplayController 不持有 `WindowRouter` 实例 |
| M3 首页缩略图绘制节流（300ms） | SOURCE VERIFIED | 只在缩略图到期时 decode + notifyListeners |
| 控制子窗口仍接收较新的原始帧 | SOURCE VERIFIED | 最新 `_captureFrames` 与缩略图解码分离 |
| DIB 字节零额外堆复制视图 | SOURCE VERIFIED | `capture(copyPixels:false)` + TransferableTypedData 即时复制 |
| 隔离器快照/节流逻辑回归测试 | TEST ADDED, NOT RUN | 新增 6 项测试 |
| PR #1 八个界面文件 | EXACT HASH MATCH | 所有原 UI 文件保持不变 |
| Flutter analyze、flutter test | NOT RUN | 当前运行环境没有 Flutter SDK |
| Windows x64 Release 构建及 HDMI 实机 30 分钟负载 | NOT VERIFIED | 需用户 Windows 构建及真机验证 |
| 原液态玻璃效果的 GPU 卡顿因素 | NOT RULED OUT | 不改外观，仍需分离诊断 |

**结论：静态代码修改已提交；没有证据宣称主机卡顿完全消除。** 8fps GDI 与原生桌面 60Hz 仍存在性能差距。

---

# QA 补充：MobaXterm 自动路由与性能修复（2026-12-02）

| 检查 | 状态 | 说明 |
|---|---|---|
| 既有单实例窗口重新获得焦点时被路由 | TEST ADDED | `test/window_router_test.dart` 新增 MobaXterm 模拟测试 |
| 外部窗口定位异步 | SOURCE VERIFIED | 使用 `SWP_ASYNCWINDOWPOS` 和 `ShowWindowAsync`；移除同步 `ShowWindow` |
| 最多一个外部搬迁/轮、失败三次终止 | SOURCE VERIFIED | 扫描间隔 1200ms；目标位置等待下一轮验证 |
| 自身窗口移动退避 | SOURCE VERIFIED | 避免每次扫描重复恢复最大化 |
| GDI worker 背压 | SOURCE VERIFIED | 发送前检查 awaitingAck，解码/丢帧后显式 ACK |
| Ctrl+Shift+R 紧急暂停窗口路由 | SOURCE VERIFIED | 隐藏快捷键，没有移动/新增 UI 控件 |
| PR #1 八项 UI 文件 | SOURCE MATCH | 未改动布局、玻璃按钮、侧栏与主题 |
| Dart analyze / flutter test / Windows Release | NOT RUN | 需在用户 Windows + Flutter/MSVC 环境运行 |
| MobaXterm 权限、HDMI、卡顿、长时压力 | NOT VERIFIED | 当前无用户设备日志，不得宣称已实测通过 |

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
