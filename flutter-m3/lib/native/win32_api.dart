// Dart FFI bindings to documented, user-mode Windows APIs only.
// No driver, hooks, injection, display-mode changes, registry, or admin needed.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import '../core/monitor.dart';
import 'capture_source.dart';

final class WinRect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class WinPoint extends Struct {
  @Int32()
  external int x;
  @Int32()
  external int y;
}

final class WinMonitorInfoEx extends Struct {
  @Uint32()
  external int cbSize;
  external WinRect rcMonitor;
  external WinRect rcWork;
  @Uint32()
  external int dwFlags;
  @Array(32)
  external Array<Uint16> szDevice;
}

final class WinBitmapInfoHeader extends Struct {
  @Uint32()
  external int biSize;
  @Int32()
  external int biWidth;
  @Int32()
  external int biHeight;
  @Uint16()
  external int biPlanes;
  @Uint16()
  external int biBitCount;
  @Uint32()
  external int biCompression;
  @Uint32()
  external int biSizeImage;
  @Int32()
  external int biXPelsPerMeter;
  @Int32()
  external int biYPelsPerMeter;
  @Uint32()
  external int biClrUsed;
  @Uint32()
  external int biClrImportant;
}

final class WinRgbQuad extends Struct {
  @Uint8()
  external int blue;
  @Uint8()
  external int green;
  @Uint8()
  external int red;
  @Uint8()
  external int reserved;
}

final class WinBitmapInfo extends Struct {
  external WinBitmapInfoHeader bmiHeader;
  @Array(1)
  external Array<WinRgbQuad> bmiColors;
}

// Correct x64 Win32 INPUT layout: DWORD type, padding, MOUSEINPUT (32 B).
final class WinMouseInput extends Struct {
  @Int32()
  external int dx;
  @Int32()
  external int dy;
  @Uint32()
  external int mouseData;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int time;
  @IntPtr()
  external int dwExtraInfo;
}

final class WinInput extends Struct {
  @Uint32()
  external int type;
  external WinMouseInput mouse;
}

typedef _MonitorEnumProc = Int32 Function(
    IntPtr, IntPtr, Pointer<WinRect>, IntPtr);
typedef _WindowEnumProc = Int32 Function(IntPtr, IntPtr);

typedef _EnumDisplayMonitorsNative = Int32 Function(IntPtr, Pointer<WinRect>,
    Pointer<NativeFunction<_MonitorEnumProc>>, IntPtr);
typedef _GetMonitorInfoNative = Int32 Function(IntPtr, Pointer<WinMonitorInfoEx>);
typedef _GetDCNative = IntPtr Function(IntPtr);
typedef _ReleaseDCNative = Int32 Function(IntPtr, IntPtr);
typedef _CreateCompatibleDCNative = IntPtr Function(IntPtr);
typedef _DeleteDCNative = Int32 Function(IntPtr);
typedef _CreateDIBSectionNative = IntPtr Function(IntPtr,
    Pointer<WinBitmapInfo>, Uint32, Pointer<Pointer<Void>>, IntPtr, Uint32);
typedef _SelectObjectNative = IntPtr Function(IntPtr, IntPtr);
typedef _DeleteObjectNative = Int32 Function(IntPtr);
typedef _SetStretchBltModeNative = Int32 Function(IntPtr, Int32);
typedef _StretchBltNative = Int32 Function(IntPtr, Int32, Int32, Int32,
    Int32, IntPtr, Int32, Int32, Int32, Int32, Uint32);
typedef _SendInputNative = Uint32 Function(Uint32, Pointer<WinInput>, Int32);
typedef _SetCursorPosNative = Int32 Function(Int32, Int32);
typedef _GetCursorPosNative = Int32 Function(Pointer<WinPoint>);
typedef _GetWindowRectNative = Int32 Function(IntPtr, Pointer<WinRect>);
typedef _GetWindowThreadProcessIdNative = Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _GetCurrentProcessIdNative = Uint32 Function();
typedef _EnumWindowsNative = Int32 Function(
    Pointer<NativeFunction<_WindowEnumProc>>, IntPtr);
typedef _IsWindowVisibleNative = Int32 Function(IntPtr);
typedef _SetWindowDisplayAffinityNative = Int32 Function(IntPtr, Uint32);
typedef _GetLastErrorNative = Uint32 Function();

class Win32Api {
  Win32Api() {
    if (!Platform.isWindows) {
      throw UnsupportedError('Windows 10/11 required');
    }
    final user32 = DynamicLibrary.open('user32.dll');
    final gdi32 = DynamicLibrary.open('gdi32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    _enumDisplayMonitors = user32.lookupFunction<_EnumDisplayMonitorsNative,
        int Function(int, Pointer<WinRect>,
            Pointer<NativeFunction<_MonitorEnumProc>>, int)>(
        'EnumDisplayMonitors');
    getMonitorInfo = user32.lookupFunction<_GetMonitorInfoNative,
        int Function(int, Pointer<WinMonitorInfoEx>)>('GetMonitorInfoW');
    getDC = user32.lookupFunction<_GetDCNative, int Function(int)>('GetDC');
    releaseDC = user32.lookupFunction<_ReleaseDCNative,
        int Function(int, int)>('ReleaseDC');
    createCompatibleDC = gdi32.lookupFunction<_CreateCompatibleDCNative,
        int Function(int)>('CreateCompatibleDC');
    deleteDC = gdi32.lookupFunction<_DeleteDCNative, int Function(int)>('DeleteDC');
    createDIBSection = gdi32.lookupFunction<_CreateDIBSectionNative,
        int Function(int, Pointer<WinBitmapInfo>, int,
            Pointer<Pointer<Void>>, int, int)>('CreateDIBSection');
    selectObject = gdi32.lookupFunction<_SelectObjectNative,
        int Function(int, int)>('SelectObject');
    deleteObject = gdi32.lookupFunction<_DeleteObjectNative,
        int Function(int)>('DeleteObject');
    setStretchBltMode = gdi32.lookupFunction<_SetStretchBltModeNative,
        int Function(int, int)>('SetStretchBltMode');
    stretchBlt = gdi32.lookupFunction<_StretchBltNative,
        int Function(int, int, int, int, int, int, int, int, int, int, int)>(
        'StretchBlt');
    sendInput = user32.lookupFunction<_SendInputNative,
        int Function(int, Pointer<WinInput>, int)>('SendInput');
    setCursorPos = user32.lookupFunction<_SetCursorPosNative,
        int Function(int, int)>('SetCursorPos');
    getCursorPos = user32.lookupFunction<_GetCursorPosNative,
        int Function(Pointer<WinPoint>)>('GetCursorPos');
    getWindowRect = user32.lookupFunction<_GetWindowRectNative,
        int Function(int, Pointer<WinRect>)>('GetWindowRect');
    getWindowThreadProcessId = user32.lookupFunction<_GetWindowThreadProcessIdNative,
        int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
    getCurrentProcessId = kernel32.lookupFunction<_GetCurrentProcessIdNative,
        int Function()>('GetCurrentProcessId');
    _enumWindows = user32.lookupFunction<_EnumWindowsNative,
        int Function(Pointer<NativeFunction<_WindowEnumProc>>, int)>(
        'EnumWindows');
    isWindowVisible = user32.lookupFunction<_IsWindowVisibleNative,
        int Function(int)>('IsWindowVisible');
    setWindowDisplayAffinity = user32.lookupFunction<_SetWindowDisplayAffinityNative,
        int Function(int, int)>('SetWindowDisplayAffinity');
    getLastError = kernel32.lookupFunction<_GetLastErrorNative,
        int Function()>('GetLastError');
  }

  late final int Function(int, Pointer<WinRect>,
      Pointer<NativeFunction<_MonitorEnumProc>>, int) _enumDisplayMonitors;
  late final int Function(int, Pointer<WinMonitorInfoEx>) getMonitorInfo;
  late final int Function(int) getDC;
  late final int Function(int, int) releaseDC;
  late final int Function(int) createCompatibleDC;
  late final int Function(int) deleteDC;
  late final int Function(int, Pointer<WinBitmapInfo>, int,
      Pointer<Pointer<Void>>, int, int) createDIBSection;
  late final int Function(int, int) selectObject;
  late final int Function(int) deleteObject;
  late final int Function(int, int) setStretchBltMode;
  late final int Function(int, int, int, int, int, int, int, int, int, int, int)
      stretchBlt;
  late final int Function(int, Pointer<WinInput>, int) sendInput;
  late final int Function(int, int) setCursorPos;
  late final int Function(Pointer<WinPoint>) getCursorPos;
  late final int Function(int, Pointer<WinRect>) getWindowRect;
  late final int Function(int, Pointer<Uint32>) getWindowThreadProcessId;
  late final int Function() getCurrentProcessId;
  late final int Function(Pointer<NativeFunction<_WindowEnumProc>>, int)
      _enumWindows;
  late final int Function(int) isWindowVisible;
  late final int Function(int, int) setWindowDisplayAffinity;
  late final int Function() getLastError;

  static Win32Api? _callbackApi;
  static List<MonitorInfo>? _callbackMonitors;
  static List<int>? _callbackWindows;

  static int _monitorCallback(
      int handle, int hdc, Pointer<WinRect> rect, int data) {
    final api = _callbackApi;
    final output = _callbackMonitors;
    if (api == null || output == null) return 0;
    final info = calloc<WinMonitorInfoEx>();
    try {
      info.ref.cbSize = sizeOf<WinMonitorInfoEx>();
      if (api.getMonitorInfo(handle, info) == 0) return 1;
      final b = info.ref.rcMonitor;
      final codeUnits = <int>[];
      for (var i = 0; i < 32; i++) {
        final c = info.ref.szDevice[i];
        if (c == 0) break;
        codeUnits.add(c);
      }
      final name = String.fromCharCodes(codeUnits);
      if (b.right > b.left && b.bottom > b.top) {
        output.add(MonitorInfo(
          id: name.isNotEmpty ? name : 'DISPLAY-${output.length + 1}',
          left: b.left,
          top: b.top,
          width: b.right - b.left,
          height: b.bottom - b.top,
          primary: (info.ref.dwFlags & 1) != 0,
        ));
      }
      return 1;
    } finally {
      calloc.free(info);
    }
  }

  List<MonitorInfo> monitors() {
    final previousApi = _callbackApi;
    final previousList = _callbackMonitors;
    final items = <MonitorInfo>[];
    _callbackApi = this;
    _callbackMonitors = items;
    try {
      final callback = Pointer.fromFunction<_MonitorEnumProc>(_monitorCallback, 0);
      if (_enumDisplayMonitors(0, nullptr, callback, 0) == 0) {
        throw StateError('EnumDisplayMonitors failed: ${getLastError()}');
      }
      items.sort((a, b) {
        if (a.primary != b.primary) return a.primary ? -1 : 1;
        return a.left.compareTo(b.left);
      });
      return List.unmodifiable(items);
    } finally {
      _callbackApi = previousApi;
      _callbackMonitors = previousList;
    }
  }

  static int _windowCallback(int hwnd, int data) {
    final api = _callbackApi;
    if (api == null || api.isWindowVisible(hwnd) == 0) return 1;
    final processId = calloc<Uint32>();
    try {
      api.getWindowThreadProcessId(hwnd, processId);
      if (processId.value == data) _callbackWindows?.add(hwnd);
    } finally {
      calloc.free(processId);
    }
    return 1;
  }

  List<int> ownWindowHandles() {
    final previousApi = _callbackApi;
    final previousWindows = _callbackWindows;
    final windows = <int>[];
    _callbackApi = this;
    _callbackWindows = windows;
    try {
      _enumWindows(Pointer.fromFunction<_WindowEnumProc>(_windowCallback, 0),
          getCurrentProcessId());
      return windows;
    } finally {
      _callbackApi = previousApi;
      _callbackWindows = previousWindows;
    }
  }

  DesktopRect? windowBounds(int hwnd) {
    if (hwnd == 0) return null;
    final p = calloc<WinRect>();
    try {
      if (getWindowRect(hwnd, p) == 0) return null;
      return DesktopRect(p.ref.left, p.ref.top, p.ref.right, p.ref.bottom);
    } finally {
      calloc.free(p);
    }
  }

  /// Returns true if Windows accepted capture exclusion; not all screen
  /// capture programs obey it. False triggers the safe pause fallback.
  bool setCaptureExclusion(int hwnd, {required bool recordingMode}) {
    if (hwnd == 0) return false;
    if (recordingMode) {
      setWindowDisplayAffinity(hwnd, 0); // WDA_NONE
      return false;
    }
    if (setWindowDisplayAffinity(hwnd, 0x11) != 0) return true;
    return setWindowDisplayAffinity(hwnd, 1) != 0; // WDA_MONITOR
  }

  DesktopPoint? cursorPosition() {
    final p = calloc<WinPoint>();
    try {
      if (getCursorPos(p) == 0) return null;
      return DesktopPoint(p.ref.x, p.ref.y);
    } finally {
      calloc.free(p);
    }
  }

  void _mouseEvent(int flags, {int mouseData = 0}) {
    final p = calloc<WinInput>();
    try {
      p.ref.type = 0; // INPUT_MOUSE
      p.ref.mouse.dx = 0;
      p.ref.mouse.dy = 0;
      p.ref.mouse.mouseData = mouseData & 0xFFFFFFFF;
      p.ref.mouse.dwFlags = flags;
      p.ref.mouse.time = 0;
      p.ref.mouse.dwExtraInfo = 0;
      if (sendInput(1, p, sizeOf<WinInput>()) != 1) {
        throw StateError('SendInput was blocked (Win32 ${getLastError()}); '
            'check target app privileges/focus.');
      }
    } finally {
      calloc.free(p);
    }
  }

  bool _isOnWindow(DesktopPoint p, DesktopRect bounds) =>
      p.x >= bounds.left && p.x < bounds.right &&
      p.y >= bounds.top && p.y < bounds.bottom;

  List<DesktopRect> _ownWindowBounds() =>
      ownWindowHandles().map(windowBounds).nonNulls.toList();

  static const _leftDown = 0x0002;
  static const _leftUp = 0x0004;
  static const _rightDown = 0x0008;
  static const _rightUp = 0x0010;
  static const _middleDown = 0x0020;
  static const _middleUp = 0x0040;
  static const _wheel = 0x0800;

  (int, int) _buttonFlags(int buttons) {
    if ((buttons & 2) != 0) return (_rightDown, _rightUp);
    if ((buttons & 4) != 0) return (_middleDown, _middleUp);
    return (_leftDown, _leftUp);
  }

  // Streaming remote gestures: send DOWN when the user presses and UP when
  // released, rather than replaying a held drag after the user lets go.
  // There is still only one real Windows cursor, shared by both monitors.
  int _remoteButtons = 0;
  DesktopPoint? _remoteOriginal;
  DesktopPoint? _remoteLast;

  void remoteBegin(DesktopPoint point, int buttons) {
    remoteCancel();
    if (_ownWindowBounds().any((bounds) => _isOnWindow(point, bounds))) {
      throw StateError('Cannot press inside this controller window');
    }
    final original = cursorPosition();
    if (setCursorPos(point.x, point.y) == 0) {
      throw StateError('SetCursorPos failed: ${getLastError()}');
    }
    final (down, _) = _buttonFlags(buttons);
    try {
      _mouseEvent(down);
      _remoteOriginal = original;
      _remoteLast = point;
      _remoteButtons = buttons;
    } catch (_) {
      if (original != null) {
        setCursorPos(original.x, original.y);
      }
      rethrow;
    }
  }

  void remoteMove(DesktopPoint point) {
    if (_remoteButtons == 0) {
      return;
    }
    if (setCursorPos(point.x, point.y) == 0) {
      throw StateError('SetCursorPos failed: ${getLastError()}');
    }
    _remoteLast = point;
  }

  Future<void> remoteEnd(DesktopPoint point) async {
    if (_remoteButtons == 0) {
      return;
    }
    try {
      remoteMove(point);
    } finally {
      final saved = _remoteOriginal;
      final last = _remoteLast;
      final (_, up) = _buttonFlags(_remoteButtons);
      _remoteButtons = 0;
      _remoteOriginal = null;
      _remoteLast = null;
      try {
        _mouseEvent(up);
      } finally {
        if (saved != null && last != null) {
          await _restoreCursor(saved, last);
        }
      }
    }
  }

  // The watchdog and cancel/close paths must always send a button-up.
  void remoteCancel() {
    if (_remoteButtons == 0) {
      return;
    }
    final saved = _remoteOriginal;
    final last = _remoteLast;
    final (_, up) = _buttonFlags(_remoteButtons);
    _remoteButtons = 0;
    _remoteOriginal = null;
    _remoteLast = null;
    try {
      _mouseEvent(up);
    } finally {
      if (saved != null && last != null) {
        final now = cursorPosition();
        if (now != null &&
            (now.x - last.x).abs() <= 3 &&
            (now.y - last.y).abs() <= 3) {
          setCursorPos(saved.x, saved.y);
        }
      }
    }
  }

  bool get remoteButtonHeld => _remoteButtons != 0;

  /// Bound a long drag replay to at most 24 positions while preserving the
  /// first/last targets and spacing samples across the entire path.
  static List<DesktopPoint> sampleDragPath(
    List<DesktopPoint> points, {int maxSamples = 24}
  ) {
    if (maxSamples < 2 || points.length <= maxSamples) {
      return points;
    }
    final result = <DesktopPoint>[points.first];
    final length = points.length - 1;
    for (var step = 1; step < maxSamples - 1; step++) {
      final index = (step * length / (maxSamples - 1)).round();
      result.add(points[index]);
    }
    result.add(points.last);
    return result;
  }

  Future<void> clickOrDrag(List<DesktopPoint> points, int buttons) async {
    if (points.isEmpty) return;
    final windows = _ownWindowBounds();
    if (windows.any((bounds) => points.any((p) => _isOnWindow(p, bounds)))) {
      throw StateError('已阻止操作本控制台窗口，防止无限递归');
    }
    final original = cursorPosition();
    final (down, up) = _buttonFlags(buttons);
    final first = points.first;
    if (setCursorPos(first.x, first.y) == 0) {
      throw StateError('SetCursorPos failed: ${getLastError()}');
    }
    var buttonHeld = false;
    var finalPoint = first;
    try {
      _mouseEvent(down);
      buttonHeld = true;
      if (points.length > 1) {
        for (final point in sampleDragPath(points).skip(1)) {
          if (setCursorPos(point.x, point.y) == 0) {
            throw StateError('SetCursorPos failed: ${getLastError()}');
          }
          finalPoint = point;
          // Replay is bounded and runs in the input isolate, never on UI.
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
    } finally {
      try {
        if (buttonHeld) {
          _mouseEvent(up);
        }
      } finally {
        // If SendInput rejects the UP (e.g. UIPI), still restore the one
        // physical system cursor instead of leaving it on the HDMI screen.
        await _restoreCursor(original, finalPoint);
      }
    }
  }

  Future<void> wheelAt(DesktopPoint point, double dy) async {
    if (dy == 0 || _ownWindowBounds().any((bounds) => _isOnWindow(point, bounds))) {
      return;
    }
    final original = cursorPosition();
    if (setCursorPos(point.x, point.y) == 0) {
      throw StateError('SetCursorPos failed: ${getLastError()}');
    }
    try {
      // Windows positive wheel delta scrolls up; Flutter +dy is down.
      _mouseEvent(_wheel, mouseData: dy > 0 ? -120 : 120);
    } finally {
      await _restoreCursor(original, point);
    }
  }

  Future<void> _restoreCursor(DesktopPoint? original, DesktopPoint last) async {
    if (original == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 75));
    final now = cursorPosition();
    // Respect a user's intentional cursor movement while input is replayed.
    if (now != null && (now.x - last.x).abs() <= 3 &&
        (now.y - last.y).abs() <= 3) {
      setCursorPos(original.x, original.y);
    }
  }
}

class Win32GdiCaptureSession implements CaptureSource {
  Win32GdiCaptureSession(this.api, this.monitor,
      {int maxWidth = 960, int maxHeight = 600}) {
    final scale = [
      1.0,
      maxWidth / monitor.width,
      maxHeight / monitor.height,
    ].reduce((a, b) => a < b ? a : b);
    width = (monitor.width * scale).round().clamp(1, maxWidth).toInt();
    height = (monitor.height * scale).round().clamp(1, maxHeight).toInt();
    screenDC = api.getDC(0);
    if (screenDC == 0) throw StateError('GetDC failed');
    memoryDC = api.createCompatibleDC(screenDC);
    if (memoryDC == 0) {
      api.releaseDC(0, screenDC);
      throw StateError('CreateCompatibleDC failed');
    }
    final info = calloc<WinBitmapInfo>();
    final pixelsOut = calloc<Pointer<Void>>();
    try {
      info.ref.bmiHeader.biSize = sizeOf<WinBitmapInfoHeader>();
      info.ref.bmiHeader.biWidth = width;
      info.ref.bmiHeader.biHeight = -height; // Top-down BGRA.
      info.ref.bmiHeader.biPlanes = 1;
      info.ref.bmiHeader.biBitCount = 32;
      info.ref.bmiHeader.biCompression = 0; // BI_RGB
      info.ref.bmiHeader.biSizeImage = width * height * 4;
      bitmap = api.createDIBSection(screenDC, info, 0, pixelsOut, 0, 0);
      if (bitmap == 0 || pixelsOut.value == nullptr) {
        throw StateError('CreateDIBSection failed: ${api.getLastError()}');
      }
      pixels = pixelsOut.value.cast<Uint8>();
      oldBitmap = api.selectObject(memoryDC, bitmap);
      if (oldBitmap == 0 || oldBitmap == -1) {
        throw StateError('SelectObject failed');
      }
      api.setStretchBltMode(memoryDC, 3); // COLORONCOLOR
    } catch (_) {
      if (bitmap != 0) api.deleteObject(bitmap);
      api.deleteDC(memoryDC);
      api.releaseDC(0, screenDC);
      rethrow;
    } finally {
      calloc.free(info);
      calloc.free(pixelsOut);
    }
  }

  final Win32Api api;
  final MonitorInfo monitor;
  @override
  late final int width;
  @override
  late final int height;
  late final int screenDC;
  late final int memoryDC;
  int bitmap = 0;
  int oldBitmap = 0;
  late final Pointer<Uint8> pixels;
  @override
  Pointer<Uint8> get nativePixels => pixels;
  bool disposed = false;

  @override
  Uint8List capture({bool copyPixels = true}) {
    if (disposed) throw StateError('capture session disposed');
    // Downsample directly in GDI; avoid 4K raw frame transfers to Flutter UI.
    final ok = api.stretchBlt(
      memoryDC, 0, 0, width, height,
      screenDC, monitor.left, monitor.top, monitor.width, monitor.height,
      0x00CC0020 | 0x40000000, // SRCCOPY | CAPTUREBLT
    );
    if (ok == 0) {
      throw StateError('StretchBlt failed: ${api.getLastError()}');
    }
    final nativePixels = pixels.asTypedList(width * height * 4);
    // When the caller immediately transfers the frame to another Dart isolate,
    // avoid an extra heap-sized copy. The native view is only valid until the
    // next capture or session disposal.
    return copyPixels ? Uint8List.fromList(nativePixels) : nativePixels;
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    if (oldBitmap != 0 && oldBitmap != -1) {
      api.selectObject(memoryDC, oldBitmap);
    }
    if (bitmap != 0) api.deleteObject(bitmap);
    api.deleteDC(memoryDC);
    api.releaseDC(0, screenDC);
  }
}
