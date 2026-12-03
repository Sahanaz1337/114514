import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/native/window_routing_service.dart';

void main() {
  test('isolate monitor snapshots preserve primary and negative coordinates',
      () {
    const monitors = [
      MonitorInfo(
        id: r'\\.\DISPLAY1',
        left: 0,
        top: 0,
        width: 1920,
        height: 1080,
        primary: true,
      ),
      MonitorInfo(
        id: r'\\.\DISPLAY2',
        left: -2560,
        top: -180,
        width: 2560,
        height: 1440,
        primary: false,
      ),
    ];
    final snapshots = WindowRoutingService.monitorSnapshot(monitors);
    expect(snapshots, [
      {
        'id': r'\\.\DISPLAY1',
        'left': 0,
        'top': 0,
        'width': 1920,
        'height': 1080,
        'primary': true,
      },
      {
        'id': r'\\.\DISPLAY2',
        'left': -2560,
        'top': -180,
        'width': 2560,
        'height': 1440,
        'primary': false,
      },
    ]);
  });

  test('snapshot serialization does not mutate the monitor list', () {
    final source = [
      const MonitorInfo(
        id: 'MAIN', left: 0, top: 0,
        width: 1920, height: 1080, primary: true,
      ),
    ];
    final first = WindowRoutingService.monitorSnapshot(source);
    first[0]['id'] = 'CHANGED';
    final second = WindowRoutingService.monitorSnapshot(source);
    expect(second.single['id'], 'MAIN');
  });

  test('disposing a service that was not started is safe', () {
    final service = WindowRoutingService();
    expect(service.isActive, isFalse);
    service.dispose();
    service.dispose();
    expect(service.isActive, isFalse);
  });
}
