#!/usr/bin/env python3
from pathlib import Path
import re
root=Path(__file__).parent
for f in ['build-m3.cmd', 'run-m3.cmd', 'build-and-run-m3.cmd',
          'flutter-m3/pubspec.yaml', 'flutter-m3/lib/main.dart',
          'flutter-m3/lib/controller/display_controller.dart',
          'flutter-m3/scripts/build-windows.ps1']:
    assert (root/f).is_file(), f'missing {f}'
for f in root.glob('*.cmd'):
    txt=f.read_text(encoding='utf-8',errors='replace')
    assert 'rustc ' not in txt and 'cargo build' not in txt, f'stale Rust compile in {f}'
assert '0.5.0' in (root/'flutter-m3/pubspec.yaml').read_text()
controller=(root/'flutter-m3/lib/controller/display_controller.dart').read_text()
assert 'bool _forceSafePreview = true;' in controller
assert 'Future<void> _inputTail' in controller
assert '_frameEpoch' in controller
worker=(root/'flutter-m3/lib/native/capture_worker.dart').read_text()
assert 'currentById[id] != nextById[id]' in worker
assert 'activeFps != fps' in worker
build=(root/'flutter-m3/scripts/build-windows.ps1').read_text()
for symbol in ["Invoke-Flutter -Arguments @('analyze')", 'flutter_windows.dll',
               'DualScreenStudio_M3.exe', 'set(BINARY_NAME "DualScreenStudio_M3")']:
    assert symbol in build, f'missing build verification {symbol}'
print('[PASS] M3 upgrade path, isolation from Rust, safe-preview fixes, bundle checks')
