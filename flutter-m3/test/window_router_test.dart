import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/core/monitor.dart';
import 'package:m3_dual_screen/native/window_router.dart';

const primary = MonitorInfo(
  id: 'PRIMARY', left: 0, top: 0, width: 1920, height: 1080,
  primary: true,
);
const secondary = MonitorInfo(
  id: 'HDMI', left: -2560, top: -180, width: 2560, height: 1440,
  primary: false,
);

class FakeWindowBackend implements WindowRouteBackend {
  @override
  int get selfPid => 42;

  int? activeHwnd;
  @override
  int? get foregroundWindow => activeHwnd;

  @override
  void dispose() {
    // No native resources in the fake backend.
  }

  // Includes preexisting minimized/tray programs without visible HWNDs.
  final runningPids = <int>{};
  @override
  Set<int> existingProcessIds() => {
    ...runningPids,
    ...entries.values.map((w) => w.processId),
  };

  final entries = <int, RouteWindow>{};
  final moves = <(int, String)>[];
  bool allowMove = true;

  void add(int hwnd, int pid, DesktopRect rect, {bool eligible = true}) {
    entries[hwnd] = RouteWindow(
      handle: hwnd, processId: pid, bounds: rect, eligible: eligible,
    );
  }

  @override
  List<RouteWindow> windows() => entries.values.toList();

  @override
  bool move(RouteWindow window, MonitorInfo destination) {
    moves.add((window.handle, destination.id));
    if (!allowMove) return false;
    final w = window.bounds.right - window.bounds.left;
    final h = window.bounds.bottom - window.bounds.top;
    final x = destination.left + (destination.width - w) ~/ 2;
    final y = destination.top + (destination.height - h) ~/ 2;
    entries[window.handle] = RouteWindow(
      handle: window.handle,
      processId: window.processId,
      bounds: DesktopRect(x, y, x + w, y + h),
      eligible: window.eligible,
    );
    return true;
  }
}

void main() {
  test('Existing apps and newly launched apps route to HDMI', () {
    final fake = FakeWindowBackend()
      ..add(1, 42, const DesktopRect(100, 100, 880, 700))
      ..add(2, 200, const DesktopRect(200, 200, 900, 800));
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);

    expect(fake.moves, [(2, 'HDMI')]);
    fake.add(3, 300, const DesktopRect(250, 220, 1100, 850));
    router.scan();
    expect(fake.moves, [(2, 'HDMI'), (3, 'HDMI')]);
    expect(
      WindowRouter.containsCenter(fake.entries[3]!.bounds, secondary), isTrue,
    );
    expect(
      WindowRouter.containsCenter(fake.entries[2]!.bounds, secondary), isTrue,
    );
  });

  test('Every own window is pushed back to the primary monitor', () {
    final fake = FakeWindowBackend()
      ..add(10, 42, const DesktopRect(-2400, 0, -1600, 600));
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);

    expect(fake.moves, [(10, 'PRIMARY')]);
    fake.add(11, 42, const DesktopRect(-2100, -80, -1200, 520));
    router.scan();
    expect(fake.moves, [(10, 'PRIMARY'), (11, 'PRIMARY')]);
    expect(WindowRouter.withinPrimary(fake.entries[11]!.bounds, primary),
        isTrue);
  });

  test('Minimized/tool/dialog windows are ignored via eligibility filter', () {
    final fake = FakeWindowBackend();
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);

    fake.add(21, 210, const DesktopRect(50, 60, 700, 500),
        eligible: false);
    fake.add(22, 220, const DesktopRect(-2500, -100, -1900, 500));
    router.scan();
    expect(fake.moves, isEmpty);
  });

  test('With one monitor, no foreign window is relocated', () {
    final fake = FakeWindowBackend();
    var screens = [primary];
    final router = WindowRouter(fake, () => screens)..start();
    addTearDown(router.dispose);
    fake.add(31, 300, const DesktopRect(50, 50, 600, 500));
    router.scan();
    expect(fake.moves, isEmpty);

    screens = [primary, secondary];
    router.scan();
    expect(fake.moves, [(31, 'HDMI')]);
  });

  test('A rejected external move is attempted only once'), () {
    final fake = FakeWindowBackend()..allowMove = false;
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    fake.add(32, 300, const DesktopRect(20, 40, 800, 500));
    for (var i = 0; i < 6; i++) {
      router.scan();
    }
    expect(fake.moves, [(32, 'HDMI')]);
  });

  test('Containment permits native maximized window borders only', () {
    expect(
      WindowRouter.withinPrimary(
        const DesktopRect(-8, -8, 1928, 1088), primary, margin: 12,
      ), isTrue,
    );
    expect(
      WindowRouter.withinPrimary(
        const DesktopRect(900, 100, 2100, 900), primary, margin: 12,
      ), isFalse,
    );
  });
  test('Already-open singleton MobaXterm routes without activation', () {
    final fake = FakeWindowBackend()
      ..add(1, 42, const DesktopRect(50, 50, 850, 650))
      ..add(99, 420, const DesktopRect(120, 120, 1120, 850))
      ..activeHwnd = 1;
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);

    expect(fake.moves, [(99, 'HDMI')]); // Startup routes existing apps.
    fake.activeHwnd = 99;
    router.scan();
    // No repeated moves after the application reached the target screen.
    expect(fake.moves, [(99, 'HDMI')]);
  });

  test('Move up to three ordinary windows per scan without UI polling', () {
    final fake = FakeWindowBackend();
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    fake.add(81, 500, const DesktopRect(50, 60, 720, 530));
    fake.add(82, 600, const DesktopRect(70, 80, 750, 540));
    router.scan();
    expect(fake.moves.length, 2);
    router.scan();
    expect(fake.moves.length, 2);
    expect(fake.moves.map((m) => m.$1).toSet(), {81, 82});
  });

  test('Existing application backlog drains in bounded batches', () {
    final fake = FakeWindowBackend();
    for (var i = 0; i < 7; i++) {
      fake.add(300 + i, 500 + i, DesktopRect(50 + i, 60, 700, 500));
    }
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    expect(fake.moves.length, 3);
    router.scan();
    expect(fake.moves.length, 6);
    router.scan();
    expect(fake.moves.length, 7);
  });

  test('A user moving a window back before the next scan is respected', () {
    final fake = FakeWindowBackend()
      ..add(20, 222, const DesktopRect(100, 100, 800, 600));
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    expect(fake.moves, [(20, 'HDMI')]);
    // User instantly moves it back before the router observes the extension.
    fake.add(20, 222, const DesktopRect(400, 200, 1100, 700));
    for (var i = 0; i < 6; i++) {
      router.scan();
    }
    expect(fake.moves, [(20, 'HDMI')]);
  });

  test('Re-showing an older HWND never re-routes it after manual move', () {
    final fake = FakeWindowBackend()
      ..add(10, 42, const DesktopRect(80, 80, 900, 680))
      ..add(20, 200, const DesktopRect(90, 90, 880, 690));
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    expect(fake.moves, [(20, 'HDMI')]);
    router.scan(); // Confirm placement and persist the handled identity.
    fake.add(20, 200, const DesktopRect(200, 200, 880, 780));
    router.scan();
    expect(fake.moves, [(20, 'HDMI')]);
  });

  test('Old hidden tray process stays in place when first recalled', () {
    final fake = FakeWindowBackend()..runningPids.add(777);
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    fake.add(20, 777, const DesktopRect(100, 100, 900, 700));
    router.scan();
    expect(fake.moves, isEmpty);
  });

  test('New process moves once; re-created HWND is not a new launch', () {
    final fake = FakeWindowBackend();
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    fake.add(20, 888, const DesktopRect(100, 100, 900, 700));
    router.scan();
    expect(fake.moves, [(20, 'HDMI')]);
    fake.entries.remove(20);
    fake.add(30, 888, const DesktopRect(200, 200, 1000, 800));
    router.scan();
    expect(fake.moves, [(20, 'HDMI')]);
  });

  test('resuming router does not relocate existing foreground windows', () {
    final fake = FakeWindowBackend()
      ..add(10, 42, const DesktopRect(50, 50, 800, 600))
      ..add(55, 900, const DesktopRect(200, 200, 900, 650));
    final router = WindowRouter(fake, () => [primary, secondary])
      ..start(routeExisting: false);
    addTearDown(router.dispose);
    expect(fake.moves, isEmpty);
    router.scan();
    expect(fake.moves, isEmpty);

    // A genuinely fresh PID is still relocated once.
    fake.add(65, 901, const DesktopRect(300, 300, 1000, 700));
    router.scan();
    expect(fake.moves, [(65, 'HDMI')]);
  });

  test('Failed own-window moves are retried with a bounded backoff', () {
    final fake = FakeWindowBackend()
      ..allowMove = false
      ..add(42, 42, const DesktopRect(-2000, 0, -1000, 700));
    final router = WindowRouter(fake, () => [primary, secondary])..start();
    addTearDown(router.dispose);
    expect(fake.moves, [(42, 'PRIMARY')]);
    router.scan(); // Tick 2
    router.scan(); // Tick 3
    expect(fake.moves.length, 1);
    router.scan(); // Tick 4: retry
    expect(fake.moves, [(42, 'PRIMARY'), (42, 'PRIMARY')]);
  });

}
