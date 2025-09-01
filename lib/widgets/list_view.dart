import 'package:flutter/material.dart';
import '../models/farm_point.dart';

class ListViewWidget extends StatelessWidget {
  final List<FarmPoint> points;
  final Function(FarmPoint, String) onMenuAction;
  final String selectedGroup;
  final List<String> groups;
  final Function(String) onGroupChanged;

  const ListViewWidget({
    super.key,
    required this.points,
    required this.onMenuAction,
    required this.selectedGroup,
    required this.groups,
    required this.onGroupChanged,
  });

  @override
  Widget build(BuildContext context) {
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
                  if (v != null) onGroupChanged(v);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: points.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final p = points[i];
              return ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(p.label ?? p.type),
                subtitle: Text(
                  '${p.type} • (${p.lat.toStringAsFixed(6)}, ${p.lon.toStringAsFixed(6)})',
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) => onMenuAction(p, v),
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(value: 'show', child: Text('Show on map')),
                    PopupMenuItem(value: 'delete', child: Text('Delete point')),
                    PopupMenuItem(value: 'rename', child: Text('Rename point')),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
