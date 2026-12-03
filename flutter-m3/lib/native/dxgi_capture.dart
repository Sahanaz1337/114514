// Optional Rust DLL backend using Microsoft's DXGI Desktop Duplication.
// The module is loaded from the application's own directory; no driver,
// system service, process injection, or Windows display setting changes.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../core/monitor.dart';
import 'capture_source.dart';

typedef _OpenNative = Pointer<Void> Function(Pointer<Uint16>, Uint32);
typedef _DimensionsNative = Int32 Function(
  Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>);
typedef _NextNative = Int32 Function(
  Pointer<Void>, Pointer<Uint8>, Uint32, Uint32);
typedef _CloseNative = Void Function(Pointer<Void>);
typedef _VersionNative = Uint32 Function();

class _DxgiLibrary {
  _DxgiLibrary(DynamicLibrary native)
      : open = native.lookupFunction<_OpenNative,
            Pointer<Void> Function(Pointer<Uint16>, int)>('ds_dxgi_open'),
        dimensions = native.lookupFunction<_DimensionsNative,
            int Function(Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>)>(
              'ds_dxgi_dimensions'),
        next = native.lookupFunction<_NextNative,
            int Function(Pointer<Void>, Pointer<Uint8>, int, int)>(
              'ds_dxgi_next'),
        close = native.lookupFunction<_CloseNative,
            void Function(Pointer<Void>)>('ds_dxgi_close'),
        version = native.lookupFunction<_VersionNative, int Function()>(
              'ds_dxgi_version');

  final Pointer<Void> Function(Pointer<Uint16>, int) open;
  final int Function(Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>) dimensions;
  final int Function(Pointer<Void>, Pointer<Uint8>, int, int) next;
  final void Function(Pointer<Void>) close;
  final int Function() version;

  static bool _attempted = false;
  static _DxgiLibrary? _cached;

  static _DxgiLibrary? maybeLoad() {
    if (!Platform.isWindows) {
      return null;
    }
    if (_attempted) {
      return _cached;
    }
    _attempted = true;
    try {
      final executableDirectory = File(Platform.resolvedExecutable).parent.path;
      final library = DynamicLibrary.open(
        '$executableDirectory\\dual_screen_dxgi.dll',
      );
      final binding = _DxgiLibrary(library);
      if (binding.version() != 1) {
        return null;
      }
      _cached = binding;
      return binding;
    } catch (_) {
      // A missing DLL, unsupported GPU or missing runtime is not fatal.
      return null;
    }
  }
}

class DxgiCaptureSession implements CaptureSource {
  DxgiCaptureSession._(this._binding, this._handle, this.width, this.height)
      : _capacity = width * height * 4,
        _pixels = calloc<Uint8>(width * height * 4);

  final _DxgiLibrary _binding;
  final Pointer<Void> _handle;
  @override
  final int width;
  @override
  final int height;
  final int _capacity;
  final Pointer<Uint8> _pixels;
  @override
  Pointer<Uint8> get nativePixels => _pixels;
  bool _disposed = false;

  static bool get available => _DxgiLibrary.maybeLoad() != null;

  static DxgiCaptureSession? tryOpen(MonitorInfo monitor) {
    final binding = _DxgiLibrary.maybeLoad();
    if (binding == null) {
      return null;
    }
    final name = monitor.id.toNativeUtf16();
    Pointer<Void> handle = nullptr;
    try {
      // toNativeUtf16 returns Pointer<Utf16>; Rust reads the same UTF-16
      // code units through a Pointer<Uint16> C ABI.
      handle = binding.open(name.cast<Uint16>(), monitor.id.codeUnits.length);
      if (handle == nullptr) {
        return null;
      }
      final w = calloc<Uint32>();
      final h = calloc<Uint32>();
      try {
        if (binding.dimensions(handle, w, h) != 0) {
          return null;
        }
        final width = w.value;
        final height = h.value;
        if (width <= 0 || height <= 0 || width > 4096 || height > 2160 ||
            width * height * 4 > 40 * 1024 * 1024) {
          return null;
        }
        final session = DxgiCaptureSession._(binding, handle, width, height);
        handle = nullptr;
        return session;
      } finally {
        calloc.free(w);
        calloc.free(h);
      }
    } catch (_) {
      return null;
    } finally {
      if (handle != nullptr) {
        binding.close(handle);
      }
      calloc.free(name);
    }
  }

  @override
  Uint8List? capture({bool copyPixels = true}) {
    if (_disposed) {
      throw StateError('DXGI session disposed');
    }
    final result = _binding.next(_handle, _pixels, _capacity, 6);
    if (result == 1) {
      return null; // No fresh desktop frame.
    }
    if (result == 2) {
      throw StateError('DXGI_ACCESS_LOST');
    }
    if (result != 0) {
      throw StateError('DXGI_CAPTURE_ERROR_$result');
    }
    final view = _pixels.asTypedList(_capacity);
    // The caller sends this data to TransferableTypedData immediately and
    // must not retain the native view after the next acquire.
    return copyPixels ? Uint8List.fromList(view) : view;
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _binding.close(_handle);
    calloc.free(_pixels);
  }
}
