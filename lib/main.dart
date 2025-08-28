import 'package:farm/farm_models.dart';
import 'package:farm/farm_repository.dart';
import 'package:farm/farm_screen.dart';
import 'package:flutter/material.dart';

import 'package:isar/isar.dart';

import 'package:path_provider/path_provider.dart';

import 'package:provider/provider.dart';




void main() async {

  WidgetsFlutterBinding.ensureInitialized();

  final dir = await getApplicationDocumentsDirectory();

  final isar = await Isar.open(

    [GroupSchema, FarmPointSchema],

    directory: dir.path,

  );

  runApp(MyApp(isar: isar));

}



class MyApp extends StatelessWidget {

  final Isar isar;

  const MyApp({super.key, required this.isar});



  @override

  Widget build(BuildContext context) {

    

    return Provider<FarmRepository>(

      create: (_) => FarmRepository(isar),

      child: MaterialApp(

        debugShowCheckedModeBanner: false,

        title: 'Farm Mapper',

        theme: ThemeData(colorSchemeSeed: const Color(0xFF4CAF50), useMaterial3: true),

        home: const FarmScreen(),

      ),

    );

  }

}