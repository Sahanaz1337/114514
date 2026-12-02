import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/monitor.dart';
import '../core/preview_geometry.dart';

class MonitorSurface extends StatefulWidget {
  const MonitorSurface({
    super.key,
    required this.monitor,
    required this.enabled,
    required this.onAction,
    required this.onScroll,
    required this.child,
  });

  final MonitorInfo monitor;
  final bool enabled;
  final void Function(List<DesktopPoint>, int) onAction;
  final void Function(DesktopPoint, double) onScroll;
  final Widget child;

  @override
  State<MonitorSurface> createState() => _MonitorSurfaceState();
}

class _MonitorSurfaceState extends State<MonitorSurface> {
  final List<DesktopPoint> _dragPath = [];
  final List<Offset> _dragVisual = [];
  // A purely visual, independent pointer inside the main-screen preview.
  // It never creates a new HDMI window or a second Windows system cursor.
  final ValueNotifier<Offset?> _virtualCursor = ValueNotifier<Offset?>(null);
  int? _pointerId;
  int _pressedButtons = 0;
  Size _lastSize = Size.zero;

  DesktopPoint? _point(Offset offset) => previewToDesktop(
        monitor: widget.monitor,
        local: offset,
        viewport: _lastSize,
      );

  void _trackVirtualCursor(Offset local) {
    if (!widget.enabled || _point(local) == null) return;
    if (_virtualCursor.value != local) {
      // The preview cursor repaints independently of the full M3 dashboard.
      _virtualCursor.value = local;
    }
  }

  @override
  void dispose() {
    _virtualCursor.dispose();
    super.dispose();
  }

  void _pointerDown(PointerDownEvent event) {
    _trackVirtualCursor(event.localPosition);
    if (!widget.enabled || _pointerId != null) return;
    final pt = _point(event.localPosition);
    if (pt == null) return;
    _pointerId = event.pointer;
    _pressedButtons = event.buttons;
    setState(() {
      _dragPath
        ..clear()
        ..add(pt);
      _dragVisual
        ..clear()
        ..add(event.localPosition);
    });
  }

  void _pointerMove(PointerMoveEvent event) {
    _trackVirtualCursor(event.localPosition);
    if (!widget.enabled || event.pointer != _pointerId) return;
    final pt = _point(event.localPosition);
    if (pt == null || _dragPath.isEmpty) return;
    final last = _dragPath.last;
    if ((pt.x - last.x).abs() + (pt.y - last.y).abs() < 6) return;
    setState(() {
      _dragPath.add(pt);
      _dragVisual.add(event.localPosition);
      if (_dragPath.length > 65) {
        _dragPath.removeAt(1);
        _dragVisual.removeAt(1);
      }
    });
  }

  void _pointerUp(PointerUpEvent event) {
    _trackVirtualCursor(event.localPosition);
    if (event.pointer != _pointerId) return;
    final end = _point(event.localPosition);
    final points = List<DesktopPoint>.of(_dragPath);
    final buttons = _pressedButtons;
    _clearDrag();
    if (!widget.enabled || points.isEmpty || end == null) return;
    final dx = end.x - points.first.x;
    final dy = end.y - points.first.y;
    if (math.sqrt(dx * dx + dy * dy) < 9 || (buttons & 1) == 0) {
      widget.onAction([end], buttons);
    } else {
      points.add(end);
      widget.onAction(points, buttons);
    }
  }

  void _clearDrag() {
    _pointerId = null;
    _pressedButtons = 0;
    if (!mounted) return;
    setState(() {
      _dragPath.clear();
      _dragVisual.clear();
    });
  }

  void _scroll(PointerSignalEvent event) {
    if (!widget.enabled || event is! PointerScrollEvent) return;
    _trackVirtualCursor(event.localPosition);
    final p = _point(event.localPosition);
    if (p != null) widget.onScroll(p, event.scrollDelta.dy);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          _lastSize = constraints.biggest;
          return MouseRegion(
            // Hide the shared OS cursor only while it is over this preview.
            // The drawn pointer remains visible in the preview after exit.
            cursor: widget.enabled
                ? SystemMouseCursors.none
                : SystemMouseCursors.basic,
            onEnter: (event) => _trackVirtualCursor(event.localPosition),
            onHover: (event) => _trackVirtualCursor(event.localPosition),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _pointerDown,
              onPointerMove: _pointerMove,
              onPointerUp: _pointerUp,
              onPointerCancel: (event) {
                if (event.pointer == _pointerId) _clearDrag();
              },
              onPointerSignal: _scroll,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  if (widget.enabled && _dragVisual.length > 1)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _DragPainter(
                          List.of(_dragVisual),
                          Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  if (widget.enabled)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: ValueListenableBuilder<Offset?>(
                            valueListenable: _virtualCursor,
                            builder: (context, position, _) {
                              if (position == null) {
                                return const SizedBox.shrink();
                              }
                              return CustomPaint(
                                key: const ValueKey('virtual-mouse-pointer'),
                                painter: _VirtualCursorPainter(position),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _DragPainter extends CustomPainter {
  const _DragPainter(this.points, this.color);
  final List<Offset> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final line = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, line);
    canvas.drawCircle(
        points.last, 5, Paint()..color = color.withValues(alpha: .9));
  }

  @override
  bool shouldRepaint(covariant _DragPainter old) =>
      old.points != points || old.color != color;
}

/// High-contrast arrow, always drawn only inside the control-preview widget.
/// The shape has zero layout size impact and does not intercept hit testing.
class _VirtualCursorPainter extends CustomPainter {
  const _VirtualCursorPainter(this.position);

  final Offset position;

  @override
  void paint(Canvas canvas, Size size) {
    final arrow = Path()
      ..moveTo(position.dx, position.dy)
      ..lineTo(position.dx + 1, position.dy + 21)
      ..lineTo(position.dx + 6, position.dy + 16)
      ..lineTo(position.dx + 10, position.dy + 25)
      ..lineTo(position.dx + 14, position.dy + 23)
      ..lineTo(position.dx + 10, position.dy + 14)
      ..lineTo(position.dx + 18, position.dy + 14)
      ..close();

    canvas.drawShadow(arrow, const Color(0xB0000000), 3, true);
    canvas.drawPath(
      arrow,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.drawPath(
      arrow,
      Paint()
        ..color = const Color(0xFF141B1B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _VirtualCursorPainter old) =>
      old.position != position;
}
