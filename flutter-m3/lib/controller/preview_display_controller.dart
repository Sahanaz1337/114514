import 'dart:ui' as ui;

import '../core/monitor.dart';
import 'display_model.dart';

enum PreviewScenario {
  dual('双扩展屏'),
  single('单屏'),
  disconnected('无显示器'),
  captureFailed('捕获失败');

  const PreviewScenario(this.label);

  final String label;
}

class PreviewDisplayController extends DisplayModel {
  static const _primary = MonitorInfo(
    id: 'DEMO-1',
    left: 0,
    top: 0,
    width: 1920,
    height: 1080,
    primary: true,
  );
  static const _secondary = MonitorInfo(
    id: 'DEMO-2',
    left: 1920,
    top: 0,
    width: 2560,
    height: 1440,
    primary: false,
  );

  static const _third = MonitorInfo(
    id: 'DEMO-3',
    left: -1920,
    top: 0,
    width: 1920,
    height: 1200,
    primary: false,
  );

  PreviewScenario _scenario = PreviewScenario.dual;
  PreviewLayout _layout = PreviewLayout.overview;
  String? _activeMonitorId = _secondary.id;
  bool _forceSafePreview = true;
  bool _recordingMode = false;
  int _fps = 10;
  ui.Image? _sampleFrame;

  PreviewScenario get scenario => _scenario;

  @override
  bool get isPreview => true;

  @override
  List<MonitorInfo> get monitors => switch (_scenario) {
        PreviewScenario.dual => const [_primary, _secondary, _third],
        PreviewScenario.captureFailed => const [_primary, _secondary],
        PreviewScenario.single => const [_primary],
        PreviewScenario.disconnected => const [],
      };

  @override
  String? get activeMonitorId => _activeMonitorId;

  @override
  Set<String> get pausedIds => switch (_scenario) {
        PreviewScenario.disconnected => const {},
        PreviewScenario.single => {_primary.id},
        _ => _forceSafePreview || _recordingMode ? {_primary.id} : const {},
      };

  @override
  String? get startupError => null;

  @override
  bool get recordingMode => _recordingMode;

  @override
  bool get forceSafePreview => _forceSafePreview;

  @override
  int get fps => _fps;

  @override
  PreviewLayout get layout => _layout;

  @override
  ui.Image? frameFor(String id) =>
      monitors.any((monitor) => monitor.id == id) && issueFor(id) == null
          ? _sampleFrame
          : null;

  @override
  String? issueFor(String id) =>
      _scenario == PreviewScenario.captureFailed && id == _secondary.id
          ? '示例：扩展屏画面暂时无法读取'
          : null;

  @override
  Future<void> start() async {
    if (_sampleFrame != null) return;
    const bounds = ui.Rect.fromLTWH(0, 0, 640, 360);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      bounds,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          bounds.topLeft,
          bounds.bottomRight,
          const [ui.Color(0xFF26345D), ui.Color(0xFF225F76)],
        ),
    );
    final picture = recorder.endRecording();
    try {
      _sampleFrame = picture.toImageSync(640, 360);
    } finally {
      picture.dispose();
    }
    notifyListeners();
  }

  void changeScenario(PreviewScenario value) {
    if (_scenario == value) return;
    _scenario = value;
    detectNow();
  }

  @override
  void detectNow() {
    if (!monitors.any((monitor) => monitor.id == _activeMonitorId)) {
      _activeMonitorId = monitors.lastOrNull?.id;
    }
    notifyListeners();
  }

  @override
  void chooseMonitor(String id) {
    if (monitors.any((monitor) => monitor.id == id)) {
      _activeMonitorId = id;
      notifyListeners();
    }
  }

  @override
  void changeLayout(PreviewLayout value) {
    _layout = value;
    notifyListeners();
  }

  @override
  void changeFps(int value) {
    _fps = value.clamp(2, 15);
    notifyListeners();
  }

  @override
  void setRecordingMode(bool value) {
    _recordingMode = value;
    notifyListeners();
  }

  @override
  void setForceSafePreview(bool value) {
    _forceSafePreview = value;
    notifyListeners();
  }

  // The shared preview card handles selection and draws the drag path itself.
  @override
  Future<void> action(List<DesktopPoint> points, int buttons) async {}

  @override
  Future<void> scrollAt(DesktopPoint point, double deltaY) async {}

  @override
  void dispose() {
    _sampleFrame?.dispose();
    super.dispose();
  }
}
