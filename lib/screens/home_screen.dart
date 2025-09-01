import 'package:flutter/material.dart';
import 'package:isar/isar.dart';
import 'package:geolocator/geolocator.dart';
import '../models/farm_property.dart';
import '../models/farm_point.dart';
import '../models/event_log.dart';
import '../widgets/map_view.dart';
import '../widgets/list_view.dart';
import '../widgets/compass_rose.dart';
import '../widgets/transformed_border_painter.dart';

class HomeScreen extends StatefulWidget {
  final Isar isar;
  const HomeScreen({super.key, required this.isar});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Offset? _lastFocalPoint;
  Offset mapOffset = Offset.zero;
  Offset _gestureStartOffset = Offset.zero;
  double _gestureStartScale = 1.0;
  Future<Position?> _getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return null;
    }
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return null;
      }
    }
    if (permission == LocationPermission.deniedForever) {
      return null;
    }
    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  Future<void> _showAddGpsPointDialog() async {
    String label = '';
    String type = 'border';
    double currentAccuracy = 13.8;
    double bestAccuracy = 13.8;
    String stability = 'bad';
    bool isPoorAccuracy = currentAccuracy > 10.0;
    final ctrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Add GPS point'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Current: ${currentAccuracy.toStringAsFixed(1)} m',
              style: TextStyle(
                color: isPoorAccuracy ? Colors.red : Colors.green,
              ),
            ),
            Text('Best:    ${bestAccuracy.toStringAsFixed(1)} m'),
            Text('Stability: $stability'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(labelText: 'Point label'),
              onChanged: (v) => label = v,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: type,
              items: groups
                  .map(
                    (g) =>
                        DropdownMenuItem(value: g, child: Text(capitalize(g))),
                  )
                  .toList(),
              onChanged: (v) => type = v ?? 'border',
              decoration: const InputDecoration(labelText: 'Type'),
            ),
            const SizedBox(height: 12),
            if (isPoorAccuracy)
              const Text(
                '⚠️ GPS accuracy is poor (>10 m).\nYou can wait or proceed.',
                style: TextStyle(color: Colors.red),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Wait'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == true && label.isNotEmpty) {
      Position? pos = await _getCurrentLocation();
      double lat = pos?.latitude ?? 0.0;
      double lon = pos?.longitude ?? 0.0;
      if (_selectedProperty == null) return;
      final newPoint = FarmPoint()
        ..lat = lat
        ..lon = lon
        ..type = type
        ..label = label
        ..createdAt = DateTime.now()
        ..propertyId = _selectedProperty!.id;
      await widget.isar.writeTxn(() async {
        await widget.isar.farmPoints.put(newPoint);
      });
      await _reloadPoints();
    }
  }

  // Helper to capitalize group names
  // You can move this to a utils file if needed
  String capitalize(String s) =>
      s.isNotEmpty ? s[0].toUpperCase() + s.substring(1) : s;
  int selectedIndex = 0;
  List<FarmProperty> _properties = [];
  FarmProperty? _selectedProperty;
  List<FarmPoint> _points = [];
  int? _highlightedPointId;
  String selectedGroup = 'border';
  final groups = ['border', 'landmark'];
  final TransformationController _viewTc = TransformationController();
  double mapRotationRad = 0.0;
  double _gestureStartRotation = 0.0;
  double mapScale = 1.0;
  final double _initialScale = 1.0;
  final double _initialRotation = 0.0;

  @override
  void initState() {
    super.initState();
    _loadPropertyAndPoints();
  }

  Future<void> _loadPropertyAndPoints() async {
    _properties = await widget.isar.farmPropertys.where().findAll();
    setState(() {
      if (_properties.isNotEmpty) {
        _selectedProperty ??= _properties.first;
      } else {
        _selectedProperty = null;
      }
    });
    await _reloadPoints();
  }

  Future<void> _reloadPoints() async {
    if (_selectedProperty != null) {
      _points = await widget.isar.farmPoints
          .filter()
          .propertyIdEqualTo(_selectedProperty!.id)
          .findAll();
    } else {
      _points = [];
    }
    setState(() {});
  }

  Future<void> _blinkPoint(int pointId) async {
    setState(() {
      _highlightedPointId = pointId;
    });
    await Future.delayed(const Duration(minutes: 1));
    setState(() {
      _highlightedPointId = null;
    });
  }

  Offset Function(double, double) llFitter(Size size, {double padding = 24}) {
    // Calculate bounding box
    final allPoints = _points;
    if (allPoints.isEmpty) {
      return (lat, lon) => Offset(size.width / 2, size.height / 2);
    }
    double minLat = allPoints.first.lat, maxLat = allPoints.first.lat;
    double minLon = allPoints.first.lon, maxLon = allPoints.first.lon;
    for (final p in allPoints) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final latSpan = maxLat - minLat;
    final lonSpan = maxLon - minLon;
    final w = size.width - 2 * padding;
    final h = size.height - 2 * padding;
    final scale = latSpan == 0 || lonSpan == 0
        ? 1.0
        : (latSpan / h > lonSpan / w ? h / latSpan : w / lonSpan);
    return (lat, lon) {
      final x = ((lon - minLon) * scale) + padding;
      final y = h - ((lat - minLat) * scale) + padding;
      return Offset(x, y);
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: _selectedProperty?.id,
                    hint: const Text('Select Property'),
                    items: _properties.map((prop) {
                      return DropdownMenuItem<int>(
                        value: prop.id,
                        child: Text(prop.name),
                      );
                    }).toList(),
                    onChanged: _properties.isEmpty
                        ? null
                        : (id) {
                            setState(() {
                              _selectedProperty = _properties.firstWhere(
                                (p) => p.id == id,
                              );
                            });
                            _reloadPoints();
                          },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Add Property',
                  onPressed: () async {
                    final nameCtrl = TextEditingController();
                    final result = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Add Property'),
                        content: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(labelText: 'Name'),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    if (result == true && nameCtrl.text.trim().isNotEmpty) {
                      final newProp = FarmProperty()
                        ..name = nameCtrl.text.trim();
                      await widget.isar.writeTxn(() async {
                        await widget.isar.farmPropertys.put(newProp);
                      });
                      await _loadPropertyAndPoints();
                      setState(() {
                        _selectedProperty = newProp;
                      });
                    }
                  },
                ),
              ],
            ),
            Row(
              children: [
                const Icon(Icons.wb_sunny, size: 18, color: Colors.orange),
                const SizedBox(width: 4),
                const Text(
                  'Weather: --°',
                  style: TextStyle(fontSize: 14, color: Colors.black54),
                ),
                const SizedBox(width: 16),
                const Text(
                  'GPS Off',
                  style: TextStyle(fontSize: 14, color: Colors.red),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.filter_alt_outlined, color: Colors.black),
            onPressed: () {
              // TODO: Add filter logic
            },
          ),
          IconButton(
            icon: const Icon(Icons.search, color: Colors.black),
            onPressed: () {
              // TODO: Add search logic
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.black),
            onSelected: (value) async {
              if (value == 'add_gps') {
                // Existing GPS point logic
                await _showAddGpsPointDialog();
              } else if (value == 'add_property') {
                // Add Property logic
                final nameCtrl = TextEditingController();
                final result = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Add Property'),
                    content: TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Name'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                if (result == true && nameCtrl.text.trim().isNotEmpty) {
                  final newProp = FarmProperty()..name = nameCtrl.text.trim();
                  await widget.isar.writeTxn(() async {
                    await widget.isar.farmPropertys.put(newProp);
                  });
                  await _loadPropertyAndPoints();
                }
              } else if (value == 'edit_property') {
                // Edit Property logic
                if (_selectedProperty != null) {
                  final nameCtrl = TextEditingController(
                    text: _selectedProperty!.name,
                  );
                  final result = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Edit Property'),
                      content: TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(labelText: 'Name'),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  );
                  if (result == true && nameCtrl.text.trim().isNotEmpty) {
                    _selectedProperty!.name = nameCtrl.text.trim();
                    await widget.isar.writeTxn(() async {
                      await widget.isar.farmPropertys.put(_selectedProperty!);
                    });
                    await _loadPropertyAndPoints();
                  }
                }
              } else if (value == 'delete_property') {
                // Delete Property logic
                if (_selectedProperty != null) {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Delete Property'),
                      content: const Text(
                        'Are you sure you want to delete this property? This cannot be undone.',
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
                  if (confirm == true) {
                    await widget.isar.writeTxn(() async {
                      await widget.isar.farmPropertys.delete(
                        _selectedProperty!.id,
                      );
                    });
                    await _loadPropertyAndPoints();
                    setState(() {
                      if (_properties.isNotEmpty) {
                        _selectedProperty = _properties.first;
                      } else {
                        _selectedProperty = null;
                      }
                    });
                  }
                }
              } else if (value == 'reset_view') {
                setState(() {
                  mapScale = _initialScale;
                  mapRotationRad = _initialRotation;
                  _viewTc.value = Matrix4.identity();
                });
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'add_gps',
                child: Text('Add GPS point (enable)'),
              ),
              const PopupMenuItem(
                value: 'add_property',
                child: Text('Add Property'),
              ),
              const PopupMenuItem(
                value: 'edit_property',
                child: Text('Edit Property'),
              ),
              const PopupMenuItem(
                value: 'delete_property',
                child: Text('Delete Property'),
              ),
              const PopupMenuItem(
                value: 'reset_view',
                child: Text('Reset View'),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: selectedIndex,
        children: [
          // Map tab
          (_selectedProperty != null)
              ? LayoutBuilder(
                  builder: (ctx, constraints) {
                    final size = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    final toPx = llFitter(size);
                    return GestureDetector(
                      onScaleStart: (details) {
                        _gestureStartRotation = mapRotationRad;
                        _gestureStartOffset = mapOffset;
                        _gestureStartScale = mapScale;
                        _lastFocalPoint = details.focalPoint;
                      },
                      onScaleUpdate: (details) {
                        setState(() {
                          mapScale = (_gestureStartScale * details.scale).clamp(
                            0.5,
                            5.0,
                          );
                          mapRotationRad =
                              _gestureStartRotation + details.rotation;
                          if (_lastFocalPoint != null) {
                            mapOffset += details.focalPoint - _lastFocalPoint!;
                          }
                          _lastFocalPoint = details.focalPoint;
                        });
                      },
                      child: MapView(
                        points: _points,
                        mapScale: mapScale,
                        mapRotationRad: mapRotationRad,
                        highlightedPointId: _highlightedPointId,
                        toPx: toPx,
                        size: size,
                        viewTc: _viewTc,
                        initialScale: _initialScale,
                        initialRotation: _initialRotation,
                        mapOffset: mapOffset,
                        onScaleUpdate: (scale) {
                          setState(() {
                            mapScale = scale;
                          });
                        },
                      ),
                    );
                  },
                )
              : const Center(
                  child: Text('No property selected'),
                ), // Map tab fallback
          // Diary tab
          const Center(child: Text('Diary (coming soon)')),
          // List tab
          (_selectedProperty != null)
              ? ListViewWidget(
                  points: _points
                      .where((p) => p.type == selectedGroup)
                      .toList(),
                  onMenuAction: (p, v) async {
                    if (v == 'show') {
                      setState(() => selectedIndex = 0);
                      await _blinkPoint(p.id);
                    } else if (v == 'delete') {
                      await widget.isar.writeTxn(() async {
                        await widget.isar.farmPoints.delete(p.id);
                      });
                      await _reloadPoints();
                    } else if (v == 'rename') {
                      final ctrl = TextEditingController(text: p.label ?? '');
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
                  selectedGroup: selectedGroup,
                  groups: groups,
                  onGroupChanged: (v) => setState(() => selectedGroup = v),
                )
              : const Center(
                  child: Text('No property selected'),
                ), // List tab fallback
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: selectedIndex,
        onTap: (i) => setState(() => selectedIndex = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.map), label: 'Map'),
          BottomNavigationBarItem(icon: Icon(Icons.book), label: 'Diary'),
          BottomNavigationBarItem(icon: Icon(Icons.list), label: 'List'),
        ],
      ),
      floatingActionButton: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FloatingActionButton(
            heroTag: 'add',
            onPressed: _showAddGpsPointDialog,
            child: const Icon(Icons.add),
          ),
          const SizedBox(width: 16),
          FloatingActionButton(
            heroTag: 'refresh',
            onPressed: _reloadPoints,
            child: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }
}
