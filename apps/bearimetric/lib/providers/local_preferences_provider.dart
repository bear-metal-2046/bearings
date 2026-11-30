import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearimetric/data/local_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) => prefs);
