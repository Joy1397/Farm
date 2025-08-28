import 'package:farm/farm_models.dart';
import 'package:isar/isar.dart';




class FarmRepository {

  final Isar isar;

  FarmRepository(this.isar);



  // Groups

  Future<Group> ensureGroup(String name, {String category = 'user', String? icon}) async {

    final existing = await isar.groups.filter().nameEqualTo(name).findFirst();

    if (existing != null) return existing;

    final g = Group()..name = name..category = category..icon = icon;

    final id = await isar.writeTxn(() => isar.groups.put(g));

    g.id = id;

    return g;

  }



  Future<void> deleteGroup(int id) async {

    await isar.writeTxn(() async {

      await isar.farmPoints.filter().groupIdEqualTo(id).deleteAll();

      await isar.groups.delete(id);

    });

  }



  // Points

  Future<int> getNextSeq(int groupId) async {

    final last = await isar.farmPoints.filter().groupIdEqualTo(groupId).sortBySeqDesc().findFirst();

    return (last?.seq ?? 0) + 1;

  }



  Future<int> addPoint(FarmPoint p) async {

    return await isar.writeTxn(() => isar.farmPoints.put(p));

  }



  Future<List<FarmPoint>> getPointsByGroup(int groupId, {bool ordered = true}) {

    final q = isar.farmPoints.filter().groupIdEqualTo(groupId);

    return ordered ? q.sortBySeq().findAll() : q.findAll();

  }



  Future<void> updatePoint(FarmPoint p) async {

    await isar.writeTxn(() => isar.farmPoints.put(p));

  }

}