import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:riverpod/riverpod.dart';

import 'competition_provider.dart';
import 'gamepack_provider.dart';
import 'grove_provider.dart';

final gamePackReportHistoryProvider = Provider.autoDispose
    .family<AsyncValue<QueryResult<GamePackReport>>, String>((ref, event) {
      final grove = ref.watch(bearingsGroveProvider);
      return ref.watch(
        groveQueryProvider(
          grove.query<GamePackReport>().where(
            GamePackReportFields.event.equals(EntityRef(event)),
          ),
        ),
      );
    });

final activeGamePackReportsProvider = Provider.autoDispose
    .family<AsyncValue<List<GamePackReport>>, String>((ref, event) {
      return ref.watch(gamePackReportHistoryProvider(event)).whenData((
        snapshot,
      ) {
        return activeGamePackReports(snapshot.requireAvailable().items).toList()
          ..sort((a, b) {
            final chronological = b.capturedAt.compareTo(a.capturedAt);
            return chronological == 0 ? b.id.compareTo(a.id) : chronological;
          });
      });
    });

final gamePackEventAnalysisProvider = Provider.autoDispose
    .family<AsyncValue<GamePackEventAnalysis?>, String>((ref, event) {
      final assigned = ref.watch(eventGamePackBindingProvider(event));
      return assigned.flatMap((binding) {
        if (binding?.gamePack == null) return const AsyncData(null);
        final gamePack = ref.watch(gamePackProvider(binding!.gamePack!.id));
        return gamePack.flatMap((gamePack) {
          final reportsAsync = ref.watch(gamePackReportHistoryProvider(event));
          final official = ref.watch(eventTbaRevisionsProvider(event));
          final scheduleAsync = ref.watch(competitionMatchesProvider(event));
          if (scheduleAsync.isLoading &&
              !scheduleAsync.hasValue &&
              !scheduleAsync.hasError) {
            return const AsyncLoading<GamePackEventAnalysis?>();
          }
          final schedule = scheduleAsync.value?.items ?? const [];
          return reportsAsync.flatMap(
            (reports) => official.whenData(
              (archive) => GamePackEventAnalysis(
                event: event,
                gamePack: gamePack,
                reports: reports.requireAvailable().items,
                revisions: archive.requireAvailable().items,
                schedule: schedule,
                offline: reports.offline || archive.offline,
              ),
            ),
          );
        });
      });
    });

typedef _SessionKey = (GamePackAnalysis, int, double?, bool, double, double?);

/// Projects immutable Grove records into the shared analysis value model.
class GamePackEventAnalysis {
  GamePackEventAnalysis({
    required this.event,
    required this.gamePack,
    required List<GamePackReport> reports,
    required List<TbaMatchRevision> revisions,
    List<CompetitionMatch> schedule = const [],
    this.offline = false,
  }) : _reports = List.unmodifiable(reports),
       _revisions = List.unmodifiable(revisions),
       _schedule = List.unmodifiable(schedule);

  final String event;
  final GamePack gamePack;
  final bool offline;
  final List<GamePackReport> _reports;
  final List<TbaMatchRevision> _revisions;
  final List<CompetitionMatch> _schedule;

  List<GamePackReport> get reports => _reports;
  List<TbaMatchRevision> get revisions => _revisions;
  List<CompetitionMatch> get schedule => _schedule;

  final _sessions = <_SessionKey, GamePackAnalysisSession>{};
  late final _analysisDefinition = gamePack.definition.analysis;
  late final _reportsById = {for (final row in _reports) row.id: row};
  late final _revisionsById = {for (final row in _revisions) row.id: row};
  late final _scheduled = {
    for (final match in _schedule)
      if (match.event.id == event)
        match.id: GamePackValue.of({
          'comp_level': match.level,
          'match_number': match.matchNumber,
          'set_number': match.setNumber,
          'time':
              (match.playedAt ?? match.scheduledAt)?.millisecondsSinceEpoch ==
                  null
              ? null
              : (match.playedAt ?? match.scheduledAt)!.millisecondsSinceEpoch ~/
                    1000,
          'alliances': {
            for (final (side, lineup) in [
              ('red', match.red),
              ('blue', match.blue),
            ])
              if (lineup != null)
                side: {
                  'team_keys': lineup.teams.map((team) => team.id),
                  'score': lineup.score,
                },
          },
        }),
  };
  late final _sources = _buildSources(event, gamePack, _reports, _revisions);

  GamePackEventAnalysis filterMatches(bool Function(String match) include) =>
      GamePackEventAnalysis(
        event: event,
        gamePack: gamePack,
        offline: offline,
        reports: _reports
            .where((row) => row.match == null || include(row.match!.id))
            .toList(),
        revisions: _revisions.where((row) => include(row.match.id)).toList(),
        schedule: _schedule.where((match) => include(match.id)).toList(),
      );

  Json? evidenceDocument(GamePackEvidenceRef source) {
    if (source.type == gamePackReportEntity.type) {
      final report = _reportsById[source.id];
      return report == null ? null : gamePackReportEntity.encode(report);
    }
    if (source.type == tbaMatchRevisionEntity.type) {
      final revision = _revisionsById[source.id];
      return revision == null ? null : tbaMatchRevisionEntity.encode(revision);
    }
    return null;
  }

  GamePackEvaluation evaluate(
    GamePackResultRef output, {
    GamePackScope? scope,
    int seed = 0,
  }) => session(_analysisDefinition, seed: seed).evaluate(output, scope: scope);

  GamePackAnalysisSession session(
    GamePackAnalysis definition, {
    int seed = 0,
    double? compareThresholdOverride,
    bool compareIncludeUnflagged = false,
    double scaleMinDeviation = 0.0,
    double? scaleMaxScalar,
  }) {
    final key = (
      definition,
      seed,
      compareThresholdOverride,
      compareIncludeUnflagged,
      scaleMinDeviation,
      scaleMaxScalar,
    );
    if (_sessions[key] case final existing?) return existing;
    if (_sessions.length >= 8) _sessions.remove(_sessions.keys.first);
    return _sessions[key] = GamePackAnalysisSession(
      analysis: definition,
      event: event,
      sources: _sources,
      schedule: _scheduled,
      seed: seed,
      compareThresholdOverride: compareThresholdOverride,
      compareIncludeUnflagged: compareIncludeUnflagged,
      scaleMinDeviation: scaleMinDeviation,
      scaleMaxScalar: scaleMaxScalar,
    );
  }
}

Map<String, GamePackValue> _buildSources(
  String event,
  GamePack gamePack,
  List<GamePackReport> reports,
  List<TbaMatchRevision> revisions,
) {
  final definition = gamePack.definition;
  final history =
      reports
          .where(
            (row) => row.event.id == event && row.gamePack.id == gamePack.id,
          )
          .toList()
        ..sort((a, b) {
          final time = a.capturedAt.compareTo(b.capturedAt);
          return time == 0 ? a.id.compareTo(b.id) : time;
        });
  final byId = {for (final row in history) row.id: row};
  final rows = {
    for (final row in history) row.id: _reportValue(row, definition, byId),
  };
  final orderedRevisions =
      revisions.where((revision) => revision.event.id == event).toList()
        ..sort((a, b) {
          final order = a.sequence.compareTo(b.sequence);
          return order == 0 ? a.id.compareTo(b.id) : order;
        });
  final archive = <GamePackValue>[];
  final current = <String, GamePackValue>{};
  for (final revision in orderedRevisions) {
    final value = _revisionValue(revision);
    current[revision.match.id] = value;
    archive.add(value);
  }
  return {
    'observations': GamePackValue.list(
      activeGamePackReports(history).map((row) => rows[row.id]!),
    ),
    'tba': GamePackValue.list(current.values),
  };
}

GamePackValue _reportValue(
  GamePackReport row,
  GamePackDefinition definition,
  Map<String, GamePackReport> byId,
) {
  final evidence = <GamePackEvidenceRef>{};
  GamePackReport? parent = row;
  while (parent != null) {
    if (!evidence.add((type: gamePackReportEntity.type, id: parent.id))) {
      break;
    }
    parent = byId[parent.supersedes?.id];
  }
  final answers = row.isRetraction
      ? const <String, GamePackValue>{}
      : definition.decodeAnswers(row.answers, formId: row.formId);
  return GamePackValue.of({
    'id': row.id,
    'event': row.event.id,
    if (row.match case final match?) 'match': match.id,
    if (row.team case final team?) 'team': team.id,
    if (row.station case final station?) ...{
      'station': station,
      'alliance': station < 3 || station == 6 ? 'red' : 'blue',
    },
    'form': row.formId,
    'kind': definition.formById(row.formId).kind.name,
    'gamepack': row.gamePack.id,
    if (row.scout case final scout?) 'scout': scout.id,
    if (row.author case final author?) 'author': author,
    'captured_at': row.capturedAt.millisecondsSinceEpoch,
    if (row.supersedes case final prior?) 'supersedes': prior.id,
    'retracted': row.isRetraction,
    'answers': GamePackValue.record(answers),
  }).withEvidence(evidence);
}

GamePackValue _revisionValue(TbaMatchRevision revision) => GamePackValue.of({
  'id': revision.id,
  'event': revision.event.id,
  'match': revision.match.id,
  'sequence': revision.sequence,
  'observed_at': revision.observedAt.millisecondsSinceEpoch,
  'payload': revision.payload,
}).withEvidence([(type: tbaMatchRevisionEntity.type, id: revision.id)]);
