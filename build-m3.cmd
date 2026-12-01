@echo off
setlocal EnableExtensions
cd /d "%~dp0"
echo [M3] This builds a new Flutter Material 3 application.
echo [M3] Legacy Rust Win32 binaries will not be overwritten.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0flutter-m3\scripts\build-windows.ps1" -PublishRoot "%~dp0dist\DualScreenStudio_M3"
if errorlevel 1 (
    echo [FAIL] M3 build failed. Old Rust programs remain unchanged.
    exit /b 1
)
echo [PASS] M3 BUILD COMPLETE
exit /b 0
