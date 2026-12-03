// SpanPilot's std-only Rust Win32 backend: process creation timestamps are
// authoritative. Previous Dart EnumWindows window-appearance heuristics are
// intentionally NOT used as a fallback because they moved old windows.
//
// Loaded and polled only inside the dedicated routing isolate.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../core/monitor.dart';

final class _NativeStats extends Struct {
  @Uint32()
  external int oldSkipped;
  @Uint32()
  external int newMoved;
  @Uint32()
  external int ownRecovered;
  @Uint32()
  external int unqueryable;
}

typedef NativeRouterStats = ({
  int oldSkipped,
  int newMoved,
  int ownRecovered,
  int unqueryable,
});

typedef _RouterNewNative = Pointer<Void> Function();
typedef _RouterFreeNative = Void Function(Pointer<Void>);
typedef _RouterPollNative = Int32 Function(
  Pointer<Void>, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32,
);
typedef _RouterStatsNative = Int32 Function(
  Pointer<Void>, Pointer<_NativeStats>,
);
typedef _VersionNative = Uint32 Function();

class NativeWindowRouter {
  NativeWindowRouter._(
    this._router,
    this._poll,
    this._free,
    this._stats,
  );

  Pointer<Void> _router;
  final int Function(
    Pointer<Void>, int, int, int, int, int, int, int, int,
  ) _poll;
  final void Function(Pointer<Void>) _free;
  final int Function(Pointer<Void>, Pointer<_NativeStats>) _stats;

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
      final stats = native.lookupFunction<_RouterStatsNative,
          int Function(Pointer<Void>, Pointer<_NativeStats>)>(
        'sp_router_stats',
      );
      final handle = create();
      if (handle == nullptr) return null;
      return NativeWindowRouter._(handle, poll, free, stats);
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

  NativeRouterStats? stats() {
    if (_router == nullptr) return null;
    final native = calloc<_NativeStats>();
    try {
      if (_stats(_router, native) != 0) return null;
      return (
        oldSkipped: native.ref.oldSkipped,
        newMoved: native.ref.newMoved,
        ownRecovered: native.ref.ownRecovered,
        unqueryable: native.ref.unqueryable,
      );
    } finally {
      calloc.free(native);
    }
  }

  void dispose() {
    final handle = _router;
    _router = nullptr;
    if (handle != nullptr) {
      _free(handle);
    }
  }
}
