import 'dart:math' as math;

import 'package:farm/farm_models.dart';
import 'package:farm/farm_painter.dart';
import 'package:flutter/material.dart';

import 'package:flutter_compass/flutter_compass.dart';

import 'package:geolocator/geolocator.dart';

import 'package:provider/provider.dart';




import 'farm_repository.dart';




enum EditMode { idle, addTap, addGPS, partition }



class FarmScreen extends StatefulWidget {

  const FarmScreen({super.key});

  @override

  State<FarmScreen> createState() => _FarmScreenState();

}



class _FarmScreenState extends State<FarmScreen> {

  EditMode mode = EditMode.idle;



  Group? borderGroup;

  List<FarmPoint> borderPointsLL = [];

  List<List<Offset>> partitionLines = [];



  Offset? splitP1;

  Offset? splitP2;



  // mapping

  final double padding = 24.0;



  // snapping

  bool snapEnabled = true;

  final double snapThresholdPx = 14;



  // transformation

  final TransformationController tc = TransformationController();



  // compass

  double? heading;

  bool rotateWithCompass = false;



  // last GPS

  double? lastAccuracy;

  String lastStability = 'unknown';



  @override

  void initState() {

    super.initState();

    _initData();

    _listenCompass();

  }



  Future<void> _initData() async {

    final repo = context.read<FarmRepository>();

    final g = await repo.ensureGroup('Border', category: 'system', icon: 'polygon');

    final pts = await repo.getPointsByGroup(g.id, ordered: true);

    setState(() {

      borderGroup = g;

      borderPointsLL = pts;

    });

  }



  void _listenCompass() {

    FlutterCompass.events?.listen((event) {

      setState(() => heading = event.heading);

      if (rotateWithCompass && heading != null) {

        final radians = -(heading! * math.pi / 180.0);

        final m = Matrix4.identity()..rotateZ(radians);

        tc.value = m;

      }

    });

  }



  // --- bounding box mapping lat/lon <-> pixel ---

  Rect llBounds() {

    if (borderPointsLL.isEmpty) return const Rect.fromLTWH(-0.0005, -0.0005, 0.001, 0.001);

    double minLat = borderPointsLL.map((e) => e.lat).reduce(math.min);

    double maxLat = borderPointsLL.map((e) => e.lat).reduce(math.max);

    double minLon = borderPointsLL.map((e) => e.lon).reduce(math.min);

    double maxLon = borderPointsLL.map((e) => e.lon).reduce(math.max);

    const pad = 1e-5;

    if (minLat == maxLat) { minLat -= pad; maxLat += pad; }

    if (minLon == maxLon) { minLon -= pad; maxLon += pad; }

    return Rect.fromLTRB(minLon, minLat, maxLon, maxLat);

  }



  Offset llToPx(Size size, double lat, double lon) {

    final w = size.width - 2 * padding;

    final h = size.height - 2 * padding;

    final b = llBounds();

    final nx = (lon - b.left) / b.width;

    final ny = 1 - (lat - b.top) / b.height;

    return Offset(padding + nx * w, padding + ny * h);

  }



  (double lat, double lon) pxToLl(Size size, Offset p) {

    final w = size.width - 2 * padding;

    final h = size.height - 2 * padding;

    final b = llBounds();

    final nx = (p.dx - padding) / w;

    final ny = (p.dy - padding) / h;

    final lon = b.left + nx * b.width;

    final lat = b.top + (1 - ny) * b.height;

    return (lat, lon);

  }



  List<Offset> borderOffsets(Size size) => borderPointsLL.map((p) => llToPx(size, p.lat, p.lon)).toList();



  // geometry helpers

  Offset _projectToSegment(Offset p, Offset a, Offset b) {

    final ap = p - a;

    final ab = b - a;

    final denom = (ab.dx * ab.dx + ab.dy * ab.dy);

    if (denom == 0) return a;

    var t = (ap.dx * ab.dx + ap.dy * ab.dy) / denom;

    t = t.clamp(0.0, 1.0);

    return Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);

  }



  Offset _snapToNearest(Offset p, List<Offset> poly, double thresholdPx) {

    var nearest = p;

    var minDist = thresholdPx;

    for (final v in poly) {

      final d = (p - v).distance;

      if (d < minDist) {

        nearest = v;

        minDist = d;

      }

    }

    for (var i = 0; i < poly.length; i++) {

      final a = poly[i];

      final b = poly[(i + 1) % poly.length];

      final proj = _projectToSegment(p, a, b);

      final d = (p - proj).distance;

      if (d < minDist) {

        nearest = proj;

        minDist = d;

      }

    }

    return nearest;

  }



  // --- actions: permissions, GPS capture, add tap ---

  Future<void> _ensureLocationPermission() async {

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) throw Exception('Location services are disabled.');

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();

    if (permission == LocationPermission.deniedForever || permission == LocationPermission.denied) {

      throw Exception('Location permission denied.');

    }

  }



  Future<void> addGPSPoint(Size size) async {

    if (borderGroup == null) return;

    await _ensureLocationPermission();



    // sample a short stream to estimate stability

    final positions = <Position>[];

    final stream = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0));

    final sub = stream.listen((p) { positions.add(p); });

    await Future.delayed(const Duration(seconds: 2));

    await sub.cancel();

    if (positions.isEmpty) return;

    final pos = positions.last;

    lastAccuracy = pos.accuracy;



    // rough stability = mean distance from last

    double spread = 0;

    if (positions.length > 1) {

      final ref = positions.last;

      for (final p in positions) {

        final d = Geolocator.distanceBetween(ref.latitude, ref.longitude, p.latitude, p.longitude);

        spread += d;

      }

      spread /= positions.length;

    }

    lastStability = (spread < 1.5) ? 'good' : 'poor';



    // prompt for name and allow cancel if poor

    final repo = context.read<FarmRepository>();

    final seq = await repo.getNextSeq(borderGroup!.id);

    final defaultName = 'P$seq';

    final res = await showDialog<(bool proceed, String name)>(

      context: context,

      builder: (ctx) {

        final ctrl = TextEditingController(text: defaultName);

        return AlertDialog(

          title: const Text('Save GPS Point'),

          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [

            Text('Accuracy: ${lastAccuracy?.toStringAsFixed(1)} m'),

            Text('Stability: $lastStability'),

            const SizedBox(height: 12),

            TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Point name (optional)')),

          ]),

          actions: [

            TextButton(onPressed: () => Navigator.pop(ctx, (false, defaultName)), child: const Text('Cancel')),

            TextButton(onPressed: () => Navigator.pop(ctx, (true, ctrl.text.trim().isEmpty ? defaultName : ctrl.text.trim())), child: const Text('Save')),

          ],

        );

      },

    );



    if (res == null || res.$1 == false) return;



    final point = FarmPoint()

      ..seq = seq

      ..lat = pos.latitude

      ..lon = pos.longitude

      ..groupId = borderGroup!.id

      ..name = res.$2

      ..gpsAccuracy = pos.accuracy

      ..gpsStability = lastStability

      ..gpsOverride = (pos.accuracy ?? 999) > 8;



    await repo.addPoint(point);

    setState(() => borderPointsLL.add(point));

  }



  Future<void> addTapPoint(Size size, Offset tap) async {

    if (borderGroup == null) return;

    final (lat, lon) = pxToLl(size, tap);

    final repo = context.read<FarmRepository>();

    final seq = await repo.getNextSeq(borderGroup!.id);

    final defaultName = 'P$seq';

    final name = await showDialog<String>(

      context: context,

      builder: (ctx) {

        final ctrl = TextEditingController(text: defaultName);

        return AlertDialog(

          title: const Text('Name this point'),

          content: TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Point name')),

          actions: [

            TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Cancel')),

            TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim().isEmpty ? defaultName : ctrl.text.trim()), child: const Text('Save')),

          ],

        );

      },

    );

    if (name == null || name.isEmpty) return;

    final p = FarmPoint()

      ..seq = seq

      ..lat = lat

      ..lon = lon

      ..groupId = borderGroup!.id

      ..name = name

      ..gpsStability = 'manual'

      ..gpsOverride = true;

    await repo.addPoint(p);

    setState(() => borderPointsLL.add(p));

  }



  // clear border

  Future<void> clearBorder() async {

    if (borderGroup == null) return;

    final repo = context.read<FarmRepository>();

    await repo.deleteGroup(borderGroup!.id);

    final g = await repo.ensureGroup('Border', category: 'system', icon: 'polygon');

    setState(() { borderGroup = g; borderPointsLL = []; partitionLines = []; });

  }



  // compute list of pixel offsets for painter

  List<Offset> _computeOffsets(Size size) => borderOffsets(size);



  @override

  Widget build(BuildContext context) {

    return Scaffold(

      appBar: AppBar(

        title: const Text('Farm Mapper — Border & Partitions'),

        actions: [

          IconButton(icon: const Icon(Icons.restore), tooltip: 'Reset transform', onPressed: () => tc.value = Matrix4.identity()),

          Row(children: [

            const Text('Rotate with compass'),

            Switch(value: rotateWithCompass, onChanged: (v) => setState(() => rotateWithCompass = v)),

          ]),

          IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Clear border', onPressed: clearBorder),

        ],

      ),

      body: LayoutBuilder(builder: (context, constraints) {

        final size = Size(constraints.maxWidth, constraints.maxHeight);

        final borderPx = _computeOffsets(size);

        final painter = FarmPainter(borderPoints: borderPx, partitions: partitionLines, pointsMeta: borderPointsLL);



        return GestureDetector(

          behavior: HitTestBehavior.opaque,

          onTapDown: (mode == EditMode.addTap || mode == EditMode.partition) ? (d) async {

            final pos = d.localPosition;

            final snapped = (snapEnabled && borderPx.isNotEmpty) ? _snapToNearest(pos, borderPx, snapThresholdPx) : pos;

            if (mode == EditMode.addTap) {

              await addTapPoint(size, snapped);

            } else if (mode == EditMode.partition) {

              setState(() {

                if (splitP1 == null) {

                  splitP1 = snapped;

                } else {

                  splitP2 = snapped;

                  partitionLines.add([splitP1!, splitP2!]);

                  splitP1 = null;

                  splitP2 = null;

                }

              });

            }

          } : null,

          child: Stack(children: [

            InteractiveViewer(

              transformationController: tc,

              minScale: 0.2,

              maxScale: 8,

              panEnabled: true,

              scaleEnabled: true,

              child: CustomPaint(size: size, painter: painter),

            ),

            // compass widget

            Positioned(right: 12, top: 12, child: _Compass(heading: heading)),

            // GPS quality chip

            if (lastAccuracy != null)

              Positioned(left: 12, bottom: 90, child: Chip(label: Text('GPS: ${lastAccuracy!.toStringAsFixed(1)} m • $lastStability'))),

            if (mode == EditMode.partition && splitP1 != null)

              Positioned(left: splitP1!.dx - 8, top: splitP1!.dy - 8, child: const Icon(Icons.my_location, size: 16)),

          ]),

        );

      }),

      bottomNavigationBar: _toolbar(),

    );

  }



  Widget _toolbar() {

    final isTap = mode == EditMode.addTap;

    final isGPS = mode == EditMode.addGPS;

    final isPartition = mode == EditMode.partition;

    return SafeArea(

      child: Padding(

        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),

        child: Wrap(spacing: 8, runSpacing: 8, children: [

          FilterChip(label: const Text('Tap Mode'), selected: isTap, onSelected: (_) => setState(() => mode = EditMode.addTap)),

          FilterChip(label: const Text('GPS Mode'), selected: isGPS, onSelected: (_) => setState(() => mode = EditMode.addGPS)),

          FilterChip(label: const Text('Partition'), selected: isPartition, onSelected: (_) => setState(() => mode = EditMode.partition)),

          ElevatedButton.icon(icon: const Icon(Icons.add_location_alt_outlined), label: const Text('Add GPS Point'), onPressed: isGPS ? () {

            final rb = context.findRenderObject() as RenderBox?;

            final size = rb?.size ?? const Size(400, 800);

            addGPSPoint(size);

          } : null),

          ElevatedButton.icon(icon: const Icon(Icons.touch_app_outlined), label: const Text('Add Tap Point'), onPressed: isTap ? () {

            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tap on canvas to place point.')));

          } : null),

          FilterChip(label: const Text('Snap'), selected: snapEnabled, onSelected: (v) => setState(() => snapEnabled = v)),

        ]),

      ),

    );

  }

}



class _Compass extends StatelessWidget {

  final double? heading;

  const _Compass({this.heading});

  @override

  Widget build(BuildContext context) {

    final h = heading;

    return Card(elevation: 2, child: Padding(padding: const EdgeInsets.all(8.0), child: Row(mainAxisSize: MainAxisSize.min, children: [

      const Icon(Icons.explore, size: 18),

      const SizedBox(width: 6),

      Text(h == null ? '--°' : '${h.toStringAsFixed(0)}°'),

    ])));

  }

}