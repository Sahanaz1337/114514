# Dual Screen Studio M3 v0.5.1 — Flutter analyze hotfix

修复 Windows 上 `flutter analyze` 输出的 6 条问题：

- `display_controller.dart` 两处 `curly_braces_in_flow_control_structures`：为 `if (api == null)` 添加代码块。
- `win32_api.dart` 两处 `library_private_types_in_public_api`：将使用私有 FFI 回调类型的字段 `enumDisplayMonitors` / `enumWindows` 变为 `_enumDisplayMonitors` / `_enumWindows`，同步更新类内部引用。**没有改变 Windows API 调用功能。**
- `app_theme_test.dart` 两处 `deprecated_member_use`：`FontWeight.index` 改为 `FontWeight.value`。

## 安装

将本 ZIP 中的文件全部解压并覆盖到 `C:\Users\Administrator\Downloads\rust-dual-monitor-fixed`（保留文件夹层级）；无需删除旧 Rust EXE。然后在 PowerShell 5.1 执行：

```powershell
cd "$env:USERPROFILE\Downloads\rust-dual-monitor-fixed"
.\build-and-run-m3.cmd
```

`6 packages have newer versions` 只是依赖版本提示，不是这次 analyze 失败的原因。**请勿关闭 analyzer 或忽略其退出码。**

## 验证边界

已运行 `verify_static.py` 和 `verify_upgrade.py`，均通过；未在本环境运行 Flutter SDK `flutter analyze` / `flutter test` / Windows MSVC 编译。若出现新的错误，以 Windows 实际输出为准。
