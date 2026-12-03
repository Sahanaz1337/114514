// SpanPilot's std-only Rust Win32 backend: process creation timestamps are
// authoritative. Previous Dart EnumWindows window-appearance heuristics are
// intentionally NOT used as a fallback because they moved old windows.
//
// Loaded and polled only inside the dedicated routing isolate.
import 'dart:ffi';
import 'dart:io';

import '../core/monitor.dart';

typedef _RouterNewNative = Pointer<Void> Function();
typedef _RouterFreeNative = Void Function(Pointer<Void>);
typedef _RouterPollNative = Int32 Function(
  Pointer<Void>, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32,
);
typedef _VersionNative = Uint32 Function();

class NativeWindowRouter {
  NativeWindowRouter._(
    this._router,
    this._poll,
    this._free,
  );

  Pointer<Void> _router;
  final int Function(
    Pointer<Void>, int, int, int, int, int, int, int, int,
  ) _poll;
  final void Function(Pointer<Void>) _free;

  static NativeWindowRouter? tryOpen() {
    if (!Platform.isWindows) return null;
    try {
      final folder = File(Platform.resolvedExecutable).parent.path;
      final native = DynamicLibrary.open('$folder\\spanpilot_core.dll');
      final version =
          native.lookupFunction<_VersionNative, int Function()>(
        'sp_core_version',
      );
      if (version() != 1) return null;
      final create = native.lookupFunction<_RouterNewNative,
          Pointer<Void> Function()>('sp_router_new');
      final poll = native.lookupFunction<_RouterPollNative,
          int Function(
            Pointer<Void>, int, int, int, int, int, int, int, int,
          )>('sp_router_poll');
      final free = native.lookupFunction<_RouterFreeNative,
          void Function(Pointer<Void>)>('sp_router_free');
      final handle = create();
      if (handle == nullptr) return null;
      return NativeWindowRouter._(handle, poll, free);
    } catch (_) {
      // Fail CLOSED for routing. Never silently resume the broken Dart
      // baseline logic that automatically stole old applications.
      return null;
    }
  }

  int poll(MonitorInfo primary, MonitorInfo extension) {
    final handle = _router;
    if (handle == nullptr) {
      throw StateError('Rust routing backend was disposed');
    }
    final result = _poll(
      handle,
      primary.left, primary.top, primary.width, primary.height,
      extension.left, extension.top, extension.width, extension.height,
    );
    if (result < 0) {
      throw StateError('Rust window router returned code $result');
    }
    return result;
  }

  void dispose() {
    final handle = _router;
    _router = nullptr;
    if (handle != nullptr) {
      _free(handle);
    }
  }
}
