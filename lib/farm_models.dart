import 'package:isar/isar.dart';

part 'farm_models.g.dart';



@collection

class Group {

  Id id = Isar.autoIncrement;

  late String name;       // e.g. "Border"

  late String category;   // system | user

  String? icon;

}



@collection

class FarmPoint {

  Id id = Isar.autoIncrement;



  @Index()

  late int seq;           // ordering in polygon



  // WGS84 degrees

  late double lat;

  late double lon;



  String? name;

  @Index(composite: [CompositeIndex('seq')])

  late int groupId;



  // metadata

  double? gpsAccuracy;    // meters

  String? gpsStability;   // "good"|"poor"|"manual"

  bool? gpsOverride;

  DateTime createdAt = DateTime.now();

}