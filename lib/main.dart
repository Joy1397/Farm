// lib/main.dart

import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:share_plus/share_plus.dart';
import 'package:async/async.dart';

part 'main.g.dart';

/// ================= ISAR MODELS =================

@collection
class FarmProperty {
  Id id = Isar.autoIncrement;
  late String name; // e.g. "My Farm"
  late String kind; // "mapped" | "unmapped"
  DateTime createdAt = DateTime.now();
  late String address; // farm address (editable, auto-derived)
  late String direction; // direction to reach (editable)
  late String googleLocation; // Google location (lat,lon as string)
}

@collection
class FarmPoint {
  Id id = Isar.autoIncrement;
  late double lat;
  late double lon;
  late String type; // "border" | "partition" | "landmark"
  String? label; // point name
  DateTime createdAt = DateTime.now();
}

@collection
class EventLog {
  Id id = Isar.autoIncrement;
  late String description;
  DateTime date = DateTime.now();
}

/// ================= APP =================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationDocumentsDirectory();
  final isar = await Isar.open([
    FarmPropertySchema,
    FarmPointSchema,
    EventLogSchema,
  ], directory: dir.path);
  runApp(MyApp(isar: isar));
}

class MyApp extends StatelessWidget {
  final Isar isar;
  const MyApp({super.key, required this.isar});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Farm Mapper',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF4CAF50),
        useMaterial3: true,
      ),
      home: HomeScreen(isar: isar),
    );
  }
}

/// ================= HOME SCREEN =================

class HomeScreen extends StatefulWidget {
  final Isar isar;
  const HomeScreen({super.key, required this.isar});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    _loadPropertyAndPoints();
  }

  Future<void> _loadPropertyAndPoints() async {
    // Load the first property (if any)
    final prop = await widget.isar.farmPropertys.where().findFirst();
    setState(() {
      property = prop;
    });
    await _reloadPoints();
  }

  int selectedIndex = 0; // 0 map, 1 diary, 2 list
  FarmProperty? property;
  List<FarmPoint> _points = [];

  // Map view
  final TransformationController _viewTc = TransformationController();
  double mapRotationRad = 0.0;
  double mapScale = 1.0;
  double _initialScale = 1.0;
  double _initialRotation = 0.0;

  // GPS state
  bool gpsEnabled = false;
  double? currentAccuracy;
  double? bestAccuracy;
  String stabilityLabel = 'bad';
  StreamSubscription<Position>? _gpsSub;

  // Property setup dialog
  Future<void> _promptProperty({bool firstTime = false}) async {
    String kind = property?.kind ?? 'mapped';
    final nameController = TextEditingController(text: property?.name ?? '');
    final addressController = TextEditingController(
      text: property?.address ?? '',
    );
    final directionController = TextEditingController(
      text: property?.direction ?? '',
    );
    final googleLocationController = TextEditingController(
      text: property?.googleLocation ?? '',
    );

    await showDialog(
      context: context,
      barrierDismissible: !firstTime,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Property setup'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Property name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: kind,
                  decoration: const InputDecoration(labelText: 'Property type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'mapped',
                      child: Text('Mapped (draw on canvas)'),
                    ),
                    DropdownMenuItem(
                      value: 'unmapped',
                      child: Text('Unmapped (Google location only)'),
                    ),
                  ],
                  onChanged: (v) => kind = v ?? 'mapped',
                  isExpanded: true,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: addressController,
                  decoration: const InputDecoration(
                    labelText: 'Farm address (auto, editable)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: directionController,
                  decoration: const InputDecoration(
                    labelText: 'Direction to reach (editable)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: googleLocationController,
                  decoration: const InputDecoration(
                    labelText: 'Google location (lat,lon, editable)',
                  ),
                ),
                const SizedBox(height: 8),
                Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              final text =
                                  'Google Location: ${googleLocationController.text}\nAddress: ${addressController.text}\nDirection: ${directionController.text}';
                              Share.share(
                                text,
                                subject: 'Farm Property Details',
                              );
                            },
                            child: const Text('Share'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final perm = await Geolocator.requestPermission();
                              if (perm == LocationPermission.denied ||
                                  perm == LocationPermission.deniedForever) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Location permission denied.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final pos = await Geolocator.getCurrentPosition();
                              googleLocationController.text =
                                  '${pos.latitude},${pos.longitude}';
                              if (addressController.text.trim().isEmpty) {
                                try {
                                  final placemarks =
                                      await placemarkFromCoordinates(
                                        pos.latitude,
                                        pos.longitude,
                                      );
                                  if (placemarks.isNotEmpty) {
                                    final place = placemarks.first;
                                    addressController.text =
                                        [
                                              place.name,
                                              place.street,
                                              place.locality,
                                              place.postalCode,
                                              place.country,
                                            ]
                                            .whereType<String>()
                                            .where((e) => e.isNotEmpty)
                                            .join(', ');
                                  } else {
                                    addressController.text =
                                        'Lat: ${pos.latitude}, Lon: ${pos.longitude}';
                                  }
                                } catch (e) {
                                  addressController.text =
                                      'Lat: ${pos.latitude}, Lon: ${pos.longitude}';
                                }
                              }
                            },
                            child: const Text('Google locn'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 180,
                          child: ElevatedButton(
                            onPressed: () {
                              FocusScope.of(ctx).requestFocus(FocusNode());
                            },
                            child: const Text('Edit'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (firstTime)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'You can edit this later from the menu.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (!firstTime)
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            TextButton(
              onPressed: () async {
                final name = nameController.text.trim().isEmpty
                    ? 'My Property'
                    : nameController.text.trim();
                final address = addressController.text.trim();
                final direction = directionController.text.trim();
                final googleLocation = googleLocationController.text.trim();
                final p = property ?? FarmProperty();
                p.name = name;
                p.kind = kind;
                p.address = address;
                p.direction = direction;
                p.googleLocation = googleLocation;
                await widget.isar.writeTxn(() async {
                  await widget.isar.farmPropertys.put(p);
                });
                property = p;
                if (mounted) Navigator.pop(ctx);
                setState(() {});
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deletePropertyAndData() async {
    if (property == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete property'),
        content: const Text(
          'This will delete the property and all saved points. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await widget.isar.writeTxn(() async {
      await widget.isar.farmPoints.where().deleteAll();
      if (property != null)
        await widget.isar.farmPropertys.delete(property!.id);
    });
    property = null;
    setState(() {});
  }

  Future<void> _ensureLocationPermission() async {
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse)
      return;
    await Geolocator.requestPermission();
  }

  Future<void> _addGpsPoint() async {
    await _ensureLocationPermission();

    List<Position> positions = [];

    // subscribe to GPS updates

    _gpsSub =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
          ),
        ).listen((pos) {
          setState(() {
            positions.add(pos);

            currentAccuracy = pos.accuracy;

            if (bestAccuracy == null ||
                (currentAccuracy != null && currentAccuracy! < bestAccuracy!)) {
              bestAccuracy = currentAccuracy;
            }

            // crude stability: rolling spread in last few readings

            if (positions.length >= 3) {
              final ref = positions.last;

              double spread = 0;

              for (final p in positions.skip(max(0, positions.length - 5))) {
                spread += Geolocator.distanceBetween(
                  ref.latitude,
                  ref.longitude,
                  p.latitude,
                  p.longitude,
                );
              }

              spread /= min(positions.length, 5);

              stabilityLabel = spread < 1.5
                  ? 'good'
                  : (spread < 4 ? 'ok' : 'bad');
            }
          });
        });

    String pointLabel = 'P${DateTime.now().millisecondsSinceEpoch % 10000}';

    String pointType = 'border'; // default

    // dialog immediately; shows live accuracy

    final action = await showDialog<String>(
      context: context,

      barrierDismissible: false,

      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setD) {
            final cur = currentAccuracy ?? 999;

            final best = bestAccuracy ?? cur;

            final curColor = cur < 5
                ? Colors.green
                : (cur <= 10 ? Colors.orange : Colors.red);

            return AlertDialog(
              title: const Text('Add GPS point'),

              content: Column(
                mainAxisSize: MainAxisSize.min,

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Text(
                    'Current: ${cur.toStringAsFixed(1)} m',
                    style: TextStyle(color: curColor),
                  ),

                  Text('Best:    ${best.toStringAsFixed(1)} m'),

                  const SizedBox(height: 8),

                  Text('Stability: $stabilityLabel'),

                  const SizedBox(height: 8),

                  TextField(
                    decoration: const InputDecoration(labelText: 'Point label'),

                    controller: TextEditingController(text: pointLabel),

                    onChanged: (v) =>
                        pointLabel = v.trim().isEmpty ? pointLabel : v.trim(),
                  ),

                  const SizedBox(height: 8),

                  DropdownButtonFormField<String>(
                    value: pointType,

                    decoration: const InputDecoration(labelText: 'Type'),

                    items: const [
                      DropdownMenuItem(value: 'border', child: Text('Border')),

                      DropdownMenuItem(
                        value: 'landmark',
                        child: Text('Landmark'),
                      ),

                      // Partition disabled for now
                    ],

                    onChanged: (v) => setD(() => pointType = v ?? 'border'),
                  ),

                  const SizedBox(height: 8),

                  if (cur > 10)
                    const Text(
                      '⚠ GPS accuracy is poor (>10 m). You can wait or proceed.',
                      style: TextStyle(color: Colors.red),
                    ),
                ],
              ),

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'cancel'),
                  child: const Text('Cancel'),
                ),

                TextButton(
                  onPressed: () => setD(() {}),
                  child: const Text('Wait'),
                ),

                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    await _gpsSub?.cancel();

    setState(() => gpsEnabled = false);

    if (action != 'save') return;

    // choose the best reading we got

    final pos = positions.isEmpty
        ? null
        : positions.reduce((a, b) => a.accuracy <= b.accuracy ? a : b);

    if (pos == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('No GPS fix to save.')));
      }

      return;
    }

    final pt = FarmPoint()
      ..lat = pos.latitude
      ..lon = pos.longitude
      ..type = pointType
      ..label = pointLabel;

    await widget.isar.writeTxn(() async {
      await widget.isar.farmPoints.put(pt);
    });

    await _reloadPoints();

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Point saved.')));
    }
  }

  void _stopGps() async {
    await _gpsSub?.cancel();

    setState(() => gpsEnabled = false);
  }

  Future<void> _reloadPoints() async {
    _points = await widget.isar.farmPoints.where().findAll();
    setState(() {});
  }

  /// ============ UI helpers ============

  // bbox of lat/lon points

  Rect _bboxLatLon(List<FarmPoint> pts) {
    if (pts.isEmpty) return const Rect.fromLTWH(0, 0, 1, 1);

    double minLat = pts.map((e) => e.lat).reduce(min);

    double maxLat = pts.map((e) => e.lat).reduce(max);

    double minLon = pts.map((e) => e.lon).reduce(min);

    double maxLon = pts.map((e) => e.lon).reduce(max);

    const pad = 1e-6;

    if (minLat == maxLat) {
      minLat -= pad;
      maxLat += pad;
    }

    if (minLon == maxLon) {
      minLon -= pad;
      maxLon += pad;
    }

    return Rect.fromLTRB(minLon, minLat, maxLon, maxLat);
  }

  // lat/lon -> pixel fitter (preserves aspect, centers drawing)

  Offset Function(double, double) llFitter(Size size, {double padding = 24}) {
    final b = _bboxLatLon(_points);

    final innerW = max(1.0, size.width - 2 * padding);

    final innerH = max(1.0, size.height - 2 * padding);

    final s = min(innerW / b.width, innerH / b.height); // uniform scale

    final drawW = b.width * s, drawH = b.height * s;

    final ox = padding + (innerW - drawW) / 2,
        oy = padding + (innerH - drawH) / 2;

    return (lat, lon) {
      final nx = (lon - b.left) * s;

      final ny = (b.bottom - lat) * s; // top-down Y

      return Offset(ox + nx, oy + ny);
    };
  }

  Widget _accBar(double acc) {
    final color = acc < 5
        ? Colors.green
        : (acc <= 10 ? Colors.orange : Colors.red);

    final h = (acc <= 20) ? (10 + (20 - acc) * 3) : 10; // 10..70 px

    return Container(width: 10, height: h.toDouble(), color: color);
  }

  Widget _stabBar(String s) {
    final color = (s == 'good')
        ? Colors.green
        : (s == 'ok' ? Colors.orange : Colors.red);

    return Container(width: 44, height: 10, color: color);
  }

  Future<void> _onSearchPressed() async {
    final qCtrl = TextEditingController();

    final res = await showDialog<String>(
      context: context,

      builder: (ctx) => AlertDialog(
        title: const Text('Search points'),

        content: TextField(
          controller: qCtrl,
          decoration: const InputDecoration(hintText: 'type or label'),
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),

          TextButton(
            onPressed: () => Navigator.pop(ctx, qCtrl.text.trim()),
            child: const Text('Search'),
          ),
        ],
      ),
    );

    if (res == null || res.isEmpty) return;

    final q = res.toLowerCase();

    final all = await widget.isar.farmPoints.where().findAll();

    final matches = all
        .where(
          (p) =>
              (p.type.toLowerCase().contains(q)) ||
              ((p.label ?? '').toLowerCase().contains(q)),
        )
        .toList();

    if (!mounted) return;

    showDialog(
      context: context,

      builder: (_) => AlertDialog(
        title: Text('Results (${matches.length})'),

        content: SizedBox(
          width: 320,
          height: 300,

          child: ListView.builder(
            itemCount: matches.length,

            itemBuilder: (_, i) {
              final p = matches[i];

              return ListTile(
                leading: const Icon(Icons.place_outlined),

                title: Text(p.label ?? p.type),

                subtitle: Text(
                  '${p.type} • (${p.lat.toStringAsFixed(6)}, ${p.lon.toStringAsFixed(6)})',
                ),
              );
            },
          ),
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  int? _highlightedPointId;
  CancelableOperation? _blinkToken;
  Future<void> _blinkPoint(int pointId) async {
    _blinkToken?.cancel();
    _blinkToken = CancelableOperation.fromFuture(
      Future.delayed(const Duration(minutes: 1)),
      onCancel: () {
        setState(() {
          _highlightedPointId = null;
        });
      },
    );
    setState(() {
      _highlightedPointId = pointId;
    });
    await _blinkToken?.value;
    setState(() {
      _highlightedPointId = null;
    });
  }

  /// ============ BUILD ============

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(property?.name ?? 'My Property'),

        actions: [
          IconButton(
            onPressed: () {
              /* TODO: filters later */
            },
            icon: const Icon(Icons.filter_list),
          ),

          IconButton(
            onPressed: _onSearchPressed,
            icon: const Icon(Icons.search),
          ),

          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'gps') {
                gpsEnabled ? _stopGps() : _addGpsPoint(); // toggle via add flow
              } else if (v == 'prop') {
                await _promptProperty();
              } else if (v == 'delete') {
                await _deletePropertyAndData();
              } else if (v == 'resetView') {
                setState(() {
                  mapRotationRad = 0.0;
                  _viewTc.value = Matrix4.identity();
                });
              }
            },

            itemBuilder: (ctx) => const [
              PopupMenuItem(
                value: 'gps',
                child: Text('Add GPS point (enable)'),
              ),

              PopupMenuItem(value: 'prop', child: Text('Edit Property')),

              PopupMenuItem(value: 'delete', child: Text('Delete Property')),

              PopupMenuItem(value: 'resetView', child: Text('Reset View')),
            ],
          ),
        ],

        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),

          child: Container(
            width: double.infinity,

            color: Colors.grey[100],

            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),

            child: Row(
              children: [
                const Expanded(child: Text('🌤️ Weather: --°')),

                if (gpsEnabled)
                  Row(
                    children: [
                      _accBar((bestAccuracy ?? currentAccuracy ?? 999)),

                      const SizedBox(width: 6),

                      _stabBar(stabilityLabel),
                    ],
                  )
                else
                  const Text('GPS Off', style: TextStyle(color: Colors.red)),

                const SizedBox(width: 8),

                const SizedBox(
                  width: 40,
                ), // visual space under compass (top-right)
              ],
            ),
          ),
        ),
      ),

      body: IndexedStack(
        index: selectedIndex,

        children: [
          _mapView(),

          const Center(child: Text('Diary (coming soon)')),

          _listView(),
        ],
      ),

      bottomNavigationBar: BottomAppBar(
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.add_circle, size: 28),
              tooltip: 'Add GPS point',
              onPressed: _addGpsPoint,
            ),

            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Reload',
              onPressed: () async {
                await _reloadPoints();
              },
            ),

            const Spacer(),

            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'settings') {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Settings coming soon')),
                  );
                }
              },

              itemBuilder: (ctx) => const [
                PopupMenuItem(value: 'settings', child: Text('Settings')),
              ],
            ),
          ],
        ),
      ),

      // View selector row (simple & reliable)
      bottomSheet: null, // ensure not used

      persistentFooterButtons: [
        TextButton(
          onPressed: () => setState(() => selectedIndex = 0),
          child: Text(
            'Map',
            style: TextStyle(
              color: selectedIndex == 0 ? Colors.black : Colors.grey,
            ),
          ),
        ),

        TextButton(
          onPressed: () => setState(() => selectedIndex = 1),
          child: Text(
            'Diary',
            style: TextStyle(
              color: selectedIndex == 1 ? Colors.black : Colors.grey,
            ),
          ),
        ),

        TextButton(
          onPressed: () => setState(() => selectedIndex = 2),
          child: Text(
            'List',
            style: TextStyle(
              color: selectedIndex == 2 ? Colors.black : Colors.grey,
            ),
          ),
        ),
      ],
    );
  }

  /// ====== Views ======

  Widget _mapView() {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (property?.kind == 'unmapped') {
          return const Center(
            child: Text(
              'This property is Unmapped. Use menu → Edit Property to switch to Mapped.',
            ),
          );
        }
        if (_points.isEmpty) {
          return const Center(
            child: Text('No points yet. Use + to add GPS point.'),
          );
        }
        final toPx = llFitter(size);
        final ptsPx = _points.map((p) => toPx(p.lat, p.lon)).toList();
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onScaleStart: (details) {
                  _initialRotation = mapRotationRad;
                  _initialScale = mapScale;
                },
                onScaleUpdate: (details) {
                  setState(() {
                    mapRotationRad = _initialRotation + details.rotation;
                    mapScale = (_initialScale * details.scale).clamp(0.4, 8.0);
                  });
                },
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: CustomPaint(
                    size: size,
                    painter: _TransformedBorderPainter(
                      ptsPx,
                      _points,
                      mapScale,
                      mapRotationRad,
                      size,
                      _highlightedPointId, // <-- highlight argument
                    ),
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
      },
    );
  }

  Widget _listView() {
    String selectedGroup = 'border';
    final groups = ['border', 'landmark'];
    return StatefulBuilder(
      builder: (ctx, setD) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Text('Group:'),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: selectedGroup,
                    items: groups
                        .map(
                          (g) => DropdownMenuItem(
                            value: g,
                            child: Text(g[0].toUpperCase() + g.substring(1)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => selectedGroup = v);
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<FarmPoint>>(
                future: widget.isar.farmPoints.where().findAll(),
                builder: (ctx, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final pts = (snap.data ?? [])
                      .where((p) => p.type == selectedGroup)
                      .toList();
                  if (pts.isEmpty)
                    return const Center(child: Text('No points saved yet'));
                  return ListView.separated(
                    itemCount: pts.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = pts[i];
                      return ListTile(
                        leading: const Icon(Icons.place_outlined),
                        title: Text(p.label ?? p.type),
                        subtitle: Text(
                          '${p.type} • (${p.lat.toStringAsFixed(6)}, ${p.lon.toStringAsFixed(6)})',
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'show') {
                              setState(
                                () => selectedIndex = 0,
                              ); // Switch to map tab
                              await _blinkPoint(p.id); // Highlight the point
                            } else if (v == 'delete') {
                              await widget.isar.writeTxn(() async {
                                await widget.isar.farmPoints.delete(p.id);
                              });
                              setState(() {});
                            } else if (v == 'rename') {
                              final ctrl = TextEditingController(
                                text: p.label ?? '',
                              );
                              final res = await showDialog<String>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Rename point'),
                                  content: TextField(
                                    controller: ctrl,
                                    decoration: const InputDecoration(
                                      labelText: 'New label',
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('Cancel'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, ctrl.text.trim()),
                                      child: const Text('Save'),
                                    ),
                                  ],
                                ),
                              );
                              if (res != null && res.isNotEmpty) {
                                await widget.isar.writeTxn(() async {
                                  p.label = res;
                                  await widget.isar.farmPoints.put(p);
                                });
                                setState(() {});
                              }
                            }
                          },
                          itemBuilder: (ctx) => const [
                            PopupMenuItem(
                              value: 'show',
                              child: Text('Show on map'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete point'),
                            ),
                            PopupMenuItem(
                              value: 'rename',
                              child: Text('Rename point'),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// ================= PAINTERS =================

class _TransformedBorderPainter extends CustomPainter {
  final List<Offset> pts;
  final List<FarmPoint> meta;
  final double scale;
  final double rotation;
  final Size size;
  final int? highlightedId;

  _TransformedBorderPainter(
    this.pts,
    this.meta,
    this.scale,
    this.rotation,
    this.size, [
    this.highlightedId,
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = Colors.lightGreen.shade50;
    canvas.drawRect(Offset.zero & size, bg);
    if (pts.isEmpty) return;
    canvas.save();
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
  bool shouldRepaint(covariant _TransformedBorderPainter old) =>
      old.pts != pts ||
      old.meta != meta ||
      old.scale != scale ||
      old.rotation != rotation ||
      old.highlightedId != highlightedId;
}

class CompassRose extends StatelessWidget {
  final double angleRad; // rotate with map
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

    // Red North arrow

    final red = Paint()..color = Colors.red;

    final north = Path()
      ..moveTo(0, -r * 0.9)
      ..lineTo(r * 0.18, -r * 0.35)
      ..lineTo(-r * 0.18, -r * 0.35)
      ..close();

    canvas.drawPath(north, red);

    // Black South arrow

    final black = Paint()..color = Colors.black87;

    final south = Path()
      ..moveTo(0, r * 0.9)
      ..lineTo(r * 0.18, r * 0.35)
      ..lineTo(-r * 0.18, r * 0.35)
      ..close();

    canvas.drawPath(south, black);

    // Ticks + labels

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
