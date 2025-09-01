import 'package:flutter/material.dart';
import '../models/farm_point.dart';

class TransformedBorderPainter extends CustomPainter {
  final List<Offset> pts;
  final List<FarmPoint> meta;
  final double scale;
  final double rotation;
  final Size size;
  final int? highlightedId;
  final Offset mapOffset;

  TransformedBorderPainter(
    this.pts,
    this.meta,
    this.scale,
    this.rotation,
    this.size,
    this.highlightedId,
    this.mapOffset,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = Colors.lightGreen.shade50;
    canvas.drawRect(Offset.zero & size, bg);
    if (pts.isEmpty) return;
    canvas.save();
    canvas.translate(mapOffset.dx, mapOffset.dy);
    canvas.translate(this.size.width / 2, this.size.height / 2);
    canvas.scale(scale);
    canvas.rotate(rotation);
    canvas.translate(-this.size.width / 2, -this.size.height / 2);
    final path = Path()..addPolygon(pts, true);
    final fill = Paint()
      ..color = const Color(0xFF4CAF50).withOpacity(0.08)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = const Color(0xFF4CAF50)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
    for (var i = 0; i < pts.length; i++) {
      final isHighlighted =
          highlightedId != null && meta[i].id == highlightedId;
      final dot = Paint()
        ..color = isHighlighted ? Colors.yellow : Colors.red
        ..style = PaintingStyle.fill
        ..strokeWidth = isHighlighted ? 8 : 4;
      canvas.drawCircle(pts[i], isHighlighted ? 8 : 4, dot);
      final label = meta[i].label ?? meta[i].type;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 12,
            color: isHighlighted ? Colors.yellow[900] : Colors.black,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pts[i] + const Offset(6, -8));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TransformedBorderPainter old) =>
      old.pts != pts ||
      old.meta != meta ||
      old.scale != scale ||
      old.rotation != rotation ||
      old.highlightedId != highlightedId;
}
