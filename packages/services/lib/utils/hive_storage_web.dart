import 'package:hive_ce_flutter/adapters.dart';

Future<void> initializeHiveStorage({bool migrateLegacyDocuments = false}) =>
    Hive.initFlutter();
