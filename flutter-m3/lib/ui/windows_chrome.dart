import 'dart:async';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

class WindowsWindowToolbar extends StatelessWidget {
  const WindowsWindowToolbar({
    super.key,
    required this.content,
    this.controlsTopInset = 0,
  });

  final Widget content;
  final double controlsTopInset;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: DragToMoveArea(child: SizedBox.expand())),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: content),
          Padding(
            padding: EdgeInsets.only(left: 24, top: controlsTopInset),
            child: const _WindowControls(),
          ),
        ],
      ),
    ],
  );
}

class _WindowControls extends StatefulWidget {
  const _WindowControls();

  @override
  State<_WindowControls> createState() => _WindowControlsState();
}

class _WindowControlsState extends State<_WindowControls> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    unawaited(_readWindowState());
  }

  Future<void> _readWindowState() async {
    final maximized = await windowManager.isMaximized();
    if (mounted) setState(() => _maximized = maximized);
  }

  Future<void> _toggleMaximized() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
    await _readWindowState();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 36,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CaptionButton(
              _CaptionIcon.minimize,
              '最小化',
              windowManager.minimize,
            ),
            _CaptionButton(
              _maximized ? _CaptionIcon.restore : _CaptionIcon.maximize,
              _maximized ? '还原窗口' : '最大化',
              _toggleMaximized,
            ),
            _CaptionButton(_CaptionIcon.close, '关闭窗口', windowManager.close),
          ],
        ),
      ),
    );
  }
}

enum _CaptionIcon { minimize, maximize, restore, close }

class _CaptionButton extends StatelessWidget {
  const _CaptionButton(this.icon, this.label, this.onPressed);

  final _CaptionIcon icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    final close = icon == _CaptionIcon.close;
    return SizedBox(
      width: 40,
      child: Tooltip(
        message: label,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            shape: const WidgetStatePropertyAll(BeveledRectangleBorder()),
            minimumSize: const WidgetStatePropertyAll(Size.zero),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              final active =
                  states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.pressed);
              return close && active ? Colors.white : theme.onSurface;
            }),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed)) {
                return close
                    ? const Color(0xFF9D241A)
                    : theme.surfaceContainerHighest;
              }
              if (states.contains(WidgetState.hovered)) {
                return close
                    ? const Color(0xFFC42B1C)
                    : theme.surfaceContainerHigh;
              }
              return Colors.transparent;
            }),
          ),
          child: Builder(
            builder: (context) {
              return CustomPaint(
                size: const Size.square(16),
                painter: _CaptionPainter(
                  icon,
                  DefaultTextStyle.of(context).style.color ?? theme.onSurface,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CaptionPainter extends CustomPainter {
  const _CaptionPainter(this.icon, this.color);

  final _CaptionIcon icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    switch (icon) {
      case _CaptionIcon.minimize:
        canvas.drawLine(const Offset(3, 9), const Offset(13, 9), stroke);
      case _CaptionIcon.maximize:
        canvas.drawRect(const Rect.fromLTWH(3, 3, 10, 10), stroke);
      case _CaptionIcon.restore:
        canvas.drawRect(const Rect.fromLTWH(3, 5, 8, 8), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(5, 4)
            ..lineTo(5, 3)
            ..lineTo(13, 3)
            ..lineTo(13, 11)
            ..lineTo(12, 11),
          stroke,
        );
      case _CaptionIcon.close:
        canvas.drawLine(const Offset(3, 3), const Offset(13, 13), stroke);
        canvas.drawLine(const Offset(3, 13), const Offset(13, 3), stroke);
    }
  }

  @override
  bool shouldRepaint(_CaptionPainter oldDelegate) =>
      oldDelegate.icon != icon || oldDelegate.color != color;
}
