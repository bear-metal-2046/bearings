import 'package:gamepack/gamepack.dart';
import 'package:grove/grove.dart';

import '../competition/competition_entities.dart';
import '../scouting/scout.dart';

part 'gamepack_entities.g.dart';

/// Reserved assignment key for Bearimetric's local-only practice mode.
const practiceGamePackKey = 'practice';

const gamePackReadPermission = 'gamepack.read';
const gamePackManagePermission = 'gamepack.manage';
const gamePackReportReadPermission = 'gamepack.report.read';
const gamePackSubmitPermission = 'gamepack.report.submit';
const gamePackCorrectPermission = 'gamepack.report.correct';

/// A library gamepack. Its document stays raw until a caller needs to use it,
/// so one unsupported or damaged document cannot prevent the library loading.
@GroveEntity('gamepack', version: 1)
class GamePack {
  GamePack({required this.id, required dynamic document})
    : document = _freeze(document);

  final String id;
  final dynamic document;

  String get name => document is Map && document['name'] is String
      ? document['name'] as String
      : 'Unnamed GamePack';

  late final GamePackDefinition definition = GamePackDefinition.fromJson(
    document,
  );
}

/// Authoring test data for a GamePack, stored separately from the pack itself
/// so scouting devices never sync test fixtures.
@GroveEntity('gamepack.fixture', version: 1)
class GamePackFixture {
  GamePackFixture({
    required this.id,
    required this.gamePack,
    required Json data,
  }) : data = _freeze(data) as Json;

  final String id;
  final EntityRef<GamePack> gamePack;
  final Json data;
}

@GroveEntity('gamepack.assignment', version: 1)
class EventGamePack {
  const EventGamePack({
    required this.id,
    required this.gamePack,
    this.practiceEvent,
  });

  /// The competition event key or [practiceGamePackKey].
  final String id;

  /// Null means the event has no GamePack assigned.
  final EntityRef<GamePack>? gamePack;

  /// Schedule source for the reserved practice assignment.
  final EntityRef<CompetitionEvent>? practiceEvent;
}

@GroveEntity('gamepack.report', version: 1, offlineMutable: true)
class GamePackReport {
  GamePackReport({
    required this.id,
    required this.event,
    this.match,
    this.team,
    required this.gamePack,
    this.station,
    required this.capturedAt,
    required Json answers,
    this.author,
    this.form,
    this.scout,
    this.supersedes,
    this.retracted,
    this.reason,
  }) : answers = _freeze(answers) as Json;

  final String id;
  final EntityRef<CompetitionEvent> event;
  final EntityRef<CompetitionMatch>? match;
  final EntityRef<CompetitionTeam>? team;
  final EntityRef<GamePack> gamePack;
  final int? station;
  final DateTime capturedAt;
  final Json answers;
  final String? author;
  final String? form;
  final EntityRef<Scout>? scout;
  final EntityRef<GamePackReport>? supersedes;
  final bool? retracted;
  final String? reason;

  String get formId => form ?? 'match';
  bool get isRetraction => retracted == true;

  CompetitionAlliance? allianceFor(CompetitionMatch match) => switch (station) {
    0 || 1 || 2 || 6 => match.red,
    3 || 4 || 5 || 7 => match.blue,
    _ => null,
  };

  bool hasSameSubject(GamePackReport other) =>
      event.id == other.event.id &&
      match?.id == other.match?.id &&
      team?.id == other.team?.id &&
      station == other.station &&
      gamePack.id == other.gamePack.id &&
      formId == other.formId;
}

/// Resolve the current heads while retaining the original immutable rows
/// for audit and provenance. Pass the complete history for the selected event.
Iterable<GamePackReport> activeGamePackReports(
  Iterable<GamePackReport> history,
) {
  final superseded = {
    for (final record in history)
      if (record.supersedes case final previous?) previous.id,
  };
  return history.where(
    (record) => !record.isRetraction && !superseded.contains(record.id),
  );
}

/// One immutable snapshot of the TBA payload used for match interpretation.
@GroveEntity('tba_match_revision', version: 1, serverManaged: true)
class TbaMatchRevision {
  TbaMatchRevision({
    required this.id,
    required this.event,
    required this.match,
    required this.observedAt,
    required this.sequence,
    required Json payload,
  }) : payload = _freeze(payload) as Json;

  final String id;
  final EntityRef<CompetitionEvent> event;
  final EntityRef<CompetitionMatch> match;
  final DateTime observedAt;
  final int sequence;
  final Json payload;
}

Object? _freeze(Object? value) => switch (value) {
  Map map => Map<String, dynamic>.unmodifiable(
    map.map((key, item) => MapEntry(key as String, _freeze(item))),
  ),
  List<dynamic> list => List.unmodifiable(list.map(_freeze)),
  _ => value,
};
