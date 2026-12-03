import 'package:bearimetric/models/scouting_session.dart';

/// The in-progress GamePack match that can be restored after an app restart.
class ResumeScoutingSession {
  const ResumeScoutingSession({
    required this.event,
    required this.position,
    required this.scout,
    required this.matchId,
    required this.lastActiveAt,
  });

  static const currentVersion = 2;

  final ScoutingEventSelection event;
  final ScoutPosition position;
  final Scout scout;
  final String matchId;
  final DateTime lastActiveAt;

  factory ResumeScoutingSession.fromSession({
    required ScoutingSession session,
    required DateTime lastActiveAt,
  }) {
    final event = session.event;
    final position = session.position;
    final scout = session.scout;
    final matchId = session.matchId;
    if (event == null || position == null || scout == null || matchId == null) {
      throw StateError('Cannot save an incomplete scouting session.');
    }
    return ResumeScoutingSession(
      event: event,
      position: position,
      scout: scout,
      matchId: matchId,
      lastActiveAt: lastActiveAt.toUtc(),
    );
  }

  factory ResumeScoutingSession.fromJson(Object? value) {
    if (value is! Map) {
      throw const FormatException('Resume session must be an object.');
    }
    final json = Map<String, dynamic>.from(value);
    if (json['version'] != currentVersion) {
      throw const FormatException('Unsupported resume session version.');
    }
    final event = ScoutingEventSelection.fromJson(_map(json['event']));
    final scout = Scout.fromJson(_map(json['scout']));
    final positionName = json['position']?.toString();
    final position = ScoutPosition.values.cast<ScoutPosition?>().firstWhere(
      (candidate) => candidate?.name == positionName,
      orElse: () => null,
    );
    final matchId = json['matchId']?.toString();
    final lastActiveAt = DateTime.tryParse(
      json['lastActiveAt']?.toString() ?? '',
    );
    if (event.key.isEmpty ||
        scout.uuid.isEmpty ||
        position == null ||
        matchId == null ||
        matchId.isEmpty ||
        lastActiveAt == null) {
      throw const FormatException('Resume session is missing required data.');
    }
    return ResumeScoutingSession(
      event: event,
      position: position,
      scout: scout,
      matchId: matchId,
      lastActiveAt: lastActiveAt.toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
    'version': currentVersion,
    'event': event.toJson(),
    'position': position.name,
    'scout': scout.toJson(),
    'matchId': matchId,
    'lastActiveAt': lastActiveAt.toUtc().toIso8601String(),
  };

  ResumeScoutingSession copyWith({DateTime? lastActiveAt}) =>
      ResumeScoutingSession(
        event: event,
        position: position,
        scout: scout,
        matchId: matchId,
        lastActiveAt: (lastActiveAt ?? this.lastActiveAt).toUtc(),
      );
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) {
    throw const FormatException('Resume session field must be an object.');
  }
  return value.map((key, value) => MapEntry(key.toString(), value));
}
