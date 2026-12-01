// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'gamepack_entities.dart';

// **************************************************************************
// _GroveGenerator
// **************************************************************************

Json _GamePackToGroveJson(GamePack value) => {
  "id": value.id,
  "document": value.document,
};
GamePack _GamePackFromGroveJson(Json json) =>
    GamePack(id: json["id"] as String, document: json["document"]);

final gamePackEntity = EntityDescriptor<GamePack>(
  type: "gamepack",
  version: 1,
  offlineMutable: false,

  encode: _GamePackToGroveJson,
  decode: _GamePackFromGroveJson,
);

abstract final class GamePackFields {
  static const id = EntityField<GamePack, String>("id");
}

Json _GamePackFixtureToGroveJson(GamePackFixture value) => {
  "id": value.id,
  "gamePack": value.gamePack.id,
  "data": value.data.map((key, item) => MapEntry(key, item)),
};
GamePackFixture _GamePackFixtureFromGroveJson(Json json) => GamePackFixture(
  id: json["id"] as String,
  gamePack: EntityRef<GamePack>(json["gamePack"] as String),
  data: (json["data"] as Map).map((key, item) => MapEntry(key as String, item)),
);

final gamePackFixtureEntity = EntityDescriptor<GamePackFixture>(
  type: "gamepack.fixture",
  version: 1,
  offlineMutable: false,

  encode: _GamePackFixtureToGroveJson,
  decode: _GamePackFixtureFromGroveJson,
);

abstract final class GamePackFixtureFields {
  static const id = EntityField<GamePackFixture, String>("id");
  static const gamePack = EntityField<GamePackFixture, EntityRef<GamePack>>(
    "gamePack",
  );
}

Json _EventGamePackToGroveJson(EventGamePack value) => {
  "id": value.id,
  "gamePack": value.gamePack == null ? null : value.gamePack!.id,
  "practiceEvent": value.practiceEvent == null ? null : value.practiceEvent!.id,
};
EventGamePack _EventGamePackFromGroveJson(Json json) => EventGamePack(
  id: json["id"] as String,
  gamePack: json["gamePack"] == null
      ? null
      : EntityRef<GamePack>(json["gamePack"] as String),
  practiceEvent: json["practiceEvent"] == null
      ? null
      : EntityRef<CompetitionEvent>(json["practiceEvent"] as String),
);

final eventGamePackEntity = EntityDescriptor<EventGamePack>(
  type: "gamepack.assignment",
  version: 1,
  offlineMutable: false,

  encode: _EventGamePackToGroveJson,
  decode: _EventGamePackFromGroveJson,
);

abstract final class EventGamePackFields {
  static const id = EntityField<EventGamePack, String>("id");
  static const gamePack = EntityField<EventGamePack, EntityRef<GamePack>?>(
    "gamePack",
  );
  static const practiceEvent =
      EntityField<EventGamePack, EntityRef<CompetitionEvent>?>("practiceEvent");
}

Json _GamePackReportToGroveJson(GamePackReport value) => {
  "id": value.id,
  "event": value.event.id,
  "match": value.match == null ? null : value.match!.id,
  "team": value.team == null ? null : value.team!.id,
  "gamePack": value.gamePack.id,
  "station": value.station,
  "capturedAt": value.capturedAt.toUtc().toIso8601String(),
  "answers": value.answers.map((key, item) => MapEntry(key, item)),
  "author": value.author,
  "form": value.form,
  "scout": value.scout == null ? null : value.scout!.id,
  "supersedes": value.supersedes == null ? null : value.supersedes!.id,
  "retracted": value.retracted,
  "reason": value.reason,
};
GamePackReport _GamePackReportFromGroveJson(Json json) => GamePackReport(
  id: json["id"] as String,
  event: EntityRef<CompetitionEvent>(json["event"] as String),
  match: json["match"] == null
      ? null
      : EntityRef<CompetitionMatch>(json["match"] as String),
  team: json["team"] == null
      ? null
      : EntityRef<CompetitionTeam>(json["team"] as String),
  gamePack: EntityRef<GamePack>(json["gamePack"] as String),
  station: json["station"] as int?,
  capturedAt: DateTime.parse(json["capturedAt"] as String),
  answers: (json["answers"] as Map).map(
    (key, item) => MapEntry(key as String, item),
  ),
  author: json["author"] as String?,
  form: json["form"] as String?,
  scout: json["scout"] == null
      ? null
      : EntityRef<Scout>(json["scout"] as String),
  supersedes: json["supersedes"] == null
      ? null
      : EntityRef<GamePackReport>(json["supersedes"] as String),
  retracted: json["retracted"] as bool?,
  reason: json["reason"] as String?,
);

final gamePackReportEntity = EntityDescriptor<GamePackReport>(
  type: "gamepack.report",
  version: 1,
  offlineMutable: true,

  encode: _GamePackReportToGroveJson,
  decode: _GamePackReportFromGroveJson,
);

abstract final class GamePackReportFields {
  static const id = EntityField<GamePackReport, String>("id");
  static const event = EntityField<GamePackReport, EntityRef<CompetitionEvent>>(
    "event",
  );
  static const match =
      EntityField<GamePackReport, EntityRef<CompetitionMatch>?>("match");
  static const team = EntityField<GamePackReport, EntityRef<CompetitionTeam>?>(
    "team",
  );
  static const gamePack = EntityField<GamePackReport, EntityRef<GamePack>>(
    "gamePack",
  );
  static const station = EntityField<GamePackReport, int?>("station");
  static const author = EntityField<GamePackReport, String?>("author");
  static const form = EntityField<GamePackReport, String?>("form");
  static const scout = EntityField<GamePackReport, EntityRef<Scout>?>("scout");
  static const supersedes =
      EntityField<GamePackReport, EntityRef<GamePackReport>?>("supersedes");
  static const retracted = EntityField<GamePackReport, bool?>("retracted");
  static const reason = EntityField<GamePackReport, String?>("reason");
}

Json _TbaMatchRevisionToGroveJson(TbaMatchRevision value) => {
  "id": value.id,
  "event": value.event.id,
  "match": value.match.id,
  "observedAt": value.observedAt.toUtc().toIso8601String(),
  "sequence": value.sequence,
  "payload": value.payload.map((key, item) => MapEntry(key, item)),
};
TbaMatchRevision _TbaMatchRevisionFromGroveJson(Json json) => TbaMatchRevision(
  id: json["id"] as String,
  event: EntityRef<CompetitionEvent>(json["event"] as String),
  match: EntityRef<CompetitionMatch>(json["match"] as String),
  observedAt: DateTime.parse(json["observedAt"] as String),
  sequence: json["sequence"] as int,
  payload: (json["payload"] as Map).map(
    (key, item) => MapEntry(key as String, item),
  ),
);

final tbaMatchRevisionEntity = EntityDescriptor<TbaMatchRevision>(
  type: "tba_match_revision",
  version: 1,
  offlineMutable: false,
  serverManaged: true,
  encode: _TbaMatchRevisionToGroveJson,
  decode: _TbaMatchRevisionFromGroveJson,
);

abstract final class TbaMatchRevisionFields {
  static const id = EntityField<TbaMatchRevision, String>("id");
  static const event =
      EntityField<TbaMatchRevision, EntityRef<CompetitionEvent>>("event");
  static const match =
      EntityField<TbaMatchRevision, EntityRef<CompetitionMatch>>("match");
  static const sequence = EntityField<TbaMatchRevision, int>("sequence");
}
