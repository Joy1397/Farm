import 'package:isar/isar.dart';
part 'farm_property.g.dart';

@collection
class FarmProperty {
  Id id = Isar.autoIncrement;
  late String name;
  String kind = '';
  DateTime createdAt = DateTime.now();
  String address = '';
  String direction = '';
  String googleLocation = '';
}
