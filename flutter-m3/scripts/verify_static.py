#!/usr/bin/env python3
"""Offline source sanity checks, not a substitute for flutter analyze/build."""
from pathlib import Path
import re
import sys
from pygments.lexers import get_lexer_by_name
from pygments.token import Token

root = Path(__file__).resolve().parents[1]
files = sorted((root/'lib').rglob('*.dart')) + sorted((root/'test').rglob('*.dart'))
assert len(files) >= 9, f'Unexpected missing Dart sources ({len(files)})'
lexer = get_lexer_by_name('dart')
paired = {')':'(',']':'[','}':'{'}
for path in files:
    stack = []
    raw = path.read_text(encoding='utf-8')
    for token,value in lexer.get_tokens(raw):
        if token in Token.Comment or token in Token.Literal.String:
            continue
        if token in Token.Punctuation:
            for char in value:
                if char in '([{': stack.append(char)
                elif char in ')]}':
                    assert stack and stack.pop() == paired[char], (path, 'mismatched delimiter', char)
    assert not stack, (path, 'unclosed delimiters', stack)
    for imp in re.findall(r"import\s+'(\.\.?/[^']+)'", raw):
        assert (path.parent / imp).exists(), f'Missing import {imp} in {path}'
    print('[PASS] bracket balance / imports:', path.relative_to(root))

all_code = '\n'.join(x.read_text('utf-8') for x in files)
for symbol in ['EnumDisplayMonitors','CreateDIBSection','StretchBlt','SendInput',
               'SetWindowDisplayAffinity','Isolate.spawn','useMaterial3: true',
               'PointerScrollEvent','previewToDesktop','darkTheme: AppTheme.make',
               'Win32GdiCaptureSession']:
    assert symbol in all_code, f'Missing required feature {symbol}'
for prohibited in ['CreateRemoteThread','WriteProcessMemory','OpenProcess',
                   'RegSetValue','ChangeDisplaySettings','SetDisplayConfig',
                   'CreateService','SetWindowsHookEx']:
    assert prohibited not in all_code, f'Prohibited API detected: {prohibited}'
weights = (root/'lib/theme/app_theme.dart').read_text('utf-8')
assert weights.count('_weight(base.') == 15, 'Not all 15 typography tokens overridden'
assert '_configureCapture();' in (root/'lib/controller/display_controller.dart').read_text('utf-8')
print('[PASS] static required APIs, safety checks, all 15 bold tokens, worker startup')

# Pure mathematical reference checks: negative coordinates, letterboxing and edges.
from random import Random
rng = Random(20261201)
for i in range(5000):
    left = rng.randint(-3840, 3840)
    top = rng.randint(-2160, 2160)
    w = rng.randint(320,3840)
    h = rng.randint(240,2160)
    view_w = rng.randint(220,1200)
    view_h = rng.randint(180,1000)
    scale = min(view_w/w,view_h/h)
    dest_w,dest_h = w*scale,h*scale
    start_x,start_y = (view_w-dest_w)/2,(view_h-dest_h)/2
    # Center and exact edges of contain rectangle map inside monitor.
    for px,py in [(start_x,start_y), (start_x+dest_w,start_y+dest_h),
                  (start_x+dest_w*.5,start_y+dest_h*.5)]:
        nx,ny=(px-start_x)/dest_w,(py-start_y)/dest_h
        x,y = left+round(nx*(w-1)),top+round(ny*(h-1))
        assert left <= x < left+w and top <= y < top+h
print('[PASS] 5,000 signed-coordinate/letterbox reference scenarios')
print('[NOTE] Dart analyzer, Win32 build, and real HDMI tests NOT executed here')
