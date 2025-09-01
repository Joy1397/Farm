import 'package:flutter/material.dart';
import '../models/farm_point.dart';
import 'transformed_border_painter.dart';
import 'compass_rose.dart';

class MapView extends StatelessWidget {
  final List<FarmPoint> points;
  final double mapScale;
  final double mapRotationRad;
  final int? highlightedPointId;
  final Function(double, double) toPx;
  final Size size;
  final TransformationController viewTc;
  final double initialScale;
  final double initialRotation;
  final Offset mapOffset;
  final Function(double) onScaleUpdate;

  const MapView({
    super.key,
    required this.points,
    required this.mapScale,
    required this.mapRotationRad,
    required this.highlightedPointId,
    required this.toPx,
    required this.size,
    required this.viewTc,
    required this.initialScale,
    required this.initialRotation,
    required this.mapOffset,
    required this.onScaleUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final List<Offset> ptsPx = points
        .map((p) => toPx(p.lat, p.lon) as Offset)
        .toList();
    return Stack(
      children: [
        Positioned.fill(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: CustomPaint(
              size: size,
              painter: TransformedBorderPainter(
                ptsPx,
                points,
                mapScale,
                mapRotationRad,
                size,
                highlightedPointId,
                mapOffset,
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: CompassRose(angleRad: mapRotationRad),
        ),
      ],
    );
  }
}
