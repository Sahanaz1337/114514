import 'dart:ffi';
import 'dart:typed_data';

/// Shared interface for the optional Rust DXGI and built-in GDI backends.
/// A null frame means there was no new desktop image, not a capture failure.
abstract class CaptureSource {
  int get width;
  int get height;
  // After capture(), this is a borrowed BGRA pointer valid until the next
  // capture or dispose. Rust uses it synchronously without a Dart heap copy.
  Pointer<Uint8> get nativePixels;
  Uint8List? capture({bool copyPixels = true});
  void dispose();
}
