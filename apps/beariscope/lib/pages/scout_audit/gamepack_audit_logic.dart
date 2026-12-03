import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';

enum GamePackAuditIssueType { incomplete, notInTba, duplicate, incorrect }

class GamePackAuditSlot {
  const GamePackAuditSlot({
    required this.position,
    required this.kind,
    this.teamKey,
    required this.roster,
  });

  final ScoutPosition position;
  final GamePackFormKind kind;
  final String? teamKey;
  final List<String> roster;
}

class GamePackIncompleteMatchIssue {
  const GamePackIncompleteMatchIssue({
    required this.matchId,
    required this.matchLabel,
    required this.matchNumber,
    required this.kind,
    required this.expectedCount,
    required this.scoutedCount,
    required this.missingSlots,
  });

  final String matchId;
  final String matchLabel;
  final int matchNumber;
  final GamePackFormKind kind;
  final int expectedCount;
  final int scoutedCount;
  final List<GamePackAuditSlot> missingSlots;
}

class GamePackNotInTbaIssue {
  const GamePackNotInTbaIssue({
    required this.report,
    required this.matchId,
    required this.matchLabel,
    required this.positionLabel,
    required this.teamLabel,
    this.scoutName,
  });

  final GamePackReport report;
  final String matchId;
  final String matchLabel;
  final String positionLabel;
  final String? teamLabel;
  final String? scoutName;
}

class GamePackDuplicateIssue {
  const GamePackDuplicateIssue({
    required this.matchId,
    required this.matchLabel,
    required this.kind,
    required this.station,
    required this.positionLabel,
    required this.teamKey,
    required this.entries,
    required this.identical,
    required this.diffByField,
    required this.roster,
  });

  final String matchId;
  final String matchLabel;
  final GamePackFormKind kind;
  final int? station;
  final String positionLabel;
  final String? teamKey;
  final List<GamePackReport> entries;
  final bool identical;
  final Map<
    String,
    List<({GamePackReport report, String? scoutName, String value})>
  >
  diffByField;
  final List<String> roster;
}

class GamePackIncorrectDataIssue {
  const GamePackIncorrectDataIssue({
    required this.calculationId,
    required this.metricLabel,
    required this.matchId,
    required this.matchLabel,
    required this.alliance,
    required this.scouted,
    required this.official,
    required this.deviationPercent,
    required this.reports,
    required this.roster,
  });

  final String calculationId;
  final String metricLabel;
  final String matchId;
  final String matchLabel;
  final String alliance;
  final num scouted;
  final num official;
  final double deviationPercent;
  final List<GamePackReport> reports;
  final List<String> roster;
}

class GamePackAuditSnapshot {
  const GamePackAuditSnapshot({
    required this.incompleteMatches,
    required this.notInTba,
    required this.duplicates,
    required this.incorrectData,
    required this.matchById,
    required this.scoutNames,
  });

  final List<GamePackIncompleteMatchIssue> incompleteMatches;
  final List<GamePackNotInTbaIssue> notInTba;
  final List<GamePackDuplicateIssue> duplicates;
  final List<GamePackIncorrectDataIssue> incorrectData;
  final Map<String, CompetitionMatch> matchById;
  final Map<String, String> scoutNames;

  int get totalCount =>
      incompleteMatches.length +
      notInTba.length +
      duplicates.length +
      incorrectData.length;

  bool get isEmpty => totalCount == 0;
}

int compareMatchKeys(String a, String b) {
  (int, int, int) keyOf(String id) {
    final code = id.contains('_') ? id.split('_').last : id;
    final qm = RegExp(r'^qm(\d+)$').firstMatch(code);
    if (qm != null) return (0, 0, int.parse(qm.group(1)!));
    final sf = RegExp(r'^sf(\d+)m(\d+)$').firstMatch(code);
    if (sf != null) {
      return (1, int.parse(sf.group(1)!), int.parse(sf.group(2)!));
    }
    final f = RegExp(r'^f(\d+)m(\d+)$').firstMatch(code);
    if (f != null) {
      return (2, int.parse(f.group(1)!), int.parse(f.group(2)!));
    }
    return (3, 0, 0);
  }

  final ka = keyOf(a);
  final kb = keyOf(b);
  final level = ka.$1.compareTo(kb.$1);
  if (level != 0) return level;
  final setOrder = ka.$2.compareTo(kb.$2);
  if (setOrder != 0) return setOrder;
  final matchOrder = ka.$3.compareTo(kb.$3);
  return matchOrder != 0 ? matchOrder : a.compareTo(b);
}

String? allianceForStation(int? station) => switch (station) {
  0 || 1 || 2 || 6 => 'red',
  3 || 4 || 5 || 7 => 'blue',
  _ => null,
};

List<String> allianceRoster(CompetitionMatch? match, String? alliance) {
  if (match == null || alliance == null) return const [];
  final lineup = alliance == 'red'
      ? match.red
      : alliance == 'blue'
      ? match.blue
      : null;
  return [for (final team in lineup?.teams ?? const []) team.id];
}

GamePackAuditSnapshot buildGamePackAuditSnapshot(
  GamePackEventAnalysis analysis, {
  required double threshold,
  Map<String, String> scoutNames = const {},
}) {
  final definition = analysis.gamePack.definition;
  final formsById = {
    for (final form in definition.forms)
      if (form.kind == GamePackFormKind.match ||
          form.kind == GamePackFormKind.strategy)
        form.id: form,
  };
  final hasMatchForm = definition.formFor(GamePackFormKind.match) != null;
  final hasStrategyForm = definition.formFor(GamePackFormKind.strategy) != null;

  final activeReports = activeGamePackReports(analysis.reports)
      .where(
        (row) =>
            !row.isRetraction &&
            row.gamePack.id == analysis.gamePack.id &&
            row.match != null &&
            formsById.containsKey(row.formId),
      )
      .toList();

  final matchById = {for (final match in analysis.schedule) match.id: match};
  final qualMatches =
      analysis.schedule
          .where((match) => match.level == 'qm' && !match.practice)
          .toList()
        ..sort((a, b) => a.matchNumber.compareTo(b.matchNumber));

  // Track latest scouted or officially played qualification match per form kind.
  final furthest = <GamePackFormKind, int>{};
  for (final match in qualMatches) {
    final played =
        (match.red?.score ?? -1) >= 0 && (match.blue?.score ?? -1) >= 0;
    if (!played) continue;
    if (hasMatchForm &&
        match.matchNumber > (furthest[GamePackFormKind.match] ?? 0)) {
      furthest[GamePackFormKind.match] = match.matchNumber;
    }
    if (hasStrategyForm &&
        match.matchNumber > (furthest[GamePackFormKind.strategy] ?? 0)) {
      furthest[GamePackFormKind.strategy] = match.matchNumber;
    }
  }

  final reportedBySlot =
      <(String, GamePackFormKind, int?, String?), List<GamePackReport>>{};
  final notInTba = <GamePackNotInTbaIssue>[];

  for (final row in activeReports) {
    final matchId = row.match!.id;
    final kind = formsById[row.formId]!.kind;
    final slotTeam = row.station == null && kind == GamePackFormKind.match
        ? row.team?.id
        : null;
    reportedBySlot
        .putIfAbsent((matchId, kind, row.station, slotTeam), () => [])
        .add(row);

    final match = matchById[matchId];
    if (match == null) {
      final pos =
          ScoutPosition.fromPosIndex(row.station)?.displayName ?? kind.label;
      notInTba.add(
        GamePackNotInTbaIssue(
          report: row,
          matchId: matchId,
          matchLabel: formatGamePackMatchKey(matchId),
          positionLabel: pos,
          teamLabel: row.team?.id.replaceFirst('frc', ''),
          scoutName: row.scout == null ? null : scoutNames[row.scout!.id],
        ),
      );
      continue;
    }
    if (kind == GamePackFormKind.match && row.team != null) {
      final teamsInMatch = {
        for (final t in match.red?.teams ?? const []) t.id,
        for (final t in match.blue?.teams ?? const []) t.id,
      };
      if (teamsInMatch.isNotEmpty && !teamsInMatch.contains(row.team!.id)) {
        final pos =
            ScoutPosition.fromPosIndex(row.station)?.displayName ?? 'Match';
        notInTba.add(
          GamePackNotInTbaIssue(
            report: row,
            matchId: matchId,
            matchLabel: formatGamePackMatchKey(matchId),
            positionLabel: '$pos · Team not in alliance',
            teamLabel: row.team!.id.replaceFirst('frc', ''),
            scoutName: row.scout == null ? null : scoutNames[row.scout!.id],
          ),
        );
      }
    }
    if (!match.practice && match.level == 'qm') {
      if (match.matchNumber > (furthest[kind] ?? 0)) {
        furthest[kind] = match.matchNumber;
      }
    }
  }

  final incompleteMatches = <GamePackIncompleteMatchIssue>[];
  for (final match in qualMatches) {
    if (hasMatchForm &&
        match.matchNumber <= (furthest[GamePackFormKind.match] ?? 0)) {
      final missing = <GamePackAuditSlot>[];
      var expected = 0;
      var scouted = 0;
      for (final position in ScoutPosition.values.where((p) => !p.isStrategy)) {
        final roster = allianceRoster(match, position.isRed ? 'red' : 'blue');
        if (position.allianceIndex >= roster.length) continue;
        expected++;
        final teamKey = roster[position.allianceIndex];
        final present =
            reportedBySlot.containsKey((
              match.id,
              GamePackFormKind.match,
              position.posIndex,
              null,
            )) ||
            reportedBySlot.containsKey((
              match.id,
              GamePackFormKind.match,
              null,
              teamKey,
            ));
        if (present) {
          scouted++;
        } else {
          missing.add(
            GamePackAuditSlot(
              position: position,
              kind: GamePackFormKind.match,
              teamKey: teamKey,
              roster: roster,
            ),
          );
        }
      }
      if (missing.isNotEmpty) {
        incompleteMatches.add(
          GamePackIncompleteMatchIssue(
            matchId: match.id,
            matchLabel: formatGamePackMatchKey(match.id),
            matchNumber: match.matchNumber,
            kind: GamePackFormKind.match,
            expectedCount: expected,
            scoutedCount: scouted,
            missingSlots: missing,
          ),
        );
      }
    }

    if (hasStrategyForm &&
        match.matchNumber <= (furthest[GamePackFormKind.strategy] ?? 0)) {
      final missing = <GamePackAuditSlot>[];
      var expected = 0;
      var scouted = 0;
      for (final position in ScoutPosition.values.where((p) => p.isStrategy)) {
        final roster = allianceRoster(match, position.isRed ? 'red' : 'blue');
        if (roster.isEmpty) continue;
        expected++;
        final present = reportedBySlot.containsKey((
          match.id,
          GamePackFormKind.strategy,
          position.posIndex,
          null,
        ));
        if (present) {
          scouted++;
        } else {
          missing.add(
            GamePackAuditSlot(
              position: position,
              kind: GamePackFormKind.strategy,
              teamKey: null,
              roster: roster,
            ),
          );
        }
      }
      if (missing.isNotEmpty) {
        incompleteMatches.add(
          GamePackIncompleteMatchIssue(
            matchId: match.id,
            matchLabel: formatGamePackMatchKey(match.id),
            matchNumber: match.matchNumber,
            kind: GamePackFormKind.strategy,
            expectedCount: expected,
            scoutedCount: scouted,
            missingSlots: missing,
          ),
        );
      }
    }
  }

  final duplicates = <GamePackDuplicateIssue>[];
  for (final entry in reportedBySlot.entries) {
    final (matchId, kind, station, _) = entry.key;
    final docs = [...entry.value]
      ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    if (docs.length <= 1) continue;
    final position = ScoutPosition.fromPosIndex(station);
    final identical = docs
        .skip(1)
        .every(
          (row) =>
              canonicalJson(row.answers) == canonicalJson(docs.first.answers),
        );
    final diffByField =
        <
          String,
          List<({GamePackReport report, String? scoutName, String value})>
        >{};
    if (!identical) {
      final form = definition.formById(docs.first.formId);
      final decoded = {
        for (final doc in docs)
          doc.id: definition.decodeAnswers(doc.answers, formId: doc.formId),
      };
      for (final control in form.controls) {
        final values = [
          for (final doc in docs)
            (
              report: doc,
              scoutName: doc.scout == null ? null : scoutNames[doc.scout!.id],
              value: formatGamePackValue(
                decoded[doc.id]![control.field] ?? GamePackValue.missing,
              ),
            ),
        ];
        if (values.map((item) => item.value).toSet().length > 1) {
          final label =
              definition.fieldById[control.field]?.label ?? control.field;
          diffByField[label] = values;
        }
      }
    }
    final alliance = allianceForStation(station);
    duplicates.add(
      GamePackDuplicateIssue(
        matchId: matchId,
        matchLabel: formatGamePackMatchKey(matchId),
        kind: kind,
        station: station,
        positionLabel: position?.displayName ?? kind.label,
        teamKey: docs.first.team?.id,
        entries: docs,
        identical: identical,
        diffByField: diffByField,
        roster: allianceRoster(matchById[matchId], alliance),
      ),
    );
  }
  duplicates.sort((a, b) => compareMatchKeys(a.matchId, b.matchId));

  final incorrectData = <GamePackIncorrectDataIssue>[];
  final comparisons = definition.analysis.compareCalculations;
  if (comparisons.isNotEmpty) {
    final session = analysis.session(
      definition.analysis,
      compareThresholdOverride: threshold,
      compareIncludeUnflagged: false,
    );
    final eventScope = GamePackScope(event: analysis.event);
    for (final cmp in comparisons) {
      GamePackValue result;
      try {
        result = session.evaluate((
          graph: cmp.calculationId,
          output: definition.analysis
              .calculationById(cmp.calculationId)!
              .result,
        ), scope: eventScope).result;
      } on GamePackLimitExceeded {
        continue;
      }
      if (result.data case final List<GamePackValue> rows) {
        for (final item in rows) {
          final matchId = item.atPath('match').data as String?;
          final alliance = item.atPath('alliance').data as String?;
          final scouted = item.atPath('scouted').data as num?;
          final official = item.atPath('official').data as num?;
          final deviation = item.atPath('deviation_percent').data as num?;
          final flagged = item.atPath('flagged').data == true;
          if (!flagged ||
              matchId == null ||
              alliance == null ||
              scouted == null ||
              official == null ||
              deviation == null) {
            continue;
          }
          final roster = allianceRoster(matchById[matchId], alliance);
          final allianceReports =
              activeReports.where((row) {
                if (row.match?.id != matchId) return false;
                final stationAlliance = allianceForStation(row.station);
                if (stationAlliance != null) return stationAlliance == alliance;
                return row.team != null && roster.contains(row.team!.id);
              }).toList()..sort(
                (a, b) => (a.station ?? 99).compareTo(b.station ?? 99),
              );

          incorrectData.add(
            GamePackIncorrectDataIssue(
              calculationId: cmp.calculationId,
              metricLabel: cmp.label,
              matchId: matchId,
              matchLabel: formatGamePackMatchKey(matchId),
              alliance: alliance,
              scouted: scouted,
              official: official,
              deviationPercent: deviation.toDouble(),
              reports: allianceReports,
              roster: roster,
            ),
          );
        }
      }
    }
    incorrectData.sort((a, b) {
      final m = compareMatchKeys(a.matchId, b.matchId);
      return m != 0 ? m : a.alliance.compareTo(b.alliance);
    });
  }

  notInTba.sort((a, b) => compareMatchKeys(a.matchId, b.matchId));

  return GamePackAuditSnapshot(
    incompleteMatches: incompleteMatches,
    notInTba: notInTba,
    duplicates: duplicates,
    incorrectData: incorrectData,
    matchById: matchById,
    scoutNames: scoutNames,
  );
}
