import 'package:isar/isar.dart';
part 'event_log.g.dart';

@collection
class EventLog {
  Id id = Isar.autoIncrement;
  late String description;
  DateTime date = DateTime.now();
}
