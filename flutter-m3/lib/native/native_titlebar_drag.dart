// Rust user-mode titlebar drag. Does not move the OS hardware pointer.
// It moves NORMAL top-level Windows HWND positions via SetWindowPos when
// WM_NCHITTEST confirms HTCAPTION at the preview's virtual target.
import 'dart:ffi';
import 'dart:io';

import '../core/monitor.dart';

typedef _New = Pointer<Void> Function();
typedef _Begin = Int32 Function(Pointer<Void>, Int32, Int32);
typedef _Move = Int32 Function(Pointer<Void>, Int32, Int32);
typedef _End = Void Function(Pointer<Void>);
typedef _Version = Uint32 Function();

class NativeTitlebarDrag {
  NativeTitlebarDrag._(this._handle, this._begin, this._move, this._end, this._free);
  Pointer<Void> _handle;
  final int Function(Pointer<Void>, int, int) _begin;
  final int Function(Pointer<Void>, int, int) _move;
  final void Function(Pointer<Void>) _end;
  final void Function(Pointer<Void>) _free;

  static NativeTitlebarDrag? tryOpen() {
    if (!Platform.isWindows) return null;
    try {
      final directory = File(Platform.resolvedExecutable).parent.path;
      final lib = DynamicLibrary.open('$directory\\spanpilot_core.dll');
      final version = lib.lookupFunction<_Version, int Function()>('sp_core_version');
      if (version() != 1) return null;
      final create = lib.lookupFunction<_New, Pointer<Void> Function()>('sp_drag_new');
      final begin = lib.lookupFunction<_Begin,
          int Function(Pointer<Void>, int, int)>('sp_drag_begin');
      final move = lib.lookupFunction<_Move,
          int Function(Pointer<Void>, int, int)>('sp_drag_move');
      final end = lib.lookupFunction<_End,
          void Function(Pointer<Void>)>('sp_drag_end');
      final free = lib.lookupFunction<_End,
          void Function(Pointer<Void>)>('sp_drag_free');
      final handle = create();
      if (handle == nullptr) return null;
      return NativeTitlebarDrag._(handle, begin, move, end, free);
    } catch (_) {
      return null;
    }
  }

  bool begin(DesktopPoint point) {
    if (_handle == nullptr) return false;
    return _begin(_handle, point.x, point.y) == 1;
  }

  void move(DesktopPoint point) {
    if (_handle != nullptr) {
      final status = _move(_handle, point.x, point.y);
      if (status < 0) throw StateError('Native window drag failed: $status');
    }
  }

  void end() {
    if (_handle != nullptr) _end(_handle);
  }

  void dispose() {
    if (_handle == nullptr) return;
    final handle = _handle;
    _handle = nullptr;
    _free(handle);
  }
}
