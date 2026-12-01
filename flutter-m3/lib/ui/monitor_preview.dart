import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/monitor.dart';
import '../core/preview_geometry.dart';

class MonitorPreview extends StatefulWidget {
  const MonitorPreview({
    super.key,
    required this.monitor,
    this.isPreview = false,
    required this.image,
    required this.paused,
    required this.error,
    required this.selected,
    required this.onSelect,
    required this.onFocus,
    required this.onAction,
    required this.onScroll,
  });

  final MonitorInfo monitor;
  final bool isPreview;
  final ui.Image? image;
  final bool paused;
  final String? error;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onFocus;
  final Future<void> Function(List<DesktopPoint>, int) onAction;
  final Future<void> Function(DesktopPoint, double) onScroll;

  @override
  State<MonitorPreview> createState() => _MonitorPreviewState();
}

class _MonitorPreviewState extends State<MonitorPreview> {
  final List<DesktopPoint> _dragPath = [];
  final List<Offset> _dragVisual = [];
  int? _pointerId;
  int _pressedButtons = 0;
  bool _hovered = false;
  Size _lastSize = Size.zero;

  DesktopPoint? _point(Offset offset) => previewToDesktop(
        monitor: widget.monitor,
        local: offset,
        viewport: _lastSize,
      );

  void _pointerDown(PointerDownEvent event) {
    if (widget.paused || _pointerId != null) return;
    final pt = _point(event.localPosition);
    if (pt == null) return;
    widget.onSelect();
    _pointerId = event.pointer;
    _pressedButtons = event.buttons;
    setState(() {
      _dragPath..clear()..add(pt);
      _dragVisual..clear()..add(event.localPosition);
    });
  }

  void _pointerMove(PointerMoveEvent event) {
    if (widget.paused || event.pointer != _pointerId) return;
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
    if (widget.paused || points.isEmpty || end == null) return;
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
    if (widget.paused || event is! PointerScrollEvent) return;
    final p = _point(event.localPosition);
    if (p != null) widget.onScroll(p, event.scrollDelta.dy);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final colors = t.colorScheme;
    final dark = t.brightness == Brightness.dark;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 43,
                  height: 43,
                  decoration: BoxDecoration(
                    color: widget.selected
                        ? colors.primaryContainer
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(widget.monitor.primary
                      ? Icons.desktop_windows_rounded
                      : Icons.monitor_rounded,
                    color: widget.selected
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.monitor.label,
                          style: t.textTheme.titleMedium),
                      const SizedBox(height: 3),
                      Text(widget.monitor.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (widget.selected)
                  Icon(Icons.check_circle_rounded, color: colors.primary),
              ],
            ),
            const SizedBox(height: 15),
            AspectRatio(
              aspectRatio: widget.monitor.width / widget.monitor.height,
              child: LayoutBuilder(builder: (context, constraints) {
                _lastSize = constraints.biggest;
                return MouseRegion(
                  cursor: widget.paused
                      ? SystemMouseCursors.basic
                      : SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _hovered = true),
                  onExit: (_) => setState(() => _hovered = false),
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _pointerDown,
                    onPointerMove: _pointerMove,
                    onPointerUp: _pointerUp,
                    onPointerCancel: (_) => _clearDrag(),
                    onPointerSignal: _scroll,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: dark
                              ? const Color(0xFF0A0E17)
                              : const Color(0xFFE9EEFA),
                          border: Border.all(
                              color: widget.selected || _hovered
                                  ? colors.primary.withValues(alpha: .70)
                                  : colors.outlineVariant.withValues(alpha: .4),
                              width: 1.5),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Stack(fit: StackFit.expand, children: [
                          if (widget.image != null && !widget.paused)
                            RawImage(
                              image: widget.image,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.low,
                            ),
                          if (widget.paused || widget.image == null)
                            _EmptyPreview(
                              paused: widget.paused,
                              issue: widget.error,
                            ),
                          if (_dragVisual.length > 1 && !widget.paused)
                            IgnorePointer(child: CustomPaint(
                              painter: _DragPainter(_dragVisual, colors.primary),
                            )),
                          Positioned(
                            left: 13,
                            top: 13,
                            child: _OverlayPill(
                                icon: Icons.circle,
                                text: widget.paused
                                    ? '安全暂停'
                                    : widget.image == null
                                        ? '等待画面'
                                        : widget.isPreview
                                            ? '示例画面'
                                            : '实时预览',
                                active: !widget.paused && widget.image != null),
                          ),
                          Positioned(
                            bottom: 13,
                            right: 13,
                            child: _OverlayPill(
                              icon: Icons.touch_app_rounded,
                              text: '点击 · 滚动 · 拖拽',
                              active: false,
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  widget.paused
                      ? Icons.shield_rounded
                      : widget.error != null
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_outline_rounded,
                  size: 16,
                  color: widget.error != null
                      ? colors.error
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    widget.paused
                        ? '当前屏幕预览已暂停，避免录屏递归'
                        : widget.error != null
                            ? '捕获暂不可用 · 保留最近有效画面'
                            : '保持 Windows 原始扩展桌面设置',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant),
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.onFocus,
                  icon: const Icon(Icons.open_in_full_rounded, size: 15),
                  label: const Text('聚焦'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPreview extends StatelessWidget {
  const _EmptyPreview({required this.paused, required this.issue});
  final bool paused;
  final String? issue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onSurfaceVariant;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.surfaceContainer,
            theme.colorScheme.surfaceContainerHigh,
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(paused ? Icons.shield_moon_rounded : Icons.monitor_rounded,
                color: theme.colorScheme.primary.withValues(alpha: .8),
                size: 44),
            const SizedBox(height: 12),
            Text(paused ? '防止画面递归' : '连接中 · 等待画面',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 7),
            Text(paused
                ? '控制台所在屏幕的预览已安全暂停'
                : issue != null
                    ? '画面暂时不可用，系统会自动重试'
                    : '首次启动需要几秒完成桌面捕获',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: theme.textTheme.bodySmall?.copyWith(color: fg)),
          ]),
        ),
      ),
    );
  }
}

class _OverlayPill extends StatelessWidget {
  const _OverlayPill({required this.icon, required this.text, required this.active});
  final IconData icon;
  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xE8171B27),
      borderRadius: BorderRadius.circular(100),
      border: Border.all(color: Colors.white.withValues(alpha: .10)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 11, color: active ? const Color(0xFF91EDC4) : Colors.white70),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(
          fontFamily: 'Microsoft YaHei UI', fontWeight: FontWeight.w800,
          color: Colors.white, fontSize: 11,
        )),
      ]),
    ),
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
    canvas.drawCircle(points.last, 5,
        Paint()..color = color.withValues(alpha: .9));
  }

  @override
  bool shouldRepaint(covariant _DragPainter old) =>
      old.points != points || old.color != color;
}
