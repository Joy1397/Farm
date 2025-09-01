import 'package:isar/isar.dart';
part 'farm_property.g.dart';

@collection
class FarmProperty {
  Id id = Isar.autoIncrement;
  late String name;
  late String kind;
  DateTime createdAt = DateTime.now();
  late String address;
  late String direction;
  late String googleLocation;
}
