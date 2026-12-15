import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The light rig is static. Only the two independently metered speaker cones
/// repaint while the backing plays, including on slow devices.
class StageSpotlight extends StatelessWidget {
  const StageSpotlight({super.key});

  @override
  Widget build(BuildContext context) =>
      const RepaintBoundary(child: CustomPaint(painter: _SpotlightPainter()));
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final center = Offset(w * .5, h * .5);
    final radius = math.min(w * .43, h * .49);
    if (radius <= 0) return;
    final paint = Paint()..isAntiAlias = true;
    void glow(
      Offset at,
      double rx,
      double ry,
      List<Color> colors, [
      List<double>? stops,
    ]) {
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.scale(1, ry / rx);
      final circle = Rect.fromCircle(center: Offset.zero, radius: rx);
      canvas.drawOval(
        circle,
        paint
          ..shader = RadialGradient(
            colors: colors,
            stops: stops,
          ).createShader(circle),
      );
      canvas.restore();
      paint.shader = null;
    }

    glow(center, w * .65, h * .8, const [
      Color(0xffab84ff),
      Color(0x925c42ff),
      Color(0x005133fa),
    ]);
    glow(
      center,
      radius,
      radius,
      const [
        Color(0xfff9f5ff),
        Color(0xffd7ccff),
        Color(0xffa38dff),
        Color(0xd4e1dbff),
        Color(0x00b78fff),
      ],
      const [0, .50, .85, .9, 1],
    );
    // A fixed dot pattern never moves with a seek or a new audio frame.
    for (var row = -14; row <= 14; row++) {
      for (var col = -20; col <= 20; col++) {
        final offset =
            Offset(col + (row.isOdd ? .5 : 0), row.toDouble()) * (radius / 15);
        final distance = offset.distance / radius;
        if (distance < .6 || distance > 1.26) continue;
        final strength = (1 - (distance - .9).abs() * 2.85).clamp(0.0, 1.0);
        canvas.drawCircle(
          center + offset,
          strength * radius * .009,
          paint..color = const Color(0x99ffffff),
        );
      }
    }
    final base = Offset(w / 2, h * .89);
    glow(base, w * .54, h * .128, const [
      Color(0xfffefcff),
      Color(0xc2cdc3ff),
      Color(0x00c6c0ff),
    ]);
    final platform = Rect.fromCenter(
      center: base,
      width: w * .93,
      height: h * .118,
    );
    canvas.drawOval(
      platform,
      paint
        ..shader = const LinearGradient(
          colors: [Color(0x82fffffe), Color(0xe8ffffff), Color(0x9fffffff)],
        ).createShader(platform),
    );
    paint.shader = null;
    canvas.drawOval(
      platform,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white,
    );
    paint.style = PaintingStyle.fill;
    glow(base, w * .25, h * .031, const [Color(0x803d337b), Color(0x003d337b)]);
    for (final x in [.103, .897]) {
      glow(Offset(w * x, base.dy), w * .083, h * .029, const [
        Color(0xba39286c),
        Color(0x0039286c),
      ]);
    }
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) => false;
}
