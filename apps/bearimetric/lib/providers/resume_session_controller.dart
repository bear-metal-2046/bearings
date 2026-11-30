import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearimetric/data/resume_session_store.dart';
import 'package:bearimetric/models/resume_scouting_session.dart';
import 'package:bearimetric/models/scouting_session.dart';

class ResumeSessionController {
  ResumeSessionController(this._store);

  static const _saveDebounce = Duration(milliseconds: 300);

  final ResumeSessionStore _store;
  Timer? _timer;
  ResumeScoutingSession? _latest;

  void capture(ScoutingSession session, String phasePath) {
    if (!ResumeScoutingSession.supportedPhasePaths.contains(phasePath) ||
        !session.isConfigured) {
      return;
    }
    _latest = ResumeScoutingSession.fromSession(
      session: session,
      phasePath: phasePath,
      lastActiveAt: DateTime.now(),
    );
    _scheduleSave();
  }

  void touch() {
    final latest = _latest;
    if (latest == null) return;
    _latest = latest.copyWith(lastActiveAt: DateTime.now());
    _scheduleSave();
  }

  Future<void> saveNow() async {
    _timer?.cancel();
    _timer = null;
    final latest = _latest;
    if (latest == null) return;
    _latest = latest.copyWith(lastActiveAt: DateTime.now());
    await _store.save(_latest!);
  }

  Future<void> clear() async {
    _timer?.cancel();
    _timer = null;
    _latest = null;
    await _store.clear();
  }

  Future<void> clearSubmittedMatch({
    required String eventKey,
    required int matchNumber,
    required int positionIndex,
  }) async {
    final latest = _latest;
    if (latest == null ||
        latest.event.key != eventKey ||
        latest.matchNumber != matchNumber ||
        latest.position.posIndex != positionIndex) {
      return;
    }

    _timer?.cancel();
    _timer = null;
    _latest = null;
    await _store.clear();
  }

  void _scheduleSave() {
    _timer?.cancel();
    _timer = Timer(_saveDebounce, () {
      _timer = null;
      final latest = _latest;
      if (latest != null) unawaited(_store.save(latest));
    });
  }
}

final resumeSessionControllerProvider = Provider<ResumeSessionController>(
  (ref) => ResumeSessionController(ref.watch(resumeSessionStoreProvider)),
);
