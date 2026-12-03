# SpanPilot v0.7.0 — Rust 原生路由 + 窗口标题栏拖动 + 共享画面传输

**最新实验性修复（2026-12-03）。此段优先于下方 v0.6.x 的历史策略。**

前版 v0.6.2 仍然在控制台启动时迁移已打开的旧窗口；且 SendInput 跳动真实系统鼠标、WM_MOUSE 伪造消息和 Flutter BGRA 大字节数组跨窗口传输，无法满足用户的实际体验。v0.7 改为：
- **只有 SpanPilot 启动以后才创建的进程**才会自动搬迁到扩展屏。旧软件（含托盘恢复、重建 HWND）、用户手动移回主屏、重启路由都不会再次被抢走。
- 必须存在 `spanpilot_core.dll`，由无额外 crates 的 Rust/MSVC 构建；缺 DLL 则禁用自动迁移，不再调用有误搬历史的 Dart 算法。
- 独立 Rust 在主屏虚拟指针拖动正常 Windows 标题栏时用 `HTCAPTION + SetWindowPos` 实时移动软件窗口，**不搬走真实鼠标**。应用内容交互只能兼容回放或实验 WM_MOUSE 模式，**不承诺无驱动的第二个真实系统光标**。
- 活跃扩展屏预览从 Rust 本地共享 BGRA 映射取帧，跨 Flutter 窗口只传通道名/版本/尺寸，减少大量 MethodChannel 像素复制；仍非 D3D11→Flutter GPU 原生 Texture 零拷贝。
- 构建必须有 `[PASS] SPANPILOT_RUST_ROUTER_SHARED_FRAME_INCLUDED`，而 `RUST_DXGI_DLL_INCLUDED` 是可选的 DXGI 证据。Rust 编译、Flutter 测试与 HDMI 实机验收**尚未通过**，PR 保持 Draft，不进 main。

**完整设计、单条 PowerShell 5.1 构筑及日志解释：** [RUST_NATIVE_ARCHITECTURE_v070.md](flutter-m3/RUST_NATIVE_ARCHITECTURE_v070.md)。

---

# v0.6.2 稳定性候选：窗口一次性迁移、鼠标安全操作、图像 IPC 背压

**目标：修复反馈中的“还是卡、虚拟鼠标坏了、旧软件重新呼出仍被强行搬到扩展屏”。保持 PR #1 的 Material 3 主界面布局、字体、卡片、玻璃收藏按钮和窗口控制位置不变。**

## 修正后的行为边界

- **已有窗口**：仅在 SpanPilot 第一次启动时，对当时已可见的普通软件窗口作**一次**自动迁移尝试。已最小化/托盘中的旧进程不会在之后恢复显示时突然被搬走。
- **新启动的软件**：对首次观察到的新进程的合格窗口尝试迁移一次。窗口移动是异步的，失败不会无限重试，也不会因为用户随后手动拖回主屏被反复抢回。
- **暂停后恢复路由**：主窗口 `Ctrl+Shift+R` 恢复时只监测之后的新进程，**不再次全量迁移当前已有窗口**。
- **鼠标默认“稳定操作”**：在主屏预览中按住并移动时，虚拟箭头和路径只在本窗口渲染；松开后由独立 Win32 输入 isolate 使用系统真实光标快速重放点击/拖拽并尝试恢复原始光标。这样按住期间主屏不会因鼠标被强行传送到 HDMI 而丢失 PointerMove/PointerUp；**目标程序里的拖动不实时跟随，在松开时完成**，依赖权限的程序仍可能无法操作。
- **实验实时消息**：在主控制台 `Ctrl+Shift+M` 切换到 `PostMessageW(WM_MOUSE...)` 实时消息模式；该模式不挪动系统光标，但部分 Qt、Raw Input、提权等程序可能忽略这些消息。不是独立 Windows 系统鼠标。
- **截图背压**：子窗口接收新的 BGRA 帧时再 ACK 上一帧的生产；只有首页时依然按低帧率更新缩略图；如果子窗口断线，2.2 秒超时解除背压，防止画面线程永久停住。
- **鼠标异常退出**：安全重放即使 UP 发送失败也会进入恢复物理光标的 finally；实验模式保留失败后重试状态；Esc/关闭窗口/捕获暂停等取消路径保留。
- **原有快捷键**：`Ctrl+Shift+L` 实时捕获，`Ctrl+Shift+Q` 清晰/平衡画质，`Ctrl+Shift+R` 窗口路由，`Ctrl+Shift+M` 输入模式。
- **用户态兼容性**：仍然不安装驱动、不修改注册表/扩展屏拓扑、不注入其他程序。无法保证对所有游戏/管理员权限软件后台实时输入有效。

## Windows PowerShell 5.1（独立 worktree，避免覆盖已合并的 main）

```powershell
$ErrorActionPreference='Stop'
$repo=Join-Path $env:USERPROFILE 'Downloads\114514-M3-MAIN'
$work=Join-Path $env:USERPROFILE 'Downloads\SpanPilot-v062-QA'
Set-Location $repo
git remote set-url origin https://github.com/Sahanaz1337/SpanPilot.git
git fetch origin fix/v062-stability-input-routing-20261203
if($LASTEXITCODE -ne 0){throw 'FETCH_FAILED'}
if(-not (Test-Path $work)){
  git worktree add --detach $work origin/fix/v062-stability-input-routing-20261203
  if($LASTEXITCODE -ne 0){throw 'WORKTREE_FAILED'}
}
Set-Location $work
.\build-and-run-m3.cmd
if($LASTEXITCODE -ne 0){throw 'BUILD_FAILED'}
```

## 仍需验收（严格阻塞 main 合并）

本分支只完成 GitHub 源码修复与新增回归测试；**尚未**执行 Windows Flutter analyze、Flutter test、Windows Release、Rust DXGI 构建和双屏实机操作验证。单纯的代码/静态结构检查不代表软件已不卡或鼠标可用于所有应用。若运行仍卡，先确认 `%LOCALAPPDATA%\DualScreenStudio\capture-backend.log` 和 `capture-performance.log` 中的后端、有效 FPS、capture_avg_ms 及 ack_blocked。若仍为 GDI 兼容回退，必须优先评估 GPU 捕获/Flutter 纹理级渲染，不能盲目再调高 GDI FPS。

---
# v0.6.1 — 卡顿、虚拟鼠标拖拽及旧程序误迁移修复

## 真实行为

- **窗口迁移只在“进程第一次被观察到”时进行**。启动控制台后，已经打开、并且可见的普通软件可迁移到扩展屏一次；之后真正新启动的软件也迁移一次。同一个旧进程从托盘、任务栏重新呼出，甚至重建一个新 HWND，**不应被误认为重新启动**。用户手动移回主屏后也不反复抢位置。隐藏/最小化的旧进程在控制台启动前也通过 `K32EnumProcesses` 记录身份；未提前显示的旧程序不会在恢复时突然被迁移。无法对具有特殊权限、独占模式、不同 Windows 会话或自行抢回位置的程序保证成功。
- **默认虚拟鼠标消息模式**。主屏的扩展屏操作预览使用 `WindowFromPoint`、`ScreenToClient` 和 `PostMessageW` 将左/右/中键 Down/Move/Up 和滚轮发送到目标程序；拖拽期间不再使用 `SetCursorPos` 将 Windows 唯一的物理光标跳到 HDMI，因而 Flutter 预览仍有机会持续收到 PointerMove 和 PointerUp。离开预览、关闭窗口、Esc、失联等情况会释放状态。
- **兼容模式切换（不加按钮、不改 M3 布局）**：在主控制台按 `Ctrl+Shift+M` 可在两种模式间切换。默认虚拟消息模式更稳定，但某些游戏、Raw Input、管理员权限程序、需要真实前台鼠标位置的程序可能不响应 `PostMessageW`；这时可切到原来的共享物理指针 `SendInput` 兼容模式，后者仍可能让主屏拖拽中断。这并不是第二个 Windows HID 或硬件指针。
- **减少冗余画面捕获与解码**：仅使用首页卡片时截图线程约 3 FPS；打开独立操作预览后，GDI 最多 10 FPS、可用的 Rust DXGI 使用配置的 FPS。主界面暂停该屏幕重复缩略图 GPU 解码，关闭独立窗口后恢复。保留原有 GDI/可选 Rust DXGI 质量档、ACK 背压及异常回退逻辑。
- **新增实测性能日志**：`%LOCALAPPDATA%\DualScreenStudio\capture-performance.log` 每约 10 秒记录后台有效帧率（sent_fps）、平均截图耗时（capture_avg_ms）、阻塞次数（ack_blocked）、使用 DXGI 或 GDI。原有 `capture-backend.log` 记录每个屏幕启用的后端及分辨率。日志不会包含实际屏幕图像。
- **原 UI 保留**：原 PR #1 的首页侧栏、玻璃卡片、主题、字体、窗口控制按钮源码不变；只修改内部服务和已经存在的 MonitorSurface 输入行为。

## 更新与验证（Windows PowerShell 5.1）

```powershell
$ErrorActionPreference='Stop'
Get-Process DualScreenStudio_M3 -ErrorAction SilentlyContinue | Stop-Process -Force
cd "$env:USERPROFILE\Downloads\114514-M3-SAFE"
git pull --ff-only origin fix/m3-blackscreen-safe-ui-20261202
if($LASTEXITCODE -ne 0){throw 'UPDATE_FAILED'}
.\build-and-run-m3.cmd
if($LASTEXITCODE -ne 0){throw 'BUILD_FAILED'}
```

默认虚拟输入和背景解码优化应在重构后生效；打开扩展屏操作窗口后试一试 **按住鼠标左键、在同一个主屏预览内拖动并松开**。针对不同软件的虚拟消息兼容性需实机验证。

**状态：** 源码和测试用例已写入；没有 Windows Flutter/MSVC、Rust cargo GPU 后端编译、真实双屏和 MobaXterm 长时间稳定测试回执。不得宣称已经完全不卡或可运行 60 FPS。M3 主页面的 shader GPU 卡顿风险仍可能存在。

---

# Dual Screen Studio M3 v0.6.0 — 三项用户问题修复（2026-12-02）

**不修改原 PR #1 的 M3 主页面布局、字体、侧栏、玻璃按钮或窗口按钮位置。** 所有改动集中于用户态窗口路由、扩展屏预览鼠标事件、画面捕获及其原有预览组件。

## 1. 控制台启动后，已打开及新打开的软件都迁移到扩展屏
- 不再对控制台启动前存在的普通顶层程序窗口永久豁免；后台路由在启动时每轮最多搬迁 3 个合格窗口，此后新窗口继续自动路由。
- 普通应用（包括已打开的 MobaXterm）会尝试进入第一个非主显示器；控制台及其预览子窗口留在主屏。桌面、任务栏、工具弹窗、最小化窗口等不会被强制移动；最小化程序恢复为普通可见窗口后才会处理。
- 使用 `EnumWindows`、`SetWindowPos` 等官方用户态接口，不改注册表/驱动/屏幕模式。跨进程移动是 best-effort，**不能保证绝对零帧出现在错误屏幕**，权限更高的软件或独占全屏应用也可能拒绝。

## 2. 左键长按不再等松开后才发送
- 原逻辑只在 `PointerUp` 时重放全部移动路径，因此目标应用在整个长按期间没有收到实际 `mouse-down`。
- 现在扩展屏预览使用连续 `screenPress`（立刻按下）、`screenDrag`（限频移动）、`screenRelease`（松开）以及 `screenCancel`（取消）；由独立 Dart input isolate 通过 `SendInput` 执行。
- 增加 250ms 保活与 1.6 秒失联 watchdog；即便保活存在，连续按住超过 8 秒也会强制释放，避免系统左键残留。
- 关闭子窗口、暂停屏幕捕获、鼠标取消事件也会发送 release/cancel；在子窗口按 `Esc` 可紧急松键。
- **仍然不是独立的第二个 Windows 原生光标。** 物理系统指针是共享的，输入时可能临时跳转至 HDMI 目标位置。完全分离的两个真实系统指针无法靠此无驱动用户态方案保证。

## 3. 连接后预览很糊、很卡
- 老版 GDI 默认最多 **960×600 / 8 FPS**。现在高质量模式优先使用新加的 **Rust + DXGI Desktop Duplication** DLL，读取 GPU 桌面帧，在跨入 Dart 前限制为不超过 **1920×1080 BGRA**，上限 16 FPS；独立窗口最多约 12.5Hz 更新，不无限排队。
- Windows 构建脚本在检测到 Cargo/MSVC 时尝试编译并打包 `dual_screen_dxgi.dll`。构建成功显示 **`[PASS] RUST_DXGI_DLL_INCLUDED`**；找不到 Rust 或 GPU 初始化失败，则自动退回兼容 GDI（高质量最多 1600×900、平衡模式最多 1280×720）。
- 主窗口 `Ctrl+Shift+Q` 切换高质量和 GDI 平衡模式，不增加界面控件；`Ctrl+Shift+L` 开关实时捕获；`Ctrl+Shift+R` 开关新旧程序自动路由。
- GDI 仍由 CPU 读取及缩放，不可能保证达到原生 60Hz 桌面手感。Rust DXGI 的 D3D11 CPU staging/readback 也仍有成本，本版并非零拷贝 Flutter GPU texture。画面受 DRM、UAC、安全桌面及应用权限限制。

## 构建与运行（已克隆的 Windows PowerShell 5.1）

```powershell
$ErrorActionPreference='Stop'
Get-Process DualScreenStudio_M3 -ErrorAction SilentlyContinue | Stop-Process -Force
cd "$env:USERPROFILE\Downloads\114514-M3-SAFE"
git pull --ff-only origin fix/m3-blackscreen-safe-ui-20261202
if($LASTEXITCODE -ne 0){throw 'GIT_PULL_FAILED'}
.\build-and-run-m3.cmd
if($LASTEXITCODE -ne 0){throw 'BUILD_FAILED'}
```

如果输出 `[PASS] RUST_DXGI_DLL_INCLUDED`，请复制**整个** `dist\DualScreenStudio_M3\` 目录，包含 `dual_screen_dxgi.dll`，才能在别的 Windows 电脑上使用 GPU 捕获；否则当前将使用 GDI 兼容模式。

## 验证状态
- 已提交代码与回归测试，包含启动迁移既有窗口、左键按下/移动/松开/取消、超时安全策略、质量档位和负坐标验证。
- **本环境没有 Windows + Flutter + MSVC + Rust 编译链及真实 HDMI 双屏，因此尚未通过 Flutter analyze、flutter test、Rust cargo build、Windows Release、MobaXterm 和长时间输入/帧率实测。** Rust GPU 模块为**可选实验性后端**，失败必须回退 GDI；不能在取得主机日志前宣称高清和卡顿已彻底解决。
- 原 M3 界面的核心页面、主题和卡片布局保持不动；在 MonitorSurface 增加的实时输入回调不改变布局几何。

---

# v0.5.4 — 虚拟鼠标与卡顿优化（2026-12-02）

**保持原 PR #1 的 M3 界面几何布局**：侧栏、导航、玻璃收藏按钮、卡片大小/圆角、字体和标题栏位置均未调整。本次只在原 `MonitorSurface` 内叠加一个不会拦截点击的指针画层。

## 虚拟鼠标（无驱动）
- 在主屏幕的**扩展屏操作预览窗口**里移动鼠标，即可显示独立的白色箭头指针；鼠标离开预览后，箭头仍停在最后位置。
- 绘制使用 `ValueNotifier`、`ValueListenableBuilder` 与 `RepaintBoundary`，鼠标每次移动只重绘指针层，不触发整个 Material 3 主页面重建。
- 点击、右键、滚轮和拖拽仍通过 Windows 官方 `SendInput` / `SetCursorPos` 控制真实扩展屏。**Windows 仍只有一个物理系统光标**：输入时它会被短暂移动到目标屏幕然后恢复；本功能不提供独立硬件鼠标，不能保证实体 HDMI 屏幕上同时出现两个原生指针。
- 虚拟箭头只绘制在主屏的预览内，不会另开窗口到扩展屏，符合控制台不进入扩展屏的要求。

## 性能改动
- 在用户态 **独立 Dart isolate** 处理 Win32 鼠标输入，不让跨进程窗口检查及拖拽回放阻塞 Flutter UI。
- 拖拽路径最多重放 24 个采样点（以前最多 65 个），每步约 5ms；鼠标恢复等待从 145ms 缩短为 75ms。仍保留窗口保护和真实鼠标移动检测。
- GDI 捕获线程新增 **重复帧检测**，静止画面减少整帧传输/Flutter 解码；500ms 会强制更新一次，避免小范围变化被永久忽略。
- 保留 v0.5.3 的后台窗口扫描 isolate、GDI ACK 背压、首页 300ms 缩略图节流和 8 FPS 上限。此优化旨在降低 CPU、Dart GC、GPU 解码和 UI 卡顿，不会凭空把 8 FPS 变成 60 FPS。
- 不安装驱动、不注入任何进程、不改注册表或 HDMI 拓扑。

## 使用
1. PowerShell 5.1 在仓库根目录更新并运行 `.\build-and-run-m3.cmd`。
2. 聚焦主控制台，按 `Ctrl+Shift+L` 启用实时捕获；按原有卡片打开扩展屏预览窗口，移动鼠标即可看到虚拟指针。
3. `Ctrl+Shift+R` 暂停/恢复新程序自动进入扩展屏的窗口路由功能。

## 验收说明
已提交重复帧、坐标、拖拽、虚拟指针和输入 worker 的回归测试源码，GitHub 代码检查待执行。**当前没有 Windows Flutter/MSVC + 双 HDMI 实机测试环境**，不能承诺 v0.5.4 Windows Release 已通过或已彻底消除卡顿；必须以 `flutter analyze`、`flutter test`、Windows 编译及实机结果为准。

---

# v0.5.3 — 卡顿修复（原 PR #1 Material 3 布局完全保留）

这次不再单纯增加 FPS。主要瓶颈是 Flutter 主 isolate 中的同步 Win32 窗口扫描，以及每次 GDI 抓帧引起整页 M3/玻璃卡片重建。本修复保留原 8 个 UI 文件、玻璃按钮、字体、间距和窗口控件的 Git 字节内容。

- **窗口路由放到独立 Dart isolate**：`window_routing_service.dart` 封装所有周期性 `EnumWindows`、`GetWindowTextLengthW` 等跨进程调用。MobaXterm 无响应时不再在 Flutter 主线程执行该扫描；主屏约束和新窗口进入 HDMI 的原规则保留。
- **独立控制窗口与首页缩略图分开更新**：原始像素帧继续供独立窗口按最多 8fps 获取；首页卡片只在约 300ms 间隔时解码与通知页面，减少整页 Material 3 布局和玻璃重绘。
- **减少 GDI 内存拷贝**：从 DIB 视图直接生成 `TransferableTypedData`，避免同一 BGRA 画面先复制到 Dart 堆一次，随后又复制到跨 isolate 缓冲区。原 `capture()` API 默认仍会复制，以维持现有调用者兼容。
- **原有保护不变**：默认安全模式不开启实时画面；Ctrl+Shift+L 启停实时捕获，Ctrl+Shift+R 启停窗口路由；仍不安装驱动、修改显示设置或注入其他进程。
- **新增纯逻辑测试**：isolate 显示器消息（含负坐标）、安全关闭和缩略图节流。没有跨线程操作 Flutter widgets。

**需要明确：** 这是针对代码热点的修复，不等于已经实测修好。GDI 8fps 的实时扩展屏预览依旧不可能拥有原生 60Hz 桌面的流畅度；如果主界面无捕获时仍持续卡顿，原液态玻璃 GPU 着色器/驱动也是潜在原因，未擅自改掉效果。Windows Flutter analyze/test、Windows Release 和双屏长期测试仍待实机验收。

从已克隆仓库构建（PowerShell 5.1）：

```powershell
cd "$env:USERPROFILE\Downloads\114514-M3-SAFE"
git pull --ff-only origin fix/m3-blackscreen-safe-ui-20261202
.\build-and-run-m3.cmd
```

---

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

# 2026-12-02：新软件自动进扩展屏，控制台始终守在主屏

不改 PR #1 的 Material 3 UI 布局。控制台启动后会记录已打开的普通程序窗口（不擅自移动旧窗口）；随后新打开的常规 Windows 程序窗口会被自动搬到检测到的第一块 HDMI 扩展屏。双屏控制台与其独立预览窗口只允许停留在 Windows 主屏，越界后由用户态窗口管理器移回主屏。若只有一台逻辑显示器，不会伪造扩展屏，也不会自动搬迁其他程序。

- **没有驱动、DLL 注入、全局钩子、注册表或 Windows 显示配置修改**。依靠 Windows 用户态窗口枚举和 `SetWindowPos`，仅在控制台运行期间起作用。
- **兼容性边界**：这是约 650ms 的*尽力而为*约束，无法保证窗口绝不会瞬间出现在扩展屏；独占全屏、提权窗口、系统窗口及拒绝定位的程序可能不能自动路由。最大化窗口尽量保留最大化状态。
- **鼠标**：Windows 的实际系统指针仍只有一个。若要求扩展屏有完全独立的第二原生鼠标，与“不安装驱动且控制台绝不能有窗口进入扩展屏”不能同时保证。
- **卡顿**：原默认 4 FPS 改为 8 FPS、独立预览窗口轮询间隔 125ms；仍为兼容 GDI 方案，非 60 FPS。仍默认暂停实时捕获，主窗口聚焦时按 **Ctrl+Shift+L** 切换捕获。
- **M3 布局**：sidebar、dashboard、device cards、theme、window chrome、glass widgets 的原文件均不改变。

在你已克隆的 PowerShell 5.1 工程目录：
```powershell
git pull --ff-only origin fix/m3-blackscreen-safe-ui-20261202
.\build-and-run-m3.cmd
```

**未完成实机验收**：Window routing 单元测试已提交但未在 Windows Flutter 上执行；跨进程定位、HDMI 热插拔和流畅度需在真实 Windows 电脑验证。

---

# v0.5.2 — 保留 PR #1 原始 M3 布局的黑屏防护版

**布局未改：** UI 主界面完全恢复 PR #1 的 `dashboard.dart`，包括可折叠侧栏、设备/收藏导航、搜索、网格卡片、玻璃收藏按钮和窗口最小化/最大化/关闭控件。Material 3 配色、排版与卡片位置均保留，玻璃效果依赖也已恢复。

为了在不增加任何工具栏按钮的情况下排查长时间运行黑屏，Windows 默认关闭实时捕获（仅显示真实设备与原来的 UI）。**聚焦主窗口后按 Ctrl + Shift + L 启动或暂停实时画面**。切换状态时会短暂显示提示条。独立窗口仍保留 200ms 有界轮询、3 秒超时、异常帧检查及图像安全释放。

```powershell
.\build-and-run-m3.cmd
```

程序退出或系统无法切换窗口时，先按 Ctrl+Alt+Delete 打开任务管理器并结束 `DualScreenStudio_M3.exe`；可用 PowerShell 时，也可执行 `taskkill /F /IM DualScreenStudio_M3.exe`。

**兼容性说明：** 保留原玻璃着色器意味着其与特定 GPU 驱动的兼容性仍需 Windows 实机验证；本分支是黑屏防护和故障隔离方案，不保证已经消除所有 GPU 黑屏。Windows Flutter analyze/test、Release 构建和 HDMI 压力测试尚未在当前环境执行。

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
- **默认安全 UI 模式（v0.5.2）**：只显示已连接设备，不自动截图；按 Ctrl+Shift+L 后才捕获扩展屏，主控制台所在屏幕依然暂停预览以避免套娃。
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
