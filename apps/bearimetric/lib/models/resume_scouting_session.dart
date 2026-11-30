import 'package:bearimetric/models/scouting_session.dart';

class ResumeScoutingSession {
  const ResumeScoutingSession({
    required this.event,
    required this.position,
    required this.scout,
    required this.matchNumber,
    required this.phasePath,
    required this.lastActiveAt,
  });

  static const currentVersion = 1;
  static const supportedPhasePaths = {
    '/match/auto',
    '/match/tele',
    '/match/end',
  };

  final ScoutingEvent event;
  final ScoutPosition position;
  final Scout scout;
  final int matchNumber;
  final String phasePath;
  final DateTime lastActiveAt;

  factory ResumeScoutingSession.fromSession({
    required ScoutingSession session,
    required String phasePath,
    required DateTime lastActiveAt,
  }) {
    final event = session.event;
    final position = session.position;
    final scout = session.scout;
    final matchNumber = session.matchNumber;
    if (event == null ||
        position == null ||
        scout == null ||
        matchNumber == null ||
        !supportedPhasePaths.contains(phasePath)) {
      throw StateError('Cannot save an incomplete scouting session.');
    }

    return ResumeScoutingSession(
      event: event,
      position: position,
      scout: scout,
      matchNumber: matchNumber,
      phasePath: phasePath,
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

    final eventJson = _stringKeyedMap(json['event']);
    final scoutJson = _stringKeyedMap(json['scout']);
    final event = ScoutingEvent.fromJson(eventJson);
    final scout = Scout.fromJson(scoutJson);
    final positionName = json['position']?.toString();
    final position = ScoutPosition.values.cast<ScoutPosition?>().firstWhere(
      (candidate) => candidate?.name == positionName,
      orElse: () => null,
    );
    final matchNumber = _parseInt(json['matchNumber']);
    final phasePath = json['phasePath']?.toString();
    final lastActiveAt = DateTime.tryParse(
      json['lastActiveAt']?.toString() ?? '',
    );

    if (event.key.isEmpty ||
        scout.uuid.isEmpty ||
        position == null ||
        matchNumber == null ||
        matchNumber < 1 ||
        phasePath == null ||
        !supportedPhasePaths.contains(phasePath) ||
        lastActiveAt == null) {
      throw const FormatException('Resume session is missing required data.');
    }

    return ResumeScoutingSession(
      event: event,
      position: position,
      scout: scout,
      matchNumber: matchNumber,
      phasePath: phasePath,
      lastActiveAt: lastActiveAt.toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
    'version': currentVersion,
    'event': event.toJson(),
    'position': position.name,
    'scout': scout.toJson(),
    'matchNumber': matchNumber,
    'phasePath': phasePath,
    'lastActiveAt': lastActiveAt.toUtc().toIso8601String(),
  };

  ResumeScoutingSession copyWith({DateTime? lastActiveAt}) {
    return ResumeScoutingSession(
      event: event,
      position: position,
      scout: scout,
      matchNumber: matchNumber,
      phasePath: phasePath,
      lastActiveAt: (lastActiveAt ?? this.lastActiveAt).toUtc(),
    );
  }
}

Map<String, dynamic> _stringKeyedMap(Object? value) {
  if (value is! Map) {
    throw const FormatException('Resume session field must be an object.');
  }
  return value.map((key, value) => MapEntry(key.toString(), value));
}

int? _parseInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}
