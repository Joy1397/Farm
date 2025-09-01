import 'package:flutter/material.dart';

class CompassRose extends StatelessWidget {
  final double angleRad;
  const CompassRose({super.key, required this.angleRad});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: 40,
      child: CustomPaint(painter: _CompassPainter(angleRad)),
    );
  }
}

class _CompassPainter extends CustomPainter {
  final double angleRad;
  _CompassPainter(this.angleRad);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = const Color(0xFF444444)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angleRad);
    final red = Paint()..color = Colors.red;
    final north = Path()
      ..moveTo(0, -r * 0.9)
      ..lineTo(r * 0.18, -r * 0.35)
      ..lineTo(-r * 0.18, -r * 0.35)
      ..close();
    canvas.drawPath(north, red);
    final black = Paint()..color = Colors.black87;
    final south = Path()
      ..moveTo(0, r * 0.9)
      ..lineTo(r * 0.18, r * 0.35)
      ..lineTo(-r * 0.18, r * 0.35)
      ..close();
    canvas.drawPath(south, black);
    final tick = Paint()
      ..color = const Color(0xFF444444)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, -r), Offset(0, -r + 5), tick);
    canvas.drawLine(Offset(r, 0), Offset(r - 5, 0), tick);
    canvas.drawLine(Offset(0, r), Offset(0, r - 5), tick);
    canvas.drawLine(Offset(-r, 0), Offset(-r + 5, 0), tick);
    void lab(String t, Offset p) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: const TextStyle(
            fontSize: 8,
            color: Color(0xFF222222),
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }

    lab('N', Offset(0, -r + 9));
    lab('E', Offset(r - 9, 0));
    lab('S', Offset(0, r - 9));
    lab('W', Offset(-r + 9, 0));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CompassPainter old) => old.angleRad != angleRad;
}
