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
  int? _pointerId;
  int _pressedButtons = 0;
  Size _lastSize = Size.zero;

  DesktopPoint? _point(Offset offset) => previewToDesktop(
        monitor: widget.monitor,
        local: offset,
        viewport: _lastSize,
      );

  void _pointerDown(PointerDownEvent event) {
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
    final p = _point(event.localPosition);
    if (p != null) widget.onScroll(p, event.scrollDelta.dy);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          _lastSize = constraints.biggest;
          return MouseRegion(
            cursor: widget.enabled
                ? SystemMouseCursors.precise
                : SystemMouseCursors.basic,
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
