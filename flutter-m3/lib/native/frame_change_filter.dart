import 'dart:typed_data';

/// Suppress redundant full-size frame transfers while keeping a bounded
/// periodic refresh for tiny changes that a sampling grid may miss.
///
/// The capture isolate owns this filter. No Flutter or Win32 API calls.
class FrameChangeFilter {
  FrameChangeFilter({
    this.maxQuietMilliseconds = 500,
    this.sampleStepBytes = 32,
  }) : assert(maxQuietMilliseconds > 0),
       assert(sampleStepBytes > 0);

  final int maxQuietMilliseconds;
  final int sampleStepBytes;
  final Map<String, _Signature> _lastSent = {};

  bool shouldSend(
    String id, Uint8List pixels, int width, int height, int nowMs,
  ) {
    if (width <= 0 || height <= 0 ||
        pixels.lengthInBytes != width * height * 4) {
      return false;
    }
    final fingerprint = _fingerprint(pixels);
    final last = _lastSent[id];
    final changed = last == null ||
        last.width != width ||
        last.height != height ||
        last.fingerprint != fingerprint ||
        nowMs < last.sentMs ||
        nowMs - last.sentMs >= maxQuietMilliseconds;
    if (changed) {
      _lastSent[id] = _Signature(width, height, fingerprint, nowMs);
    }
    return changed;
  }

  void forget(String id) {
    _lastSent.remove(id);
  }

  void clear() => _lastSent.clear();

  int _fingerprint(Uint8List data) {
    // A sparse bounded-cost hash; a forced refresh prevents permanent misses
    // from changes affecting only unsampled bytes (such as thin cursor edges).
    var h = 0x811c9dc5;
    final length = data.lengthInBytes;
    for (var i = 0; i < length; i += sampleStepBytes) {
      h = ((h ^ data[i]) * 0x01000193) & 0xffffffff;
    }
    h = ((h ^ data[length - 1]) * 0x01000193) & 0xffffffff;
    return h;
  }
}

class _Signature {
  const _Signature(this.width, this.height, this.fingerprint, this.sentMs);

  final int width;
  final int height;
  final int fingerprint;
  final int sentMs;
}
