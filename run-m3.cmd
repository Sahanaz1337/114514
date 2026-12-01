@echo off
setlocal EnableExtensions
set "EXE=%~dp0dist\DualScreenStudio_M3\DualScreenStudio_M3.exe"
if not exist "%EXE%" (
    echo [ERROR] Flutter M3 EXE not found.
    echo [NEXT] Run .\build-m3.cmd in this directory first.
    echo [NOTE] dual-screen-console-dxgi.exe and dual-screen-console-gdi.exe are older Rust UI, not M3.
    exit /b 1
)
echo [M3] Launching Flutter Material 3: "%EXE%"
start "" "%EXE%"
exit /b 0
