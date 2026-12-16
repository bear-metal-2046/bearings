import 'package:grove/grove.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:services/models/schedule_feed_match.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/nexus_provider.dart';
import 'package:services/providers/schedule_playoffs.dart';

enum ScheduleSource { nexus, schedule }

class ScheduleFeed {
  const ScheduleFeed({
    required this.source,
    required this.matches,
    this.allMatches = const [],
    this.doubleElimination = false,
    this.eventOver = false,
    this.nexus,
    this.nexusProblem,
  });

  final ScheduleSource source;

  /// Unplayed matches to show, or the whole schedule once [eventOver].
  final List<ScheduleFeedMatch> matches;

  /// Every match from the same source, played ones included, for working out
  /// playoff alliances and brackets.
  final List<ScheduleFeedMatch> allMatches;

  /// Whether the playoffs use FRC's 8-alliance double-elimination bracket.
  final bool doubleElimination;

  /// The event has finished, so Schedule shows the TBA schedule without Nexus.
  final bool eventOver;

  /// Event-level Nexus data such as `nowQueuing`, when Honeycomb returned it.
  final EventStatusSnapshot? nexus;

  /// Why the schedule is shown instead of Nexus, or null when using Nexus.
  final String? nexusProblem;
}

/// The comp levels Schedule shows. Practice matches are left out because TBA
/// has no match key for them, so the match preview cannot open them.
bool isScheduleCompLevel(String compLevel) =>
    const {'qm', 'sf', 'f'}.contains(compLevel);

/// Drops matches that have already been played. [playOrder] must be in the
/// order the matches are played, with replays where they are actually played.
///
/// Nexus never moves a match past "On field", so a match counts as played once
/// a later match has gone on field; the latest one on field stays as the
/// current match. Without Nexus, a match counts as played once TBA has its
/// result.
List<ScheduleFeedMatch> withoutPlayedMatches(
  List<ScheduleFeedMatch> playOrder,
) {
  bool hasGoneOnField(ScheduleFeedMatch match) {
    final nexus = match.nexus;
    return nexus?.status?.toLowerCase() == 'on field' ||
        nexus?.times.actualOnFieldTime != null;
  }

  bool hasTbaResult(ScheduleFeedMatch match) =>
      match.schedule?.playedAt != null ||
      (match.schedule?.red?.score ?? -1) >= 0 ||
      (match.schedule?.blue?.score ?? -1) >= 0;

  final current = playOrder.lastIndexWhere(hasGoneOnField);
  return playOrder
      .skip(current < 0 ? 0 : current)
      .where((match) => !hasTbaResult(match))
      .toList(growable: false);
}

List<ScheduleFeedMatch> _nexusPlayOrder(
  String eventKey,
  EventStatusSnapshot status,
) {
  final matches = <ScheduleFeedMatch>[];
  for (final match in status.matches) {
    final ref = match.ref;
    if (ref == null || !isScheduleCompLevel(ref.compLevel)) continue;
    final key = matchKeyForNexusRef(eventKey, ref);
    if (key != null) matches.add(ScheduleFeedMatch.queued(key, match, ref));
  }
  return matches;
}

/// One match per TBA match key. A replay replaces the original match.
List<ScheduleFeedMatch> _oneMatchPerKey(Iterable<ScheduleFeedMatch> matches) {
  final byKey = <String, ScheduleFeedMatch>{};
  for (final match in matches) {
    byKey[match.key] = match;
  }
  return byKey.values.toList(growable: false);
}

/// Unplayed Nexus matches, one per TBA match key.
List<ScheduleFeedMatch> _nexusUpcomingMatches(
  String eventKey,
  EventStatusSnapshot status,
) {
  return _oneMatchPerKey(
    withoutPlayedMatches(_nexusPlayOrder(eventKey, status)),
  );
}

bool needsScheduleFallback(String eventKey, NexusFetchResult nexus) {
  return switch (nexus) {
    NexusAvailable(:final status) => _nexusUpcomingMatches(
      eventKey,
      status,
    ).isEmpty,
    _ => true,
  };
}

/// Whether TBA's last event day, [endDate], is over in every time zone, which
/// is noon UTC the day after.
bool eventDayHasPassed(DateTime? endDate, DateTime now) {
  if (endDate == null) return false;
  return now.isAfter(
    DateTime.utc(endDate.year, endDate.month, endDate.day + 1, 12),
  );
}

/// Whether an alliance has won two finals matches in the TBA [schedule].
bool _finalsWon(String eventKey, List<CompetitionMatch> schedule) {
  final wins = <String, int>{};
  for (final match in schedule) {
    if (match.event.id != eventKey || match.level != 'f') continue;
    final winner = match.winningAlliance;
    if (winner == 'red' || winner == 'blue') {
      wins[winner!] = (wins[winner] ?? 0) + 1;
    }
  }
  return wins.values.any((count) => count >= 2);
}

List<ScheduleFeedMatch> _scheduleMatches(
  String eventKey,
  List<CompetitionMatch> schedule,
) {
  return [
    for (final match in schedule)
      if (match.event.id == eventKey && isScheduleCompLevel(match.level))
        ScheduleFeedMatch.scheduled(match),
  ];
}

/// Every match in the TBA [schedule], played ones included, for after the
/// event.
ScheduleFeed _eventOverFeed(String eventKey, List<CompetitionMatch> schedule) {
  return ScheduleFeed(
    source: ScheduleSource.schedule,
    matches: _scheduleMatches(eventKey, schedule),
    eventOver: true,
  );
}

/// Uses Nexus when it has qualification or playoff matches, otherwise the
/// TBA [schedule] from Honeycomb `/matches`. Once the finals are won, shows
/// the whole schedule instead.
ScheduleFeed selectScheduleFeed({
  required String eventKey,
  required NexusFetchResult nexus,
  int? playoffType,
  List<CompetitionMatch> schedule = const [],
}) {
  if (_finalsWon(eventKey, schedule)) return _eventOverFeed(eventKey, schedule);

  final status = switch (nexus) {
    NexusAvailable(:final status) => status,
    NexusEmpty(:final status) => status,
    NexusFailed() => null,
  };

  if (status != null && nexus is NexusAvailable) {
    final matches = _nexusUpcomingMatches(eventKey, status);
    if (matches.isNotEmpty) {
      final allMatches = _oneMatchPerKey(_nexusPlayOrder(eventKey, status));
      return ScheduleFeed(
        source: ScheduleSource.nexus,
        matches: matches,
        allMatches: allMatches,
        doubleElimination: isDoubleElimination(playoffType, allMatches),
        nexus: status,
      );
    }
  }

  final allMatches = _scheduleMatches(eventKey, schedule);
  return ScheduleFeed(
    source: ScheduleSource.schedule,
    matches: withoutPlayedMatches(allMatches),
    allMatches: allMatches,
    doubleElimination: isDoubleElimination(playoffType, allMatches),
    nexus: status,
    nexusProblem:
        nexus.problem ?? 'Nexus has no qualification or playoff matches yet',
  );
}

bool _nexusHasFinals(String eventKey, NexusFetchResult nexus) {
  return eventKey.trim().isNotEmpty &&
      nexus is NexusAvailable &&
      nexus.status.matches.any((match) => match.ref?.compLevel == 'f');
}

/// Schedule matches for a TBA event key: Nexus when available, otherwise the
/// schedule, and the whole schedule once the event is over. The mirrored
/// schedule stays subscribed while Nexus is live so fallback can render at once.
final scheduleFeedProvider = Provider.autoDispose
    .family<AsyncValue<ScheduleFeed>, String>((ref, eventKey) {
      final event = ref.watch(competitionEventProvider(eventKey));
      final metadata = event.when(
        data: AsyncData<CompetitionEvent?>.new,
        error: (_, _) => const AsyncData<CompetitionEvent?>(null),
        loading: AsyncLoading<CompetitionEvent?>.new,
      );
      // Keep the mirrored fallback warm while the live queue is displayed.
      final liveSchedule = isMirroredTbaKey(eventKey)
          ? ref.watch(competitionMatchesProvider(eventKey))
          : null;
      AsyncValue<QueryResult<CompetitionMatch>> watchSchedule() =>
          liveSchedule ?? ref.watch(competitionMatchesProvider(eventKey));

      return metadata.flatMap((event) {
        if (eventDayHasPassed(event?.endDate, DateTime.now())) {
          return watchSchedule().whenData(
            (result) =>
                _eventOverFeed(eventKey, result.requireAvailable().items),
          );
        }
        return ref.watch(nexusEventStatusProvider(eventKey)).flatMap((nexus) {
          if (!needsScheduleFallback(eventKey, nexus) &&
              !_nexusHasFinals(eventKey, nexus)) {
            return AsyncData(
              selectScheduleFeed(
                eventKey: eventKey,
                nexus: nexus,
                playoffType: event?.playoffType,
              ),
            );
          }
          return watchSchedule().whenData(
            (result) => selectScheduleFeed(
              eventKey: eventKey,
              nexus: nexus,
              playoffType: event?.playoffType,
              schedule: result.requireAvailable().items,
            ),
          );
        });
      });
    });
