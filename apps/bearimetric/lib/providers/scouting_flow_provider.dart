import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearimetric/data/upload_queue.dart';
import 'package:bearimetric/models/scouting_session.dart';
import 'package:bearimetric/providers/resume_session_controller.dart';
import 'package:bearimetric/services/scout_upload_service.dart';
import 'package:bearimetric/store/strat_state.dart';

import 'scouting_providers.dart';

class ScoutingFlowController {
  final Ref _ref;
  final List<DateTime> _nextMatchTapTimes = <DateTime>[];

  ScoutingFlowController(this._ref);

  bool shouldWarnForRapidNextMatchTaps() {
    final now = DateTime.now();
    _nextMatchTapTimes.removeWhere(
      (time) => now.difference(time) > const Duration(seconds: 5),
    );
    _nextMatchTapTimes.add(now);
    return _nextMatchTapTimes.length >= 3;
  }

  bool markCurrentMatchForUpload() {
    final session = _ref.read(scoutingSessionProvider);
    if (session.event?.key == trainingEventKey) return false;
    final eventKey = session.event?.key;
    final matchNumber = session.matchNumber;
    final pos = session.position?.posIndex;
    if (eventKey == null || matchNumber == null || pos == null) return false;

    final data = _ref
        .read(matchFormStoreProvider)
        .load(eventKey, matchNumber, pos);
    if (data == null) return false;

    _ref.read(uploadQueueProvider.notifier).enqueue(data.id);
    unawaited(
      _ref
          .read(resumeSessionControllerProvider)
          .clearSubmittedMatch(
            eventKey: eventKey,
            matchNumber: matchNumber,
            positionIndex: pos,
          ),
    );
    return true;
  }

  bool markCurrentStratForUpload() {
    if (_ref.read(scoutingSessionProvider).event?.key == trainingEventKey) {
      return false;
    }
    final identity = _ref
        .read(scoutingSessionProvider.notifier)
        .createMatchIdentity();
    if (identity == null) return false;

    final stratDoc = loadStratFormDataForIdentity(identity);
    if (stratDoc == null) return false;

    _ref.read(uploadQueueProvider.notifier).enqueue(stratDoc.id);
    return true;
  }

  bool nextMatch() {
    final isTrainingMode =
        _ref.read(scoutingSessionProvider).event?.key == trainingEventKey;
    markCurrentMatchForUpload();
    markCurrentStratForUpload();
    if (!isTrainingMode) {
      unawaited(_ref.read(scoutUploadServiceProvider).drainIfOnline());
    }
    _ref.read(scoutingSessionProvider.notifier).nextMatch();
    _captureNextMatchForResume();
    return true;
  }

  bool previousMatch() {
    final current = _ref.read(scoutingSessionProvider).matchNumber;
    if (current == null || current <= 1) return false;

    final isTrainingMode =
        _ref.read(scoutingSessionProvider).event?.key == trainingEventKey;
    markCurrentMatchForUpload();
    markCurrentStratForUpload();
    if (!isTrainingMode) {
      unawaited(_ref.read(scoutUploadServiceProvider).drainIfOnline());
    }
    _ref.read(scoutingSessionProvider.notifier).previousMatch();
    _captureNextMatchForResume();
    return true;
  }

  void _captureNextMatchForResume() {
    final session = _ref.read(scoutingSessionProvider);
    if (session.position?.isStrategy ?? true) return;
    final eventKey = session.event?.key;
    final matchNumber = session.matchNumber;
    if (eventKey == null || matchNumber == null) return;

    final scheduledMatches = _ref.read(matchesProvider(eventKey)).asData?.value;
    if (scheduledMatches == null ||
        !scheduledMatches.any((match) => match.matchNumber == matchNumber)) {
      unawaited(_ref.read(resumeSessionControllerProvider).clear());
      return;
    }

    _ref.read(resumeSessionControllerProvider).capture(session, '/match/auto');
  }
}

final scoutingFlowControllerProvider = Provider<ScoutingFlowController>(
  (ref) => ScoutingFlowController(ref),
);
