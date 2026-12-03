# Flutter/Material 3 Windows x64 build; never runs the old Rust build command.
# Compatible with Windows PowerShell 5.1. No administrator access required.
param([string]$PublishRoot = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Invoke-Flutter([string[]]$Arguments) {
    Write-Host ('[M3] flutter ' + ($Arguments -join ' ')) -ForegroundColor Cyan
    & flutter @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ('Flutter command failed (exit ' + $LASTEXITCODE + '): ' + ($Arguments -join ' '))
    }
}

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter SDK not found in PATH. Install Flutter stable + Visual Studio Desktop development with C++, then reopen PowerShell.'
}

Write-Host '[M3] Flutter Material 3 UI build (NOT Rust Win32 v0.2)' -ForegroundColor Magenta
Invoke-Flutter -Arguments @('config', '--enable-windows-desktop')
Invoke-Flutter -Arguments @('create', '--platforms=windows', '--project-name=m3_dual_screen', '.')

# Give the EXE a unique visible identity. Flutter uses BINARY_NAME in CMakeLists.
$cmake = Join-Path $root 'windows\CMakeLists.txt'
if (-not (Test-Path $cmake)) { throw 'Flutter did not generate windows/CMakeLists.txt.' }
$raw = [System.IO.File]::ReadAllText($cmake)
$pattern = '(?m)^\s*set\(BINARY_NAME\s+"[^"]+"\)'
if (-not [regex]::IsMatch($raw, $pattern)) {
    throw 'Flutter Windows CMake template changed; cannot safely rename EXE. No binary published.'
}
$new = [regex]::Replace($raw, $pattern, 'set(BINARY_NAME "DualScreenStudio_M3")')
if ($new -ne $raw) {
    [System.IO.File]::WriteAllText($cmake, $new, $utf8NoBom)
}

# Change the window caption only, without touching OS, monitor, or driver config.
$runner = Join-Path $root 'windows\runner\main.cpp'
if (Test-Path $runner) {
    $src = [System.IO.File]::ReadAllText($runner)
    $changed = [regex]::Replace($src, 'CreateAndShow\(L"[^"]+"', 'CreateAndShow(L"Dual Screen Studio M3"')
    if ($changed -ne $src) {
        [System.IO.File]::WriteAllText($runner, $changed, $utf8NoBom)
    }
}

$manifest = Join-Path $root 'windows\runner\runner.exe.manifest'
if (Test-Path $manifest) {
    $xml = [System.IO.File]::ReadAllText($manifest)
    if ($xml -notmatch 'PerMonitorV2') {
        Write-Warning 'Generated Flutter app manifest has no PerMonitorV2 DPI declaration; check mixed-scale monitors manually.'
    }
}

Invoke-Flutter -Arguments @('pub', 'get')
Invoke-Flutter -Arguments @('analyze')
Invoke-Flutter -Arguments @('test')

# The std-only Rust core is REQUIRED. Without it the old Dart routing
# heuristic must never silently resume moving preexisting applications.
$nativeCoreManifest = Join-Path $root 'native\spanpilot_core\Cargo.toml'
if (-not (Test-Path $nativeCoreManifest)) {
    throw 'SPANPILOT_NATIVE_CORE_SOURCE_MISSING'
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw 'SPANPILOT_RUST_CARGO_REQUIRED'
}
Write-Host '[RUST] Verifying native process-gated window routing and shared frames...' -ForegroundColor Cyan
& cargo test --manifest-path $nativeCoreManifest --release --target x86_64-pc-windows-msvc
if ($LASTEXITCODE -ne 0) { throw 'SPANPILOT_CORE_TEST_FAILED' }
& cargo build --manifest-path $nativeCoreManifest --release --target x86_64-pc-windows-msvc
if ($LASTEXITCODE -ne 0) { throw 'SPANPILOT_CORE_BUILD_FAILED' }
$nativeCoreDll = Join-Path $root 'native\spanpilot_core\target\x86_64-pc-windows-msvc\release\spanpilot_core.dll'
if (-not (Test-Path $nativeCoreDll)) {
    throw 'SPANPILOT_CORE_DLL_NOT_FOUND'
}
Invoke-Flutter -Arguments @('build', 'windows', '--release')

$locations = @(
    (Join-Path $root 'build\windows\x64\runner\Release'),
    (Join-Path $root 'build\windows\runner\Release')
)
$built = $locations | Where-Object { Test-Path (Join-Path $_ 'DualScreenStudio_M3.exe') } | Select-Object -First 1
if (-not $built) { throw 'The expected M3 EXE was not built. Check Flutter compiler output.' }

if ([string]::IsNullOrWhiteSpace($PublishRoot)) {
    $PublishRoot = Join-Path $root 'dist\DualScreenStudio_M3'
}
$PublishRoot = [System.IO.Path]::GetFullPath($PublishRoot)
$parent = Split-Path -Parent $PublishRoot
New-Item -ItemType Directory -Force -Path $parent | Out-Null
$staging = $PublishRoot + '.__stage_' + $PID
$backup = $PublishRoot + '.__backup_' + $PID
if (Test-Path $staging) { Remove-Item -Recurse -Force $staging }
New-Item -ItemType Directory -Force -Path $staging | Out-Null
Copy-Item -Path (Join-Path $built '*') -Destination $staging -Recurse -Force
Copy-Item -Path $nativeCoreDll -Destination $staging -Force
Write-Host '[PASS] SPANPILOT_RUST_ROUTER_SHARED_FRAME_INCLUDED' -ForegroundColor Green
# Optional Rust DXGI backend. Failure must NOT prevent the Windows/GDI
# compatible Flutter application from being published. Cargo is only needed
# for the GPU-accelerated capture mode, not for Flutter itself.
$nativeManifest = Join-Path $root 'native\dual_screen_dxgi\Cargo.toml'
if ((Test-Path $nativeManifest) -and
    (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host '[M3] Building optional Rust DXGI backend...' -ForegroundColor Cyan
    & cargo build --manifest-path $nativeManifest --release --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE -eq 0) {
        $nativeDll = Join-Path $root 'native\dual_screen_dxgi\target\x86_64-pc-windows-msvc\release\dual_screen_dxgi.dll'
        if (Test-Path $nativeDll) {
            Copy-Item -Path $nativeDll -Destination $staging -Force
            Write-Host '[PASS] RUST_DXGI_DLL_INCLUDED' -ForegroundColor Green
        } else {
            Write-Warning 'Cargo reported success but DXGI DLL was not found: GDI fallback.'
        }
    } else {
        Write-Warning 'Rust DXGI build failed: compatible GDI capture remains available.'
    }
} else {
    Write-Host '[NOTE] Cargo not installed: GDI fallback only.' -ForegroundColor Yellow
}

foreach ($required in @('DualScreenStudio_M3.exe','flutter_windows.dll','data','spanpilot_core.dll')) {
    if (-not (Test-Path (Join-Path $staging $required))) {
        throw ('Flutter output was incomplete, missing: ' + $required)
    }
}

# Install as a separate bundle. Do not overwrite legacy Rust executables.
if (Test-Path $backup) { Remove-Item -Recurse -Force $backup }
if (Test-Path $PublishRoot) {
    try { Move-Item -Path $PublishRoot -Destination $backup -ErrorAction Stop }
    catch { throw 'Close the previous M3 app before upgrading its files. Old Rust EXEs remain untouched.' }
}
try {
    Move-Item -Path $staging -Destination $PublishRoot
} catch {
    if (Test-Path $backup) { Move-Item -Path $backup -Destination $PublishRoot }
    throw
}
if (Test-Path $backup) { Remove-Item -Recurse -Force $backup }

$exe = Join-Path $PublishRoot 'DualScreenStudio_M3.exe'
Write-Host ('[PASS] FLUTTER_M3_WINDOWS_BUNDLE=' + $PublishRoot) -ForegroundColor Green
Write-Host ('[PASS] FLUTTER_M3_EXE=' + $exe) -ForegroundColor Green
Write-Host '[NOTE] Run this M3 EXE, not dist\dual-screen-console-dxgi.exe or dist\dual-screen-console-gdi.exe.' -ForegroundColor Yellow
Write-Host '[NOTE] Distribute the whole bundle with flutter_windows.dll and data directory.' -ForegroundColor Yellow
