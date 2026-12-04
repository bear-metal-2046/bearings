import 'package:core/core.dart'
    show CompetitionEvent, firstMirroredTbaSeason, tbaSeason;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shared_preferences_provider.dart';

part 'current_event_provider.g.dart';

/// The device's current calendar year. Overridable in tests.
final currentCalendarYearProvider = Provider<int>((ref) => DateTime.now().year);

/// Seasons available in Beariscope's guided season selector: from
/// [firstMirroredTbaSeason] (2026) through [currentYear] + 1, newest first.
List<int> availableSeasons(int currentYear) {
  final last = currentYear + 1;
  return [for (var year = last; year >= firstMirroredTbaSeason; year--) year];
}

final seasonOverrideProvider = NotifierProvider<SeasonOverrideNotifier, int?>(
  SeasonOverrideNotifier.new,
);

class SeasonOverrideNotifier extends Notifier<int?> {
  static const _storageKey = 'season_override';

  @override
  int? build() {
    final SharedPreferences prefs;
    try {
      prefs = ref.watch(sharedPreferencesProvider);
    } on Object {
      return null;
    }
    final saved = prefs.getInt(_storageKey);
    if (saved == null) return null;
    final maxSeason = ref.watch(currentCalendarYearProvider) + 1;
    if (saved < firstMirroredTbaSeason || saved > maxSeason) return null;
    return saved;
  }

  Future<void> setSeasonOverride(int? season) async {
    SharedPreferences? prefs;
    try {
      prefs = ref.read(sharedPreferencesProvider);
    } on Object {
      prefs = null;
    }
    if (season == null) {
      state = null;
      await prefs?.remove(_storageKey);
      return;
    }
    final maxSeason = ref.read(currentCalendarYearProvider) + 1;
    final clamped = season.clamp(firstMirroredTbaSeason, maxSeason);
    state = clamped;
    await prefs?.setInt(_storageKey, clamped);
  }
}

/// The active Beariscope season (defaults to the current calendar year unless
/// overridden in Advanced Settings).
final currentSeasonProvider = Provider<int>((ref) {
  final demo = ref.watch(demoModeProvider);
  if (demo.active && demo.snapshot != null) return demo.snapshot!.season;
  final calendarYear = ref.watch(currentCalendarYearProvider);
  return ref.watch(seasonOverrideProvider) ?? calendarYear;
});

/// True when Beariscope is viewing a season other than the current calendar year.
final isSeasonOverriddenProvider = Provider<bool>((ref) {
  return ref.watch(currentSeasonProvider) !=
      ref.watch(currentCalendarYearProvider);
});

/// Picks the most relevant default event from a chronologically sorted list of
/// events: the first event that is currently running or upcoming, or otherwise
/// the last (most recent) event of the season.
String? pickDefaultEventKey(List<EventOption> events, {DateTime? now}) {
  if (events.isEmpty) return null;
  final today = now ?? DateTime.now();
  final cutoff = DateTime(
    today.year,
    today.month,
    today.day,
  ).subtract(const Duration(days: 3));
  for (final event in events) {
    final start = event.startDate;
    if (start != null && !start.isBefore(cutoff)) {
      return event.key;
    }
  }
  return events.last.key;
}

@Riverpod(keepAlive: true)
class CurrentEvent extends _$CurrentEvent {
  static const _storageKey = 'current_event_key';

  @override
  String build() {
    final demo = ref.watch(demoModeProvider);
    if (demo.active && demo.snapshot != null) {
      return demo.snapshot!.eventKey;
    }

    final prefs = ref.watch(sharedPreferencesProvider);
    final season = ref.watch(currentSeasonProvider);
    final savedKey = prefs.getString(_storageKey)?.trim() ?? '';
    final savedSeason = tbaSeason(savedKey);

    // Keep the saved event if it matches the active season, or if it's an
    // explicit pre-2026 custom event key.
    if (savedKey.isNotEmpty &&
        (savedSeason == season ||
            (savedSeason != null && savedSeason < firstMirroredTbaSeason))) {
      return savedKey;
    }

    // Otherwise auto-select the best event from the active season once loaded.
    final events = ref.watch(teamEventsProvider).value;
    if (events != null && events.isNotEmpty) {
      return pickDefaultEventKey(events) ?? savedKey;
    }

    return savedKey;
  }

  Future<void> setEventKey(String? eventKey) async {
    final value = eventKey?.trim() ?? '';
    if (value.isEmpty) return;
    state = value;
    if (ref.read(isDemoModeProvider)) return;
    await ref.read(sharedPreferencesProvider).setString(_storageKey, value);
  }
}

final teamEventsProvider = Provider<AsyncValue<List<EventOption>>>((ref) {
  final year = ref.watch(currentSeasonProvider);
  return ref
      .watch(competitionEventsProvider((year: year, team: 'frc2046')))
      .whenData((response) {
        final events = response.map(EventOption.fromCompetition).toList();

        events.sort((a, b) {
          final aDate = a.startDate ?? DateTime(0);
          final bDate = b.startDate ?? DateTime(0);
          return aDate.compareTo(bDate);
        });

        return events;
      });
});

/// Resolves the active [EventOption], falling back to [competitionEventProvider]
/// so custom or past-season events still display their real name and icon.
final currentEventOptionProvider = Provider<EventOption>((ref) {
  final currentKey = ref.watch(currentEventProvider);
  if (currentKey.isEmpty) return EventOption.current('');
  final teamEvents = ref.watch(teamEventsProvider).value;
  if (teamEvents != null) {
    for (final event in teamEvents) {
      if (event.key == currentKey) return event;
    }
  }
  final competitionEvent = ref
      .watch(competitionEventProvider(currentKey))
      .value;
  if (competitionEvent != null) {
    return EventOption.fromCompetition(competitionEvent);
  }
  return EventOption.current(currentKey);
});

class EventOption {
  static const int regional = 0;
  static const int district = 1;
  static const int districtCmp = 2;
  static const int cmpDivision = 3;
  static const int cmpFinals = 4;
  static const int districtCmpDivision = 5;
  static const int foc = 6;
  static const int remote = 7;
  static const int offseason = 99;
  static const int preseason = 100;
  static const int unlabeled = -1;

  static const Map<String, String> _eventNameReplacements = {
    'District Championship': 'DCMP',
    'State Championship': 'State CMP',
    'Provincial Championship': 'PCMP',
    "Girl's Generation": "Girl's Gen",

    'Pacific Northwest FIRST': 'PNW',
    'FIRST in Michigan': 'FIM',
    'FIRST in Texas': 'FIT',
    'FIRST Indiana': 'FIN',
    'FIRST Mid-Atlantic': 'FMA',
    'FIRST North Carolina': 'FNC',
    'FIRST South Carolina': 'FSC',
    'FIRST Wisconsin': 'WIN',
    'New England FIRST': 'NE',
    'Peachtree': 'PCH',
    'FIRST Ontario': 'ONT',
    'FIRST Israel': 'ISR',

    'PNW District': 'PNW',
    'FIM District': 'FIM',
    'FIT District': 'FIT',
    'FCH District': 'FCH',
    'FIN District': 'FIN',
    'FMA District': 'FMA',
    'FNC District': 'FNC',
    'FSC District': 'FSC',
    'WIN District': 'WIN',
    'NE District': 'NE',
    'PCH District': 'PCH',
    'ONT District': 'ONT',
    'ISR District': 'ISR',
  };

  static String _normalizeApostrophes(String text) {
    return text.replaceAll(RegExp('[’‘‛ʻʼ`]'), "'");
  }

  static String? _shortenEventName(String name) {
    var text = _normalizeApostrophes(name)
        .replaceAll(RegExp(r'\s+presented.*$', caseSensitive: false), '');

    text = text.replaceAll(
      RegExp(r"Girl'?s Generation", caseSensitive: false),
      "Girl's Gen",
    );

    for (final entry in _eventNameReplacements.entries) {
      text = text.replaceAll(
        RegExp(
          RegExp.escape(_normalizeApostrophes(entry.key)),
          caseSensitive: false,
        ),
        entry.value,
      );
    }

    text = text.trim();
    return text.isEmpty || text == name ? null : text;
  }

  final String key;
  final String firstKey;
  final String name;
  final String shortName;
  final int eventType;
  final DateTime? startDate;

  const EventOption({
    required this.key,
    required this.firstKey,
    required this.name,
    required this.shortName,
    required this.eventType,
    this.startDate,
  });

  factory EventOption.current(String key) {
    return EventOption(
      key: key,
      name: key,
      firstKey: key,
      shortName: key,
      eventType: unlabeled,
    );
  }

  factory EventOption.fromCompetition(CompetitionEvent event) {
    final key = event.id;
    final name = event.name.trim();
    final firstCode = event.firstEventCode;
    final upstreamShortName = event.shortName?.trim() ?? '';
    return EventOption(
      key: key,
      firstKey: firstCode == null
          ? key
          : '${event.season}${firstCode.toLowerCase()}',
      name: name.isNotEmpty ? name : key,
      shortName:
          _shortenEventName(name) ??
          (upstreamShortName.isNotEmpty
              ? upstreamShortName
              : name.isNotEmpty
              ? name
              : key),
      eventType: event.eventType ?? unlabeled,
      startDate: event.startDate,
    );
  }

  IconData get leadingIcon {
    final name = this.name.toLowerCase();

    // PNW events
    if (name.contains('clackamas')) {
      return LucideIcons.factory;
    }
    if (name.contains('kentridge')) {
      return LucideIcons.zap;
    }
    if (name.contains('auburn')) {
      return LucideIcons.chessKnight;
    }
    if (name.contains('wilsonville')) {
      return LucideIcons.cat;
    }
    if (name.contains('sundome') || name.contains('sun dome')) {
      return LucideIcons.sun;
    }
    if (name.contains('sammamish')) {
      return LucideIcons.bird;
    }
    if (name.contains('oregon state fair')) {
      return LucideIcons.ferrisWheel;
    }
    if (name.contains('bonney lake')) {
      return LucideIcons.waves;
    }
    if (name.contains('glacier peak')) {
      return LucideIcons.mountainSnow;
    }

    // Worlds divisions
    if (name.contains('archimedes')) {
      return LucideIcons.pi;
    }

    if (name.contains('curie')) {
      return LucideIcons.radiation;
    }

    if (name.contains('daly')) {
      return LucideIcons.flaskConical;
    }

    if (name.contains('galileo')) {
      return LucideIcons.telescope;
    }

    if (name.contains('hopper')) {
      return LucideIcons.bug;
    }

    if (name.contains('johnson')) {
      return LucideIcons.rocket;
    }

    if (name.contains('milstein')) {
      return LucideIcons.biohazard;
    }

    if (name.contains('newton')) {
      return LucideIcons.apple;
    }

    // FIM
    if (name.contains('dte')) {
      return LucideIcons.solarPanel;
    }
    if (name.contains('consumers')) {
      return LucideIcons.zap;
    }
    if (name.contains('hemlock')) {
      return LucideIcons.microchip;
    }
    if (name.contains('aptiv')) {
      return LucideIcons.factory;
    }

    // FIT
    if (name.contains('mercury')) {
      return LucideIcons.globe;
    }
    if (name.contains('apollo')) {
      return LucideIcons.sparkles;
    }

    // NE
    if (name.contains('burns')) {
      return LucideIcons.bookMarked;
    }
    if (name.contains('newsom')) {
      return LucideIcons.amphora;
    }

    // ONT
    if (name.contains('technology')) {
      return LucideIcons.cpu;
    }

    if (name.contains('science')) {
      return LucideIcons.atom;
    }

    // Other
    if (name.contains('chezy')) {
      return LucideIcons.hamburger;
    }
    if (name.contains('bordie')) {
      return LucideIcons.bird;
    }
    if (name.contains('block party')) {
      return LucideIcons.cuboid;
    }
    if (name.contains('girl') && name.contains('gen')) {
      return LucideIcons.venus;
    }
    if (name.contains('stormsurge')) {
      return LucideIcons.cloudLightning;
    }

    switch (eventType) {
      case regional:
        return LucideIcons.earth;
      case district:
        return LucideIcons.building2;
      case districtCmpDivision:
        return LucideIcons.grid3x2;
      case districtCmp:
        return LucideIcons.trophy;
      case cmpDivision:
        return LucideIcons.grid3x2;
      case cmpFinals:
        return LucideIcons.brain;
      case foc:
        return LucideIcons.users;
      case remote:
        return LucideIcons.video;
      case offseason:
        return LucideIcons.balloon;
      case preseason:
        return LucideIcons.sprout;
      case unlabeled:
      default:
        return LucideIcons.circleQuestionMark;
    }
  }
}

List<EventOption> eventPickerOptions(
  List<EventOption> events,
  String currentEventKey, {
  EventOption? resolvedCurrent,
}) {
  if (currentEventKey.isEmpty ||
      events.any((event) => event.key == currentEventKey)) {
    return events;
  }

  return [...events, resolvedCurrent ?? EventOption.current(currentEventKey)];
}
