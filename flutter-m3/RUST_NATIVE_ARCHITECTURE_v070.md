# SpanPilot v0.7.0 — Rust 原生核心 / Windows 实机验收门禁

这份文档描述 **Draft 架构候选**，并不表示已经在用户机器上跑通。
只需要原有的两个屏幕和一个构建主机；不安装驱动、不注入其他软件、不更改 Windows 扩展显示拓扑。

## 一、源码核查得到的根因

1. **旧软件误迁移**：Dart `WindowRouter.start()` 在每次控制台启动时，把当时所有可见普通窗口放进自动迁移队列。即使路由只尝试一次，**下一次启动**还是会强制迁移旧应用。新方案不再以 HWND 的出现作为新程序证据。
2. **“第二鼠标”不工作**：旧 `SendInput/SetCursorPos` 在主屏预览里按下就抢走 Windows 唯一真实光标，导致 Flutter 丢失后续 PointerMove/PointerUp。简单往别的 HWND `PostMessageW` 也无法改变真实鼠标状态，Qt/Raw Input/提权程序等可能不响应。
3. **截图卡顿**：老链路是 `DXGI/GDI → 原始 BGRA → Dart isolate → 主 Flutter 引擎 → 多窗口 MethodChannel 大字节数组 → 子 Flutter 引擎 → GPU 解码`。1920×1080 BGRA 每帧约 8.29 MB，16 FPS 原始吞吐约 132.7 MB/s，不含多次复制和解码。原 `dual_screen_dxgi.dll` 即使存在，也未消除这条 Flutter IPC。

## 二、新架构

```text
Flutter Material 3 主界面（保留 UI）
    │
    ├── Rust spanpilot_core.dll 进程/窗口管理
    │    ├── GetProcessTimes 创建时间 > Router 启动时间，才是“新程序”
    │    ├── EnumWindows：只检查普通、可见、非工具窗
    │    ├── 一次性 SetWindowPos；绝不追抢旧窗口
    │    └── 从 HWND 上次出现/重新激活推断“新程序”已禁用
    │
    ├── Rust 标题栏拖动（Win32 HTCAPTION + SetWindowPos）
    │    └── 主屏指针继续移动；仅标题栏拖动实时移动真实窗口
    │
    ├── Flutter capture isolate
    │    ├── 可选 Rust/DXGI Desktop Duplication（由实际 DLL 构建决定）
    │    ├── GDI 兼容读取（低帧率、可靠回退）
    │    └── Rust 本地共享 BGRA 映射（带 Mutex）
    │         │ 仅在独立操作预览中活跃时使用
    │         └── Flutter IPC 只传 name/width/height/revision
    │
    └── Flutter 独立扩展屏预览
         ├── 直接从本机 Rust 共享映射读取最新帧
         ├── Flutter 仍负责 BGRA → ui.Image 解码/展示
         └── 虚拟箭头由 MonitorSurface 绘制，不是第二 HID
```

### 自动迁移精确新规则

- **启动前已打开的普通程序**：绝不自动搬动，即使旧窗口重新出现/单实例被唤醒、重新创建 HWND、被手动移回主屏、再启动控制台或恢复路由。
- **控制台启动后创建的新进程**：若可以读取进程创建时间，且符合普通可见顶层窗口筛选，并且位于主屏，则**最多尝试迁移一次**到扩展屏；不持续重试。
- **控制台自身窗口**：通过进程 PID 与 EXE 路径/名称识别，始终留在主屏；即使 Flutter 子引擎为另外一个 PID 也不自动搬走。
- 如果 PID 创建时间不能读取（权限、保护程序等），**不做危险的猜测和搬迁**；新进程已有的多窗口、多会话和独占/最大化场景仍有局限。
- 如果 `spanpilot_core.dll` 缺失或 ABI 不匹配，自动窗口路由直接停用，**不再恢复有误搬窗历史的 Dart WindowRouter**。

### 鼠标准确能力边界

- 默认：`onPointerDown/Move` 只更新主屏虚拟指针，Rust 用 HTCAPTION 命中检测处理普通 Windows 标题栏的实时拖动；此过程不移动 OS 光标。
- 普通应用内部的点击、文本选取、文件拖拽等没有可靠的“无驱动双光标”通用接口：保留松键后一次性的真实系统鼠标 `SendInput` 回放，执行后恢复光标。
- `Ctrl+Shift+M` 可切到实时 WM_MOUSE 消息实验模式，但不能保证目标应用接受；不伪称独立的第二个系统指针。
- Esc、应用关闭、超时、切换模式仍有状态清理；后台输入放在独立 isolate，窗口事件本身不阻塞 Flutter 主 UI。

### 画面与性能准确能力边界

- Rust 本地命名共享内存替代了**独立预览窗口的多兆字节 MethodChannel payload**；后台只发送小型元数据。
- Rust 从 GDI/DXGI 借用原生 BGRA 指针同步写入映射，Windows Mutex 保证子窗口不会看到半帧；每次最多 1920×1080 BGRA。
- 主页面独立缩略图继续低频，子窗口按消费进度 ACK；读者异常/窗口关闭有有限超时释放背压。
- **尚未实现 Flutter GPU 原生纹理零拷贝。** Windows 原生 texture registrar 支持 D3D11 texture / DXGI shared-handle，但需要在 Flutter Windows embedder 注册 GPU surface callback，由 Rust/D3D11 提供共享纹理，并完成跨引擎生命周期管理。这是实测仍卡时应做的下一步，而不是盲目把 GDI FPS 提高。
- Rust DXGI 抓取仍可能初始化失败，当前 `dual_screen_dxgi.dll` 为可选模块；实际 GPU 后端要以编译回执和运行日志为准。

## 三、Windows PowerShell 5.1 验证

本分支不会自动合并 `main`。已有克隆：
`C:\Users\Administrator\Downloads\114514-M3-MAIN`。

```powershell
$ErrorActionPreference='Stop'
$repo=Join-Path $env:USERPROFILE 'Downloads\114514-M3-MAIN'
$qa=Join-Path $env:USERPROFILE 'Downloads\SpanPilot-RUST-QA'
$branch='fix/rust-native-core-20261203'
Get-Process DualScreenStudio_M3,dual-screen-console-dxgi,dual-screen-console-gdi -ErrorAction SilentlyContinue | Stop-Process -Force
if(-not(Test-Path (Join-Path $repo '.git'))){throw 'GIT_ROOT_MISSING'}
Set-Location $repo
git remote set-url origin https://github.com/Sahanaz1337/SpanPilot.git
git fetch origin "+refs/heads/${branch}:refs/remotes/origin/${branch}"
if($LASTEXITCODE -ne 0){throw 'FETCH_FAILED'}
if(-not(Test-Path $qa)){
  git worktree add --detach $qa "refs/remotes/origin/$branch"
  if($LASTEXITCODE -ne 0){throw 'WORKTREE_FAILED'}
}
Set-Location $qa
.\build-and-run-m3.cmd
if($LASTEXITCODE -ne 0){throw 'BUILD_FAILED'}
```

此构建先运行 Flutter analyze + test，再强制运行 Rust `cargo test` 与 `cargo build`（Win64 MSVC），之后构建 Windows Release 并打包 `spanpilot_core.dll`。没有 Cargo/MSVC 会明确报错，**不会冒充 Rust 功能可用**。可选 DXGI 的编译失败则仍将明确记录 GDI fallback。

必须检查：
- 构建输出 `[PASS] SPANPILOT_RUST_ROUTER_SHARED_FRAME_INCLUDED`（必须）。
- `[PASS] RUST_DXGI_DLL_INCLUDED`（可选，只有看到才说明 DXGI DLL 真正打包）。
- `%LOCALAPPDATA%\DualScreenStudio\native-router.log`：`RUST_CORE`、`old_pid_skipped`、`new_windows_moved` 等。
- `%LOCALAPPDATA%\DualScreenStudio\capture-performance.log`：`native_shared_frames`、`sent_fps`、`capture_avg_ms`、`ack_blocked`。
- `%LOCALAPPDATA%\DualScreenStudio\capture-backend.log`：RUST_DXGI/GDI_FALLBACK/GDI_BALANCED。

## 四、暂未通过的验收

- 尚无 Cargo/Rust Windows x64 编译回执、Flutter analyze/test/Release 回执。
- 未进行真实 HDMI、MobaXterm、普通新程序/旧程序、窗口标题栏拖动、普通应用内部拖放、独立子窗口长时间运行的 E2E。
- 未测定真实 FPS、输入延迟、CPU/GPU 占用；不能凭源码宣称不卡、鼠标已完美或 DXGI 已运行。
- 源码已改动的地方集中在 Native、controller、preview 和构建；PR #1 的主要 Material 3 dashboard/theme/glass 卡片布局不改。

**发布策略：只进 Draft PR，等 Windows 验收后才考虑合并。**

### 参考资料

- Microsoft Desktop Duplication API: https://learn.microsoft.com/en-us/windows/win32/direct3ddxgi/desktop-dup-api
- Flutter Windows texture registrar (GPU surface): https://api.flutter.dev/windows-embedder/flutter__windows__texture__registrar_8cc_source.html
- Microsoft Mouse Capture semantics: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-mouse-input
