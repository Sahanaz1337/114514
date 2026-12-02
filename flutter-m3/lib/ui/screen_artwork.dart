import 'package:flutter/material.dart';

class ScreenArtwork extends StatelessWidget {
  const ScreenArtwork({super.key, this.alternate = false});

  final bool alternate;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _ScreenArtworkPainter(alternate),
        size: Size.infinite,
      );
}

class _ScreenArtworkPainter extends CustomPainter {
  const _ScreenArtworkPainter(this.alternate);

  final bool alternate;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final backdrop = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: alternate
          ? const [Color(0xFF2F2631), Color(0xFF7D544F), Color(0xFFD9A77F)]
          : const [Color(0xFF112D34), Color(0xFF28635D), Color(0xFF86AF83)],
      stops: const [0, .58, 1],
    );
    canvas.drawRect(bounds, Paint()..shader = backdrop.createShader(bounds));

    canvas.save();
    canvas.clipRect(bounds);
    canvas.translate(size.width * .73, size.height * .8);
    canvas.rotate(-.42);
    const tone = Color(0xFFEAF4E7);
    for (var band = 0; band < 4; band++) {
      final extent = size.width * (.30 + band * .19);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: extent, height: extent),
          Radius.circular(extent * .32),
        ),
        Paint()
          ..color = tone.withValues(alpha: .32 - band * .055)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * .032,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScreenArtworkPainter oldDelegate) =>
      oldDelegate.alternate != alternate;
}
