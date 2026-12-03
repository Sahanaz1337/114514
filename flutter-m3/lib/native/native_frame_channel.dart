// Rust-backed named shared-memory BGRA transfer.
// Main capture isolate publishes directly from native GDI/DXGI pixels.
// The independent Flutter child engine reads the latest image from a local
// Windows file mapping instead of receiving multi-megabyte MethodChannel data.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _NewNative = Pointer<Void> Function(Pointer<Uint16>, Uint32);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _WriteNative = Uint64 Function(Pointer<Void>, Pointer<Uint8>, Uint32, Uint32);
typedef _ReadNative = Int32 Function(
  Pointer<Void>, Pointer<Uint8>, Uint32,
  Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint64>,
);
typedef _MaxNative = Uint32 Function();
typedef _VersionNative = Uint32 Function();

class _Bindings {
  _Bindings(DynamicLibrary dll)
      : newWriter = dll.lookupFunction<_NewNative,
            Pointer<Void> Function(Pointer<Uint16>, int)>('sp_frame_writer_new'),
        newReader = dll.lookupFunction<_NewNative,
            Pointer<Void> Function(Pointer<Uint16>, int)>('sp_frame_reader_new'),
        write = dll.lookupFunction<_WriteNative,
            int Function(Pointer<Void>, Pointer<Uint8>, int, int)>(
          'sp_frame_write'),
        read = dll.lookupFunction<_ReadNative,
            int Function(
              Pointer<Void>, Pointer<Uint8>, int,
              Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint64>,
            )>('sp_frame_read'),
        free = dll.lookupFunction<_FreeNative,
            void Function(Pointer<Void>)>('sp_frame_free'),
        maxBytes = dll.lookupFunction<_MaxNative, int Function()>(
          'sp_frame_max_bytes');

  final Pointer<Void> Function(Pointer<Uint16>, int) newWriter;
  final Pointer<Void> Function(Pointer<Uint16>, int) newReader;
  final int Function(Pointer<Void>, Pointer<Uint8>, int, int) write;
  final int Function(
    Pointer<Void>, Pointer<Uint8>, int,
    Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint64>,
  ) read;
  final void Function(Pointer<Void>) free;
  final int Function() maxBytes;

  static _Bindings? _loaded;
  static bool _attempted = false;

  static _Bindings? tryLoad() {
    if (!Platform.isWindows) return null;
    if (_attempted) return _loaded;
    _attempted = true;
    try {
      final directory = File(Platform.resolvedExecutable).parent.path;
      final native = DynamicLibrary.open('$directory\\spanpilot_core.dll');
      final version = native.lookupFunction<_VersionNative,
          int Function()>('sp_core_version');
      if (version() != 1) return null;
      final bindings = _Bindings(native);
      if (bindings.maxBytes() != 1920 * 1080 * 4) return null;
      _loaded = bindings;
      return bindings;
    } catch (_) {
      return null;
    }
  }
}

/// The native mapping name itself is never logged or sent outside local IPC.
class NativeFrameChannel {
  NativeFrameChannel._(this.name, this._binding, this._handle);
  final String name;
  final _Bindings _binding;
  Pointer<Void> _handle;

  static Pointer<Void> _create(
    String name,
    Pointer<Void> Function(Pointer<Uint16>, int) call,
  ) {
    final pointer = name.toNativeUtf16();
    try {
      return call(pointer.cast<Uint16>(), name.codeUnits.length);
    } finally {
      calloc.free(pointer);
    }
  }

  static NativeFrameChannel? createWriter(String name) {
    final binding = _Bindings.tryLoad();
    if (binding == null) return null;
    final handle = _create(name, binding.newWriter);
    return handle == nullptr ? null : NativeFrameChannel._(name, binding, handle);
  }

  static NativeFrameChannel? openReader(String name) {
    final binding = _Bindings.tryLoad();
    if (binding == null) return null;
    final handle = _create(name, binding.newReader);
    return handle == nullptr ? null : NativeFrameChannel._(name, binding, handle);
  }

  int publish(Pointer<Uint8> pixels, int width, int height) {
    if (_handle == nullptr) throw StateError('Closed native frame channel');
    // Rust validates dimensions and enforces the fixed 1080p BGRA limit.
    return _binding.write(_handle, pixels, width, height);
  }

  void dispose() {
    if (_handle == nullptr) return;
    final old = _handle;
    _handle = nullptr;
    _binding.free(old);
  }
}

typedef NativeFrame = ({
  int sequence,
  int width,
  int height,
  Uint8List pixels,
});

/// This reader is owned by the independent Flutter child engine.
class NativeFrameReader {
  NativeFrameReader._(this._channel, this._binding)
      : _buffer = calloc<Uint8>(1920 * 1080 * 4),
        _width = calloc<Uint32>(),
        _height = calloc<Uint32>(),
        _sequence = calloc<Uint64>();

  final NativeFrameChannel _channel;
  final _Bindings _binding;
  final Pointer<Uint8> _buffer;
  final Pointer<Uint32> _width;
  final Pointer<Uint32> _height;
  final Pointer<Uint64> _sequence;
  bool _disposed = false;

  static NativeFrameReader? tryOpen(String name) {
    final channel = NativeFrameChannel.openReader(name);
    if (channel == null) return null;
    return NativeFrameReader._(channel, channel._binding);
  }

  String get name => _channel.name;

  NativeFrame? read() {
    if (_disposed) throw StateError('Native frame reader closed');
    final count = _binding.read(
      _channel._handle,
      _buffer,
      1920 * 1080 * 4,
      _width, _height, _sequence,
    );
    if (count == 0) return null;
    if (count < 0 || count > 1920 * 1080 * 4 ||
        count != _width.value * _height.value * 4) {
      throw StateError('Native BGRA read failed: $count');
    }
    // Snapshot: the Rust producer may overwrite shared mapping immediately
    // afterwards. UI decode must never hold a mutable view into that mapping.
    return (
      sequence: _sequence.value,
      width: _width.value,
      height: _height.value,
      pixels: Uint8List.fromList(_buffer.asTypedList(count)),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.dispose();
    calloc.free(_buffer);
    calloc.free(_width);
    calloc.free(_height);
    calloc.free(_sequence);
  }
}
