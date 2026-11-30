import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearimetric/models/resume_scouting_session.dart';
import 'package:bearimetric/providers/local_preferences_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const resumeSessionMaxAge = Duration(hours: 2);

class ResumeSessionStore {
  const ResumeSessionStore(this._preferences);

  static const storageKey = 'active_scouting_session_v1';

  final SharedPreferences _preferences;

  Future<void> save(ResumeScoutingSession session) {
    return _preferences.setString(storageKey, jsonEncode(session.toJson()));
  }

  Future<ResumeScoutingSession?> load() async {
    final raw = _preferences.getString(storageKey);
    if (raw == null) return null;

    try {
      return ResumeScoutingSession.fromJson(jsonDecode(raw));
    } on Object {
      await clear();
      return null;
    }
  }

  Future<void> clear() async {
    await _preferences.remove(storageKey);
  }

  static bool isWithinResumeWindow(
    DateTime lastActiveAt, {
    required DateTime now,
  }) {
    final age = now.toUtc().difference(lastActiveAt.toUtc());
    return !age.isNegative && age <= resumeSessionMaxAge;
  }
}

final resumeSessionStoreProvider = Provider<ResumeSessionStore>(
  (ref) => ResumeSessionStore(ref.watch(sharedPreferencesProvider)),
);
