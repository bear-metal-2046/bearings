import 'dart:math';

import 'package:core/core.dart';

enum PicklistMode { offline, multiplayer }

extension PicklistModeLabel on PicklistMode {
  String get label => switch (this) {
    PicklistMode.offline => 'Offline',
    PicklistMode.multiplayer => 'Multiplayer',
  };

  String get description => switch (this) {
    PicklistMode.offline => 'Private to this device.',
    PicklistMode.multiplayer =>
      'Shared with teammates and synced in real time.',
  };
}

/// A small, recognizable palette that works well as a picklist thumbnail.
const picklistEmojis = [
  '🐻',
  '🤖',
  '🚀',
  '⚡',
  '🔥',
  '⭐',
  '🏆',
  '🎯',
  '🦊',
  '🐼',
  '🐸',
  '🐯',
  '🦁',
  '🐙',
  '🦄',
  '🐲',
  '🍀',
  '🌻',
  '🌵',
  '🌈',
  '🌙',
  '🪐',
  '☄️',
  '🌊',
  '🍕',
  '🍩',
  '🍉',
  '🍋',
  '🍒',
  '🥑',
  '🍿',
  '🧋',
  '🎸',
  '🎮',
  '🎲',
  '🧩',
  '💎',
  '🧲',
  '🛠️',
  '🧠',
  '🏎️',
  '🚁',
  '🛸',
  '⛵',
  '🎈',
  '🎉',
  '👑',
  '🦋',
];

String randomPicklistEmoji() =>
    picklistEmojis[Random().nextInt(picklistEmojis.length)];

class Picklist {
  final String id;
  final String eventKey;
  final String title;
  final String emoji;
  final List<String> teamKeys;
  final bool isLocked;
  final List<String> crossedOutTeamKeys;
  final DateTime createdAt;
  final DateTime updatedAt;
  final PicklistMode mode;
  final GrovePicklist? shared;

  const Picklist({
    required this.id,
    required this.eventKey,
    required this.title,
    required this.teamKeys,
    this.isLocked = false,
    this.crossedOutTeamKeys = const [],
    required this.createdAt,
    required this.updatedAt,
    this.mode = PicklistMode.offline,
    required this.emoji,
    this.shared,
  });

  factory Picklist.fromGrove(GrovePicklist record) => Picklist(
    id: record.id,
    eventKey: record.eventKey,
    title: record.title,
    emoji: record.emoji,
    teamKeys: record.teamKeys,
    isLocked: record.isLocked,
    crossedOutTeamKeys: record.crossedOutTeamKeys,
    createdAt: record.createdAt,
    updatedAt: record.updatedAt,
    mode: PicklistMode.multiplayer,
    shared: record,
  );

  Picklist copyWith({
    String? title,
    String? emoji,
    List<String>? teamKeys,
    bool? isLocked,
    List<String>? crossedOutTeamKeys,
    DateTime? updatedAt,
    PicklistMode? mode,
  }) {
    return Picklist(
      id: id,
      eventKey: eventKey,
      title: title ?? this.title,
      emoji: emoji ?? this.emoji,
      teamKeys: teamKeys ?? this.teamKeys,
      isLocked: isLocked ?? this.isLocked,
      crossedOutTeamKeys: crossedOutTeamKeys ?? this.crossedOutTeamKeys,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      mode: mode ?? this.mode,
      shared: shared,
    );
  }

  factory Picklist.fromJson(
    Map<String, dynamic> json, {
    PicklistMode defaultMode = PicklistMode.offline,
  }) {
    final modeName = json['mode']?.toString();
    final mode =
        PicklistMode.values
            .where((value) => value.name == modeName)
            .firstOrNull ??
        defaultMode;
    return Picklist(
      id: json['id']?.toString() ?? '',
      eventKey: json['eventKey']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Untitled Picklist',
      emoji: json['emoji'] as String,
      teamKeys: (json['teamKeys'] as List<dynamic>? ?? const [])
          .map((value) => value.toString())
          .toList(growable: false),
      isLocked: json['isLocked'] == true,
      crossedOutTeamKeys:
          (json['crossedOutTeamKeys'] as List<dynamic>? ?? const [])
              .map((value) => value.toString())
              .toList(growable: false),
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
      mode: mode,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'eventKey': eventKey,
    'title': title,
    'emoji': emoji,
    'teamKeys': teamKeys,
    'isLocked': isLocked,
    'crossedOutTeamKeys': crossedOutTeamKeys,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'mode': mode.name,
  };
}
