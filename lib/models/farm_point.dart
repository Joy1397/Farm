import 'package:isar/isar.dart';
part 'farm_point.g.dart';

@collection
class FarmPoint {
  Id id = Isar.autoIncrement;
  late double lat;
  late double lon;
  late String type;
  String? label;
  DateTime createdAt = DateTime.now();
  late int propertyId;
}
