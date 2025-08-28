import 'dart:ui';

import 'package:farm/farm_models.dart';
import 'package:flutter/material.dart';




class FarmPainter extends CustomPainter {

  final List<Offset> borderPoints;         // canvas pixel coordinates

  final List<List<Offset>> partitions;     // list of [p1, p2] lines

  final List<FarmPoint> pointsMeta;        // optionally for labels



  FarmPainter({

    required this.borderPoints,

    required this.partitions,

    this.pointsMeta = const [],

  });



  @override

  void paint(Canvas canvas, Size size) {

    final borderPaint = Paint()

      ..color = const Color(0xFF4CAF50)

      ..strokeWidth = 3

      ..style = PaintingStyle.stroke;



    final fillPaint = Paint()

      ..color = const Color(0xFF4CAF50).withOpacity(0.08)

      ..style = PaintingStyle.fill;



    final partitionPaint = Paint()

      ..color = const Color(0xFF9C27B0)

      ..strokeWidth = 2

      ..style = PaintingStyle.stroke;



    if (borderPoints.isNotEmpty) {

      if (borderPoints.length == 1) {

        canvas.drawCircle(borderPoints.first, 6, borderPaint..style = PaintingStyle.fill);

        borderPaint.style = PaintingStyle.stroke;

      } else {

        final path = Path()..addPolygon(borderPoints, true); // Close polygon

        canvas.drawPath(path, fillPaint);

        canvas.drawPath(path, borderPaint);

      }

    }



    // draw partitions

    for (final seg in partitions) {

      if (seg.length == 2) {

        canvas.drawLine(seg[0], seg[1], partitionPaint);

      }

    }



    // draw points and labels

    final dotPaint = Paint()..color = Colors.red;

    for (var i = 0; i < borderPoints.length; i++) {

      final p = borderPoints[i];

      canvas.drawCircle(p, 4, dotPaint);

      if (i < pointsMeta.length) {

        final label = pointsMeta[i].name ?? 'P${pointsMeta[i].seq}';

        final tp = TextPainter(

          text: TextSpan(text: label, style: const TextStyle(color: Colors.black, fontSize: 12)),

          textDirection: TextDirection.ltr,

        );

        tp.layout();

        tp.paint(canvas, p + const Offset(6, -8));

      }

    }

  }



  @override

  bool shouldRepaint(covariant FarmPainter old) {

    return old.borderPoints != borderPoints || old.partitions != partitions || old.pointsMeta != pointsMeta;

  }

}