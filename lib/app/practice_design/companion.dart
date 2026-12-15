import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Front-facing companion for calendar stamps and empty states. It is
/// vector drawn so the same silhouette stays readable at 22 and 150 dp.
class Companion extends StatelessWidget {
  const Companion({this.size = 100, this.active = true, this.tint, super.key});
  final double size;
  final bool active;
  final Color? tint;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Opacity(
      opacity: active ? 1 : .32,
      child: CustomPaint(
        painter: _Bird(
          tint ?? (active ? const Color(0xfff6f3de) : const Color(0xffb0aebd)),
        ),
        size: Size.square(size),
      ),
    ),
  );
}

class _Bird extends CustomPainter {
  const _Bird(this.tint);
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = const Color(0xff26232a);
    final crest = Paint()..color = const Color(0xffe6ff89);
    final white = Paint()..color = Colors.white;
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    canvas.drawOval(
      const Rect.fromLTWH(18, 91, 64, 8),
      Paint()..color = const Color(0x3a161020),
    );
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(50, 0);
      canvas.scale(side, 1);
      canvas.drawPath(
        Path()
          ..moveTo(6, 76)
          ..lineTo(6, 93)
          ..quadraticBezierTo(6, 98, 20, 96)
          ..quadraticBezierTo(27, 94, 12, 90)
          ..lineTo(12, 76)
          ..close(),
        ink,
      );
      canvas.restore();
    }
    canvas.drawPath(
      Path()
        ..moveTo(41, 18)
        ..quadraticBezierTo(45, -2, 62, 3)
        ..quadraticBezierTo(76, 9, 63, 12)
        ..quadraticBezierTo(52, 8, 53, 21)
        ..close(),
      crest,
    );
    canvas.drawCircle(const Offset(76, 5), 3, crest);
    canvas.drawPath(
      Path()
        ..moveTo(50, 14)
        ..cubicTo(22, 13, 32, 29, 18, 49)
        ..cubicTo(1, 75, 22, 89, 50, 87)
        ..cubicTo(78, 89, 99, 75, 82, 49)
        ..cubicTo(68, 29, 78, 13, 50, 14),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(37, 34),
          62,
          [
            Color.lerp(tint, Colors.white, .32)!,
            tint,
            Color.lerp(tint, const Color(0xff827c84), .35)!,
          ],
          const [0, .64, 1],
        ),
    );
    for (final x in [40.0, 60.0]) {
      canvas.drawCircle(Offset(x, 29), 11.7, ink);
      canvas.drawCircle(Offset(x, 29), 8.4, white);
      canvas.drawArc(
        Rect.fromCenter(center: Offset(x, 31), width: 8, height: 7),
        3.35,
        2.75,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3
          ..color = ink.color,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(45, 34)
        ..quadraticBezierTo(50, 29, 55, 34)
        ..cubicTo(54, 53, 65, 65, 50, 69)
        ..cubicTo(35, 65, 46, 53, 45, 34),
      ink,
    );
    canvas.drawLine(
      const Offset(49, 40),
      const Offset(47, 59),
      Paint()
        ..strokeWidth = 1.5
        ..color = const Color(0x60ffffff),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Bird old) => tint != old.tint;
}
