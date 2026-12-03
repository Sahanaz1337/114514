// Virtual message mouse for conventional Windows desktop applications.
//
// Unlike SendInput + SetCursorPos, this deliberately does NOT move the shared
// Windows hardware cursor away from Flutter's main-screen preview. Mouse input
// messages are posted to the application beneath the target desktop point.
//
// Important limitation: games, Raw Input, UIPI-elevated apps and applications
// that require actual cursor position / foreground focus can ignore posted
// WM_MOUSE* messages. There is no second physical system cursor here.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../core/monitor.dart';
import 'win32_api.dart';

typedef _WindowFromPointNative = IntPtr Function(WinPoint);
typedef _ScreenToClientNative = Int32 Function(IntPtr, Pointer<WinPoint>);
typedef _PostMessageNative = Int32 Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _IsWindowNative = Int32 Function(IntPtr);

/// Retains an outstanding posted button-down until a button-up is accepted
/// into the target's message queue. A rejected post leaves state intact for
/// watchdog retries. This class does not itself call Win32 APIs.
class VirtualMouseHoldState {
  int _handle = 0;
  int _buttons = 0;
  DesktopPoint? _lastPoint;

  bool get isHeld => _handle != 0;
  int get handle => _handle;
  int get buttons => _buttons;
  DesktopPoint? get lastPoint => _lastPoint;

  void begin(int handle, int buttons, DesktopPoint point) {
    if (handle == 0 || buttons == 0 || isHeld) {
      throw StateError('Invalid virtual mouse hold transition');
    }
    _handle = handle;
    _buttons = buttons;
    _lastPoint = point;
  }

  void move(DesktopPoint point) {
    if (isHeld) _lastPoint = point;
  }

  void release(
    DesktopPoint point,
    void Function(int handle, int buttons, DesktopPoint at) postUp, {
    required bool targetExists,
  }) {
    if (!isHeld) return;
    _lastPoint = point;
    // Posting can fail under UIPI or if the target's message queue rejects
    // it. Only clear the hold if the post succeeds or the HWND is gone.
    if (targetExists) {
      postUp(_handle, _buttons, point);
    }
    _clear();
  }

  void cancel(
    void Function(int handle, int buttons, DesktopPoint at) postUp, {
    required bool targetExists,
  }) {
    if (!isHeld) return;
    final point = _lastPoint;
    if (point == null) {
      _clear();
      return;
    }
    release(point, postUp, targetExists: targetExists);
  }

  void _clear() {
    _handle = 0;
    _buttons = 0;
    _lastPoint = null;
  }
}

class Win32MessageMouse {
  Win32MessageMouse(this.api) {
    if (!Platform.isWindows) {
      throw UnsupportedError('Message mouse requires Windows');
    }
    final user32 = DynamicLibrary.open('user32.dll');
    _windowFromPoint = user32.lookupFunction<_WindowFromPointNative,
        int Function(WinPoint)>('WindowFromPoint');
    _screenToClient = user32.lookupFunction<_ScreenToClientNative,
        int Function(int, Pointer<WinPoint>)>('ScreenToClient');
    _postMessage = user32.lookupFunction<_PostMessageNative,
        int Function(int, int, int, int)>('PostMessageW');
    _isWindow = user32.lookupFunction<_IsWindowNative,
        int Function(int)>('IsWindow');
  }

  final Win32Api api;
  late final int Function(WinPoint) _windowFromPoint;
  late final int Function(int, Pointer<WinPoint>) _screenToClient;
  late final int Function(int, int, int, int) _postMessage;
  late final int Function(int) _isWindow;

  final VirtualMouseHoldState _hold = VirtualMouseHoldState();

  bool get isHeld => _hold.isHeld;

  static const _wmMove = 0x0200;
  static const _wmWheel = 0x020a;
  static const _wmLeftDown = 0x0201;
  static const _wmLeftUp = 0x0202;
  static const _wmRightDown = 0x0204;
  static const _wmRightUp = 0x0205;
  static const _wmMiddleDown = 0x0207;
  static const _wmMiddleUp = 0x0208;

  static int flags(int buttons) {
    if ((buttons & 2) != 0) return 0x0002; // MK_RBUTTON
    if ((buttons & 4) != 0) return 0x0010; // MK_MBUTTON
    return 0x0001; // MK_LBUTTON
  }

  static int downMessage(int buttons) {
    if ((buttons & 2) != 0) return _wmRightDown;
    if ((buttons & 4) != 0) return _wmMiddleDown;
    return _wmLeftDown;
  }

  static int upMessage(int buttons) {
    if ((buttons & 2) != 0) return _wmRightUp;
    if ((buttons & 4) != 0) return _wmMiddleUp;
    return _wmLeftUp;
  }

  /// Convert signed client coordinates into Win32 MAKELPARAM x/y.
  static int coordinateParam(int x, int y) =>
      ((y & 0xffff) << 16) | (x & 0xffff);

  int _targetAt(DesktopPoint p) {
    final native = calloc<WinPoint>();
    final pid = calloc<Uint32>();
    try {
      native.ref.x = p.x;
      native.ref.y = p.y;
      final hwnd = _windowFromPoint(native.ref);
      if (hwnd == 0 || _isWindow(hwnd) == 0) {
        throw StateError('No app window at virtual target');
      }
      api.getWindowThreadProcessId(hwnd, pid);
      if (pid.value == 0 || pid.value == api.getCurrentProcessId()) {
        throw StateError('Cannot send virtual mouse into the controller');
      }
      return hwnd;
    } finally {
      calloc.free(native);
      calloc.free(pid);
    }
  }

  int _lparam(int hwnd, DesktopPoint p) {
    final point = calloc<WinPoint>();
    try {
      point.ref.x = p.x;
      point.ref.y = p.y;
      if (_screenToClient(hwnd, point) == 0) {
        throw StateError('ScreenToClient failed');
      }
      final x = point.ref.x;
      final y = point.ref.y;
      if (x < -32768 || x > 32767 || y < -32768 || y > 32767) {
        throw StateError('Virtual pointer outside Win32 mouse message range');
      }
      return coordinateParam(x, y);
    } finally {
      calloc.free(point);
    }
  }

  void _post(int hwnd, int message, int flags, DesktopPoint p) {
    if (_isWindow(hwnd) == 0) {
      throw StateError('Virtual target window closed');
    }
    final lp = _lparam(hwnd, p);
    if (_postMessage(hwnd, message, flags, lp) == 0) {
      throw StateError('Virtual mouse message rejected: ${api.getLastError()}');
    }
  }

  void begin(DesktopPoint point, int buttons) {
    cancel();
    final hwnd = _targetAt(point);
    _post(hwnd, downMessage(buttons), flags(buttons), point);
    _hold.begin(hwnd, buttons, point);
  }

  void move(DesktopPoint point) {
    if (!isHeld) return;
    _post(_hold.handle, _wmMove, flags(_hold.buttons), point);
    _hold.move(point);
  }

  void end(DesktopPoint point) {
    if (!isHeld) return;
    _hold.release(
      point,
      (hwnd, buttons, at) => _post(hwnd, upMessage(buttons), 0, at),
      targetExists: _isWindow(_hold.handle) != 0,
    );
  }

  void wheel(DesktopPoint point, double deltaY) {
    if (deltaY == 0) return;
    final hwnd = _targetAt(point);
    final wheelDelta = deltaY > 0 ? -120 : 120;
    final wheelWparam = (wheelDelta & 0xffff) << 16;
    // WM_MOUSEWHEEL uses SCREEN coordinates in lParam, unlike click messages.
    if (_postMessage(hwnd, _wmWheel, wheelWparam,
        coordinateParam(point.x, point.y)) == 0) {
      throw StateError('Virtual wheel message rejected: ${api.getLastError()}');
    }
  }

  void cancel() {
    if (!isHeld) return;
    _hold.cancel(
      (hwnd, buttons, at) => _post(hwnd, upMessage(buttons), 0, at),
      targetExists: _isWindow(_hold.handle) != 0,
    );
  }
}
