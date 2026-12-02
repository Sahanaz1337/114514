// Win32 user-mode window routing. No global hooks, DLL injection, drivers,
// registry edits, or Windows display-mode changes are required.
//
// Rules:
//   * Existing ordinary app windows are moved on startup (including MobaXterm).
//   * Newly opened ordinary app windows are also routed to the extension.
//   * Every window of this process is kept within the PRIMARY monitor.
// This is best effort: other programs may reject cross-process positioning.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';

import '../core/monitor.dart';
import 'win32_api.dart';

class RouteWindow {
  const RouteWindow({
    required this.handle,
    required this.processId,
    required this.bounds,
    required this.eligible,
  });

  final int handle;
  final int processId;
  final DesktopRect bounds;
  final bool eligible;
}

abstract class WindowRouteBackend {
  int get selfPid;
  List<RouteWindow> windows();
  bool move(RouteWindow window, MonitorInfo destination);
  int? get foregroundWindow => null;
  // PIDs already running when the controller launches, including minimized
  // applications whose top-level HWND is currently invisible.
  Set<int> existingProcessIds() => {for (final w in windows()) w.processId};
  void dispose() {}
}

class WindowRouter {
  WindowRouter(this.backend, this.monitors);

  final WindowRouteBackend backend;
  final List<MonitorInfo> Function() monitors;
  // Stable (PID, HWND) histories survive minimize/restore and manual moves.
  final _completed = <(int, int)>{};
  final _attempts = <(int, int), int>{};
  final _routableHandles = <int>{};
  final _seenProcessIds = <int>{};
  final _lastOwnMoveTick = <int, int>{};
  Timer? _timer;
  int _tick = 0;
  bool _initialized = false;
  bool _running = false;

  static const _primaryMargin = 12;

  /// Move ordinary windows that were already visible ONCE at startup.
  /// After that, re-showing/recreating a window of a preexisting process must
  /// not be interpreted as a newly started application.
  void start() {
    if (_timer != null) return;
    final initiallyVisible = backend.windows();
    _routableHandles.addAll(initiallyVisible.map((w) => w.handle));
    _seenProcessIds.addAll(backend.existingProcessIds());
    _seenProcessIds.addAll(initiallyVisible.map((w) => w.processId));
    _initialized = true;
    scan();
    // Drain the initial window backlog rapidly, without blocking Flutter UI.
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) => scan());
  }

  void scan() {
    if (!_initialized || _running) return;
    _running = true;
    try {
      final displays = monitors();
      final primary = displays.where((m) => m.primary).firstOrNull;
      if (primary == null) return;
      final extension = displays.where((m) => !m.primary).firstOrNull;
      _tick++;
      final windows = backend.windows();
      // Classify new applications by PID rather than by HWND. Existing tray
      // programs can recreate their visible window without launching anew.
      final newProcesses = <int>{};
      for (final w in windows) {
        if (_seenProcessIds.add(w.processId)) {
          newProcesses.add(w.processId);
        }
      }
      _routableHandles.addAll(
        windows.where((w) => newProcesses.contains(w.processId))
            .map((w) => w.handle),
      );
      final current = windows.map((w) => w.handle).toSet();
      _lastOwnMoveTick.removeWhere((hwnd, _) => !current.contains(hwnd));

      var foreignMovesThisScan = 0;
      for (final window in windows) {
        if (window.processId == backend.selfPid) {
          // Our Flutter host and every plugin-created child are ONLY on main.
          if (!withinPrimary(window.bounds, primary,
              margin: _primaryMargin)) {
            final last = _lastOwnMoveTick[window.handle] ?? -999;
            if (_tick - last >= 3) {
              _lastOwnMoveTick[window.handle] = _tick;
              backend.move(window, primary);
            }
          }
          continue;
        }
        final identity = (window.processId, window.handle);
        if (extension == null ||
            _completed.contains(identity) ||
            !window.eligible ||
            foreignMovesThisScan >= 3) {
          continue;
        }
        // Only windows present when that process was first observed may be
        // routed automatically. Recalling a later HWND is not a fresh launch.
        if (!_routableHandles.contains(window.handle)) {
          continue;
        }
        // A new program which already opened on the extension is left alone.
        if (containsCenter(window.bounds, extension)) {
          _completed.add(identity);
          continue;
        }
        final tried = _attempts[identity] ?? 0;
        if (tried >= 3) {
          // Don't continually fight the target application's own placement.
          _completed.add(identity);
          continue;
        }
        _attempts[identity] = tried + 1;
        // A queued SetWindowPos is not proof that the target actually moved;
        // verify destination on the next scan before marking complete.
        foreignMovesThisScan++;
        backend.move(window, extension);
      }
    } catch (_) {
      // Window lifecycle races or a higher-privilege application must not
      // crash or black-screen the Flutter host.
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _initialized = false;
    _attempts.clear();
    _completed.clear();
    _routableHandles.clear();
    _seenProcessIds.clear();
    _lastOwnMoveTick.clear();
    backend.dispose();
  }

  static bool containsCenter(DesktopRect r, MonitorInfo m) {
    return m.contains((r.left + r.right) ~/ 2, (r.top + r.bottom) ~/ 2);
  }

  static bool withinPrimary(DesktopRect r, MonitorInfo primary,
      {int margin = 0}) =>
      r.left >= primary.left - margin &&
      r.top >= primary.top - margin &&
      r.right <= primary.right + margin &&
      r.bottom <= primary.bottom + margin;
}

typedef _EnumWinCallback = Int32 Function(IntPtr, IntPtr);
typedef _EnumWindowsNative = Int32 Function(
    Pointer<NativeFunction<_EnumWinCallback>>, IntPtr);
typedef _GetWindowPidNative = Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _IsVisibleNative = Int32 Function(IntPtr);
typedef _GetWindowNative = IntPtr Function(IntPtr, Uint32);
typedef _GetWindowLongPtrNative = IntPtr Function(IntPtr, Int32);
typedef _GetWindowTextLengthNative = Int32 Function(IntPtr);
typedef _GetClassNameNative = Int32 Function(IntPtr, Pointer<Uint16>, Int32);
typedef _IsIconicNative = Int32 Function(IntPtr);
typedef _IsZoomedNative = Int32 Function(IntPtr);
typedef _ShowWindowAsyncNative = Int32 Function(IntPtr, Int32);
typedef _GetForegroundWindowNative = IntPtr Function();
typedef _SetWindowPosNative = Int32 Function(
    IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32);
typedef _GetCurrentPidNative = Uint32 Function();
typedef _EnumProcessesNative = Int32 Function(
    Pointer<Uint32>, Uint32, Pointer<Uint32>);

class Win32WindowRouteBackend implements WindowRouteBackend {
  Win32WindowRouteBackend(this.api) {
    if (!Platform.isWindows) throw UnsupportedError('Windows only');
    final user = DynamicLibrary.open('user32.dll');
    final kernel = DynamicLibrary.open('kernel32.dll');
    _enumerate = user.lookupFunction<_EnumWindowsNative,
        int Function(Pointer<NativeFunction<_EnumWinCallback>>, int)>(
        'EnumWindows');
    _getPid = user.lookupFunction<_GetWindowPidNative,
        int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
    _isVisible = user.lookupFunction<_IsVisibleNative,
        int Function(int)>('IsWindowVisible');
    _getWindow = user.lookupFunction<_GetWindowNative,
        int Function(int, int)>('GetWindow');
    _getExStyle = user.lookupFunction<_GetWindowLongPtrNative,
        int Function(int, int)>('GetWindowLongPtrW');
    _titleLength = user.lookupFunction<_GetWindowTextLengthNative,
        int Function(int)>('GetWindowTextLengthW');
    _getClassName = user.lookupFunction<_GetClassNameNative,
        int Function(int, Pointer<Uint16>, int)>('GetClassNameW');
    _isIconic = user.lookupFunction<_IsIconicNative,
        int Function(int)>('IsIconic');
    _isZoomed = user.lookupFunction<_IsZoomedNative,
        int Function(int)>('IsZoomed');
    _showWindowAsync = user.lookupFunction<_ShowWindowAsyncNative,
        int Function(int, int)>('ShowWindowAsync');
    _getForeground = user.lookupFunction<_GetForegroundWindowNative,
        int Function()>('GetForegroundWindow');
    _setPos = user.lookupFunction<_SetWindowPosNative,
        int Function(int, int, int, int, int, int, int)>('SetWindowPos');
    _currentPid = kernel.lookupFunction<_GetCurrentPidNative,
        int Function()>('GetCurrentProcessId');
    _enumProcesses = kernel.lookupFunction<_EnumProcessesNative,
        int Function(Pointer<Uint32>, int, Pointer<Uint32>)>(
        'K32EnumProcesses');
  }

  final Win32Api api;
  late final int Function(Pointer<NativeFunction<_EnumWinCallback>>, int)
      _enumerate;
  late final int Function(int, Pointer<Uint32>) _getPid;
  late final int Function(int) _isVisible;
  late final int Function(int, int) _getWindow;
  late final int Function(int, int) _getExStyle;
  late final int Function(int) _titleLength;
  late final int Function(int, Pointer<Uint16>, int) _getClassName;
  late final int Function(int) _isIconic;
  late final int Function(int) _isZoomed;
  late final int Function(int, int) _showWindowAsync;
  late final int Function() _getForeground;
  final _pendingMoves = <Timer>{};

  @override
  int? get foregroundWindow {
    final hwnd = _getForeground();
    return hwnd == 0 ? null : hwnd;
  }

  void _schedule(Duration delay, void Function() callback) {
    late final Timer timer;
    timer = Timer(delay, () {
      _pendingMoves.remove(timer);
      try {
        callback();
      } catch (_) {
        // An external app may close while the asynchronous move is pending.
      }
    });
    _pendingMoves.add(timer);
  }

  @override
  void dispose() {
    for (final timer in _pendingMoves) {
      timer.cancel();
    }
    _pendingMoves.clear();
  }
  late final int Function(int, int, int, int, int, int, int) _setPos;
  late final int Function() _currentPid;
  late final int Function(Pointer<Uint32>, int, Pointer<Uint32>) _enumProcesses;

  @override
  Set<int> existingProcessIds() {
    const capacity = 8192;
    final pids = calloc<Uint32>(capacity);
    final needed = calloc<Uint32>();
    try {
      if (_enumProcesses(pids, capacity * sizeOf<Uint32>(), needed) == 0) {
        // This class *implements* WindowRouteBackend; it does not inherit
        // a concrete super method. Fall back to visible-window PID discovery.
        return {for (final window in windows()) window.processId};
      }
      final count = (needed.value ~/ sizeOf<Uint32>()).clamp(0, capacity);
      return {
        for (var i = 0; i < count; i++)
          if (pids[i] != 0) pids[i],
      };
    } finally {
      calloc.free(pids);
      calloc.free(needed);
    }
  }

  static List<int>? _enumerationOutput;
  static int _collect(int hwnd, int userData) {
    _enumerationOutput?.add(hwnd);
    return 1;
  }

  @override
  int get selfPid => _currentPid();

  static const _ignoredClasses = <String>{
    'Progman',
    'WorkerW',
    'Shell_TrayWnd',
    'Shell_SecondaryTrayWnd',
    'DV2ControlHost',
    'NotifyIconOverflowWindow',
    'tooltips_class32',
    '#32768',
    'SysShadow',
  };

  String _className(int hwnd) {
    final chars = calloc<Uint16>(256);
    try {
      final length = _getClassName(hwnd, chars, 256);
      if (length <= 0) return '';
      return String.fromCharCodes(chars.asTypedList(length));
    } finally {
      calloc.free(chars);
    }
  }

  int _processId(int hwnd) {
    final out = calloc<Uint32>();
    try {
      _getPid(hwnd, out);
      return out.value;
    } finally {
      calloc.free(out);
    }
  }

  @override
  List<RouteWindow> windows() {
    final previous = _enumerationOutput;
    final handles = <int>[];
    _enumerationOutput = handles;
    try {
      _enumerate(Pointer.fromFunction<_EnumWinCallback>(_collect, 0), 0);
    } finally {
      _enumerationOutput = previous;
    }

    final result = <RouteWindow>[];
    final ownPid = selfPid;
    final foreground = foregroundWindow;
    for (final hwnd in handles) {
      if (_isVisible(hwnd) == 0) continue;
      final bounds = api.windowBounds(hwnd);
      if (bounds == null) continue;
      final pid = _processId(hwnd);
      if (pid == 0) continue;
      final own = pid == ownPid;
      final w = bounds.right - bounds.left;
      final h = bounds.bottom - bounds.top;
      final eligible = !own &&
          w >= 160 &&
          h >= 100 &&
          _isIconic(hwnd) == 0 &&
          (_getWindow(hwnd, 4) == 0 || hwnd == foreground) &&
          (_getExStyle(hwnd, -20) & 0x08000080) == 0 &&
          _titleLength(hwnd) > 0 &&
          !_ignoredClasses.contains(_className(hwnd));
      result.add(RouteWindow(
          handle: hwnd, processId: pid, bounds: bounds, eligible: eligible));
    }
    return result;
  }

  @override
  bool move(RouteWindow window, MonitorInfo destination) {
    try {
      final current = api.windowBounds(window.handle) ?? window.bounds;
      final maxW = math.max(1, destination.width - 32);
      final maxH = math.max(1, destination.height - 32);
      final width = math.min(math.max(1, current.right - current.left), maxW);
      final height = math.min(math.max(1, current.bottom - current.top), maxH);
      final x = destination.left + (destination.width - width) ~/ 2;
      final y = destination.top + (destination.height - height) ~/ 2;

      // SWP_ASYNCWINDOWPOS: never block Flutter on the target app's UI thread.
      const flags = 0x0004 | 0x0010 | 0x0200 | 0x4000;
      if (_isZoomed(window.handle) != 0) {
        // ShowWindowAsync similarly posts and does not synchronously wait.
        if (_showWindowAsync(window.handle, 9) == 0) return false;
        _schedule(const Duration(milliseconds: 170), () {
          if (_processId(window.handle) != window.processId) return;
          if (_setPos(window.handle, 0, x, y, width, height, flags) == 0) {
            return;
          }
          _schedule(const Duration(milliseconds: 300), () {
            if (_processId(window.handle) == window.processId) {
              _showWindowAsync(window.handle, 3);
            }
          });
        });
        return true;
      }
      return _setPos(window.handle, 0, x, y, width, height, flags) != 0;
    } catch (_) {
      return false;
    }
  }
}
