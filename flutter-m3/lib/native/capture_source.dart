import 'dart:typed_data';

/// Shared interface for the optional Rust DXGI and built-in GDI backends.
/// A null frame means there was no new desktop image, not a capture failure.
abstract class CaptureSource {
  int get width;
  int get height;
  Uint8List? capture({bool copyPixels = true});
  void dispose();
}
