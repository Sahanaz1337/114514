// Pure Dart backpressure state for the interactive Flutter child window.
//
// A native capture isolate must not generate BGRA frames faster than the child
// can request them. Keeps a single in-flight frame per monitor, with a timeout
// to recover if the child has crashed or the IPC reply was interrupted.
final class ChildFrameGate {
  final _pending = <String, ({int revision, int sentAtMs})>{};

  void hold(String monitorId, int revision, int nowMs) {
    _pending[monitorId] = (revision: revision, sentAtMs: nowMs);
  }

  bool delivered(String monitorId, int revision) {
    final state = _pending[monitorId];
    if (state == null || state.revision != revision) return false;
    _pending.remove(monitorId);
    return true;
  }

  bool release(String monitorId) => _pending.remove(monitorId) != null;

  List<String> expired(int nowMs, {int afterMilliseconds = 2200}) => [
    for (final entry in _pending.entries)
      if (nowMs - entry.value.sentAtMs >= afterMilliseconds)
        entry.key,
  ];

  int? pendingRevision(String monitorId) => _pending[monitorId]?.revision;

  void clear() => _pending.clear();
}
