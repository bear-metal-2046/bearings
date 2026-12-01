import 'analysis.dart';
import 'forms.dart';
import 'json_helpers.dart';
import 'sources.dart';
import 'team_cards.dart';
import 'value.dart';
import 'views.dart';

class GamePackOutputs {
  GamePackOutputs({
    List<GamePackTeamCardLayout> layouts = const [],
    List<GamePackTeamSort> sorts = const [],
    List<GamePackTeamFilter> filters = const [],
    List<GamePackWorksheet> sheets = const [],
  }) : layouts = List.unmodifiable(layouts),
       sorts = List.unmodifiable(sorts),
       filters = List.unmodifiable(filters),
       sheets = List.unmodifiable(sheets);

  final List<GamePackTeamCardLayout> layouts;
  final List<GamePackTeamSort> sorts;
  final List<GamePackTeamFilter> filters;
  final List<GamePackWorksheet> sheets;

  factory GamePackOutputs.fromJson(Map<String, dynamic> json) =>
      GamePackOutputs(
        layouts: readDecodedList(
          json['layouts'],
          GamePackTeamCardLayout.fromJson,
          optional: true,
          context: 'layouts',
        ),
        sorts: readDecodedList(
          json['sorts'],
          GamePackTeamSort.fromJson,
          optional: true,
          context: 'sorts',
        ),
        filters: readDecodedList(
          json['filters'],
          GamePackTeamFilter.fromJson,
          optional: true,
          context: 'filters',
        ),
        sheets: readDecodedList(
          json['sheets'],
          GamePackWorksheet.fromJson,
          optional: true,
          context: 'sheets',
        ),
      );

  Map<String, Object> toJson() => {
    'layouts': layouts.map((item) => item.toJson()).toList(),
    'sorts': sorts.map((item) => item.toJson()).toList(),
    'filters': filters.map((item) => item.toJson()).toList(),
    'sheets': sheets.map((item) => item.toJson()).toList(),
  };

  void validate(GamePackAnalysis analysis, List<GamePackForm> forms) {
    final kinds = <GamePackTeamCardKind>{};
    for (final layout in layouts) {
      if (!kinds.add(layout.kind)) {
        throw FormatException('Duplicate ${layout.kind.label} layout.');
      }
      layout.validate(analysis);
    }
    final ids = <String>{};
    void check(String id, String label) {
      validateGamePackIdentifier(id);
      validateGamePackLabel(label);
      if (!ids.add(id)) {
        throw FormatException('Duplicate output identifier $id.');
      }
    }

    for (final sort in sorts) {
      check(sort.id, sort.label);
      sort.validate(analysis);
    }
    for (final filter in filters) {
      check(filter.id, filter.label);
      filter.validate(analysis);
    }
    final names = <String>{};
    if (sheets.length > 32) {
      throw const FormatException('A workbook supports up to 32 sheets.');
    }
    for (final sheet in sheets) {
      check(sheet.id, sheet.name);
      if (!names.add(sheet.name.toLowerCase())) {
        throw FormatException('Duplicate sheet name ${sheet.name}.');
      }
      sheet.validate(analysis, forms);
    }
  }
}

class GamePackTeamSort {
  const GamePackTeamSort({
    required this.id,
    required this.label,
    required this.output,
    this.ascending = false,
  });

  final String id;
  final String label;
  final GamePackResultRef output;
  final bool ascending;

  factory GamePackTeamSort.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('list')) {
      throw const FormatException(
        'Team sorts are shared. Remove the list setting.',
      );
    }
    return GamePackTeamSort(
      id: readRequiredString(json, 'id'),
      label: readRequiredString(json, 'label'),
      output: readGamePackResult(json),
      ascending: json['ascending'] == true,
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'label': label,
    ...writeGamePackResult(output),
    if (ascending) 'ascending': true,
  };

  void validate(GamePackAnalysis analysis) {
    final type = validateGamePackViewOutput(
      analysis,
      output,
      label,
      scope: GamePackGrain.team,
    );
    if (!GamePackCardMetric.supports(type)) {
      throw FormatException('$label needs a number, text, or yes/no field.');
    }
  }
}

enum GamePackFilterTest {
  equals('Is'),
  notEquals('Isn’t'),
  atLeast('At least'),
  atMost('At most'),
  contains('Contains'),
  reported('Has a value'),
  missing('Has no value');

  const GamePackFilterTest(this.label);
  final String label;

  bool get needsValue => this != reported && this != missing;

  bool supports(GamePackType type) => switch (this) {
    atLeast || atMost => GamePackType.number.accepts(type),
    contains => type == GamePackType.text,
    equals || notEquals => GamePackCardMetric.supports(type),
    _ => true,
  };
}

class GamePackTeamFilter {
  const GamePackTeamFilter({
    required this.id,
    required this.label,
    required this.output,
    required this.test,
    this.value,
  });

  final String id;
  final String label;
  final GamePackResultRef output;
  final GamePackFilterTest test;
  final Object? value;

  factory GamePackTeamFilter.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('list')) {
      throw const FormatException(
        'Team filters are shared. Remove the list setting.',
      );
    }
    return GamePackTeamFilter(
      id: readRequiredString(json, 'id'),
      label: readRequiredString(json, 'label'),
      output: readGamePackResult(json),
      test: readEnumValue(GamePackFilterTest.values, json['test']),
      value: json['value'],
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'label': label,
    ...writeGamePackResult(output),
    'test': test.name,
    'value': ?value,
  };

  void validate(GamePackAnalysis analysis) {
    final type = validateGamePackViewOutput(
      analysis,
      output,
      label,
      scope: GamePackGrain.team,
    );
    final parsed = value == null
        ? GamePackValue.missing
        : GamePackValue.of(value);
    if (!test.supports(type) ||
        test.needsValue && (!parsed.isKnown || !type.acceptsValue(parsed))) {
      throw FormatException(
        'Choose a compatible condition and value for $label.',
      );
    }
  }

  bool matches(GamePackValue actual) {
    if (test == GamePackFilterTest.reported) return actual.isKnown;
    if (test == GamePackFilterTest.missing) return !actual.isKnown;
    if (!actual.isKnown) return false;
    final raw = actual.data;
    return switch (test) {
      GamePackFilterTest.equals => raw == value,
      GamePackFilterTest.notEquals => raw != value,
      GamePackFilterTest.atLeast => raw is num && raw >= (value as num),
      GamePackFilterTest.atMost => raw is num && raw <= (value as num),
      GamePackFilterTest.contains =>
        raw is String &&
            raw.toLowerCase().contains((value as String).toLowerCase()),
      _ => false,
    };
  }
}

int compareGamePackTeamValues(
  GamePackValue left,
  GamePackValue right, {
  required bool ascending,
}) {
  if (left.isKnown != right.isKnown) return left.isKnown ? -1 : 1;
  final order = switch ((left.data, right.data)) {
    (final num a, final num b) => a.compareTo(b),
    (final String a, final String b) => a.toLowerCase().compareTo(
      b.toLowerCase(),
    ),
    (final bool a, final bool b) => (a ? 1 : 0).compareTo(b ? 1 : 0),
    _ => 0,
  };
  return ascending ? order : -order;
}

enum GamePackSheetRows {
  teams('Team Summary', 'One row per team'),
  matches('Match Results', 'One row per team in a match'),
  reports('Scouting Reports', 'One row per submission'),
  calculation('From a Calculation', 'Rows from a calculated table');

  const GamePackSheetRows(this.label, this.description);
  final String label;
  final String description;

  GamePackGrain? get scope => switch (this) {
    teams => GamePackGrain.team,
    matches => GamePackGrain.teamMatch,
    _ => null,
  };
}

enum GamePackColumnInfo {
  teamNumber('Team number'),
  teamName('Team name'),
  teamKey('Team key'),
  match('Match'),
  alliance('Alliance'),
  station('Station'),
  reportId('Report ID'),
  capturedAt('Captured at (UTC)'),
  scout('Scout');

  const GamePackColumnInfo(this.label);
  final String label;

  bool canUse(GamePackSheetRows rows, {GamePackFormKind? form}) =>
      switch (this) {
        teamNumber || teamName || teamKey =>
          rows != GamePackSheetRows.calculation &&
              (rows != GamePackSheetRows.reports ||
                  form != GamePackFormKind.strategy),
        match =>
          rows == GamePackSheetRows.matches ||
              rows == GamePackSheetRows.reports &&
                  [
                    GamePackFormKind.match,
                    GamePackFormKind.strategy,
                    GamePackFormKind.notes,
                  ].contains(form),
        alliance || station =>
          rows == GamePackSheetRows.matches ||
              rows == GamePackSheetRows.reports &&
                  [
                    GamePackFormKind.match,
                    GamePackFormKind.strategy,
                  ].contains(form),
        _ => rows == GamePackSheetRows.reports,
      };
}

class GamePackWorksheetColumn {
  const GamePackWorksheetColumn({
    required this.id,
    required this.heading,
    this.info,
    this.output,
    this.path,
  });

  final String id;
  final String heading;
  final GamePackColumnInfo? info;
  final GamePackResultRef? output;
  final String? path;

  factory GamePackWorksheetColumn.fromJson(Map<String, dynamic> json) =>
      GamePackWorksheetColumn(
        id: readRequiredString(json, 'id'),
        heading: readRequiredString(json, 'heading'),
        info: json['info'] == null
            ? null
            : readEnumValue(GamePackColumnInfo.values, json['info']),
        output: json['result'] == null ? null : readGamePackResult(json),
        path: readOptionalString(json, 'path'),
      );

  Map<String, Object> toJson() => {
    'id': id,
    'heading': heading,
    if (info case final field?) 'info': field.name,
    if (output case final ref?) ...writeGamePackResult(ref),
    'path': ?path,
  };
}

typedef GamePackWorksheetRow = ({
  GamePackScope? scope,
  GamePackValue? report,
  List<GamePackValue> cells,
});

class GamePackWorksheet {
  GamePackWorksheet({
    required this.id,
    required this.name,
    required this.rows,
    required List<GamePackWorksheetColumn> columns,
    this.form,
    this.table,
    this.includeUnscouted = false,
  }) : columns = List.unmodifiable(columns);

  final String id;
  final String name;
  final GamePackSheetRows rows;
  final List<GamePackWorksheetColumn> columns;
  final String? form;
  final GamePackResultRef? table;
  final bool includeUnscouted;

  static bool validName(String name) =>
      name.isNotEmpty &&
      name.trim() == name &&
      name.length <= 31 &&
      !RegExp(r"[\[\]:*?/\\\x00-\x1f]").hasMatch(name) &&
      !name.startsWith("'") &&
      !name.endsWith("'") &&
      name.toLowerCase() != 'history';

  factory GamePackWorksheet.fromJson(Map<String, dynamic> json) =>
      GamePackWorksheet(
        id: readRequiredString(json, 'id'),
        name: readRequiredString(json, 'name'),
        rows: readEnumValue(GamePackSheetRows.values, json['rows']),
        columns: readDecodedList(
          json['columns'],
          GamePackWorksheetColumn.fromJson,
          optional: true,
          context: 'worksheet columns',
        ),
        form: readOptionalString(json, 'form'),
        table: json['table'] == null
            ? null
            : readGamePackResult(json, key: 'table'),
        includeUnscouted: json['includeUnscouted'] == true,
      );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'rows': rows.name,
    'columns': columns.map((column) => column.toJson()).toList(),
    'form': ?form,
    if (table case final ref?) ...writeGamePackResult(ref, key: 'table'),
    if (includeUnscouted) 'includeUnscouted': true,
  };

  static bool supportsTable(GamePackResultInfo info) =>
      info.grain == GamePackGrain.event &&
      info.type.kind == GamePackTypeKind.list &&
      info.type.element!.kind == GamePackTypeKind.record;

  void validate(GamePackAnalysis analysis, List<GamePackForm> forms) {
    if (!validName(name)) {
      throw FormatException(
        'Choose an Excel sheet name of 1–31 characters for $name.',
      );
    }
    if (columns.isEmpty || columns.length > 256) {
      throw FormatException('Add 1–256 columns to $name.');
    }
    final selected = forms.where((item) => item.id == form).firstOrNull;
    if (rows == GamePackSheetRows.reports && selected == null) {
      throw FormatException('$name needs a scouting form.');
    }
    final tableInfo = rows == GamePackSheetRows.calculation && table != null
        ? analysis.resultInfo(table!)
        : null;
    if (rows == GamePackSheetRows.calculation &&
        (tableInfo == null || !supportsTable(tableInfo))) {
      throw FormatException(
        '$name needs an event calculation that returns a table.',
      );
    }
    final headings = <String>{};
    final ids = <String>{};
    for (final column in columns) {
      validateGamePackIdentifier(column.id);
      validateGamePackLabel(column.heading);
      if (!ids.add(column.id) || !headings.add(column.heading.toLowerCase())) {
        throw FormatException('Duplicate column ${column.heading} in $name.');
      }
      if ([column.info, column.output, column.path].nonNulls.length != 1) {
        throw FormatException('Choose a source for ${column.heading}.');
      }
      if (column.output case final ref?) {
        final scope = rows.scope;
        if (scope == null) {
          throw FormatException('${column.heading} needs team or match rows.');
        }
        validateGamePackViewOutput(analysis, ref, column.heading, scope: scope);
      } else if (column.path case final key?) {
        final allowed = switch (rows) {
          GamePackSheetRows.reports => selected!.controls.any(
            (control) => control.field == key,
          ),
          GamePackSheetRows.calculation => GamePackCardChart.columns(
            tableInfo!.type,
          ).containsKey(key),
          _ => false,
        };
        if (!allowed) {
          throw FormatException(
            'Unknown column source for ${column.heading} in $name.',
          );
        }
      } else if (!column.info!.canUse(rows, form: selected?.kind)) {
        throw FormatException(
          '${column.heading} is unavailable for this type of sheet.',
        );
      }
    }
  }

  Iterable<List<GamePackValue>> values(
    GamePackAnalysisSession session, {
    Map<String, String> teamNames = const {},
    Map<String, String> scoutNames = const {},
    Set<String> teams = const {},
    bool includeScout = false,
  }) => valuesWithContext(
    session,
    teamNames: teamNames,
    scoutNames: scoutNames,
    teams: teams,
    includeScout: includeScout,
  ).map((row) => row.cells);

  Iterable<GamePackWorksheetRow> valuesWithContext(
    GamePackAnalysisSession session, {
    Map<String, String> teamNames = const {},
    Map<String, String> scoutNames = const {},
    Set<String> teams = const {},
    bool includeScout = false,
  }) sync* {
    bool includes(Object? team) =>
        teams.isEmpty || team == null || teams.contains(team);
    if (rows == GamePackSheetRows.reports) {
      for (final report in session.reportsFor(form!)) {
        final team = report.atPath('team').data;
        final match = report.atPath('match').data as String?;
        final alliance = report.atPath('alliance').data as String?;
        if (team != null) {
          if (!includes(team)) continue;
        } else if (teams.isNotEmpty && match != null && alliance != null) {
          final allianceTeams = session.teamsForAlliance(match, alliance);
          if (!allianceTeams.any(teams.contains)) continue;
        }
        final scope = match == null && team == null
            ? null
            : GamePackScope(
                event: session.event,
                match: match,
                team: team as String?,
                alliance: alliance,
                station: report.atPath('station').data as int?,
              );
        yield (
          scope: scope,
          report: report,
          cells: [
            for (final column in columns)
              if (column.path case final field?)
                report.atPath('answers.$field')
              else
                _reportInfo(
                  column.info!,
                  session,
                  report,
                  teamNames,
                  scoutNames,
                  includeScout,
                ),
          ],
        );
      }
      return;
    }
    if (rows == GamePackSheetRows.calculation) {
      final value = _safeEvaluate(
        session,
        table!,
        GamePackScope(event: session.event),
      );
      if (value.data case final List<GamePackValue> items) {
        for (final item in items) {
          final rawTeam =
              item.atPath('team').data ?? item.atPath('team_key').data;
          if (!includes(rawTeam)) continue;
          final team = rawTeam is String ? rawTeam : null;
          final rawMatch = item.atPath('match').data;
          final match = rawMatch is String ? rawMatch : null;
          final rawAlliance = item.atPath('alliance').data;
          final alliance = rawAlliance is String ? rawAlliance : null;
          final scope = match == null && team == null
              ? null
              : GamePackScope(
                  event: session.event,
                  match: match,
                  team: team,
                  alliance: alliance,
                );
          yield (
            scope: scope,
            report: null,
            cells: [for (final column in columns) item.atPath(column.path!)],
          );
        }
      }
      return;
    }

    final scopes = rows == GamePackSheetRows.teams
        ? ({
            ...teamNames.keys,
            ...session.contexts(GamePackGrain.team).map((row) => row.team!),
          }.toList()..sort((a, b) => _number(a).compareTo(_number(b)))).map(
            (team) => GamePackScope(event: session.event, team: team),
          )
        : session.contexts(
            GamePackGrain.teamMatch,
            includeUnscouted: includeUnscouted,
          );
    for (final scope in scopes) {
      if (!includes(scope.team)) continue;
      yield (
        scope: scope,
        report: null,
        cells: [
          for (final column in columns)
            if (column.output case final ref?)
              _safeEvaluate(session, ref, scope)
            else
              _contextInfo(column.info!, session, scope, teamNames),
        ],
      );
    }
  }
}

GamePackValue _safeEvaluate(
  GamePackAnalysisSession session,
  GamePackResultRef ref,
  GamePackScope scope,
) {
  try {
    return session.evaluate(ref, scope: scope).result;
  } on GamePackLimitExceeded {
    return GamePackValue.unknown;
  }
}

int _number(String team) => int.tryParse(team.replaceFirst('frc', '')) ?? 0;
GamePackValue _teamNumber(Object? team) => team is String && _number(team) > 0
    ? GamePackValue.of(_number(team))
    : GamePackValue.missing;

GamePackValue _contextInfo(
  GamePackColumnInfo info,
  GamePackAnalysisSession session,
  GamePackScope scope,
  Map<String, String> names,
) => switch (info) {
  GamePackColumnInfo.teamNumber => _teamNumber(scope.team),
  GamePackColumnInfo.teamName => _optional(names[scope.team]),
  GamePackColumnInfo.teamKey => _optional(scope.team),
  GamePackColumnInfo.match =>
    session.evaluate(gamePackFieldRef('match_label'), scope: scope).result,
  GamePackColumnInfo.alliance => _optional(scope.alliance),
  GamePackColumnInfo.station => _station(scope.station),
  _ => GamePackValue.missing,
};

GamePackValue _reportInfo(
  GamePackColumnInfo info,
  GamePackAnalysisSession session,
  GamePackValue report,
  Map<String, String> names,
  Map<String, String> scoutNames,
  bool includeScout,
) => switch (info) {
  GamePackColumnInfo.teamNumber => _teamNumber(report.atPath('team').data),
  GamePackColumnInfo.teamName => _optional(names[report.atPath('team').data]),
  GamePackColumnInfo.teamKey => report.atPath('team'),
  GamePackColumnInfo.match => switch (report.atPath('match').data) {
    final String matchId =>
      session
          .evaluate(
            gamePackFieldRef('match_label'),
            scope: GamePackScope(event: session.event, match: matchId),
          )
          .result,
    _ => GamePackValue.missing,
  },
  GamePackColumnInfo.alliance => report.atPath('alliance'),
  GamePackColumnInfo.station => _station(report.atPath('station').data),
  GamePackColumnInfo.reportId => report.atPath('id'),
  GamePackColumnInfo.scout =>
    !includeScout
        ? GamePackValue.missing
        : switch (report.atPath('scout').data) {
            final String id => GamePackValue.of(scoutNames[id] ?? id),
            _ => GamePackValue.missing,
          },
  GamePackColumnInfo.capturedAt => switch (report.atPath('captured_at').data) {
    final int timestamp => GamePackValue.of(
      DateTime.fromMillisecondsSinceEpoch(
        timestamp,
        isUtc: true,
      ).toIso8601String(),
    ),
    _ => GamePackValue.missing,
  },
};

GamePackValue _station(Object? index) => index is int && index >= 0 && index < 6
    ? GamePackValue.of(index % 3 + 1)
    : GamePackValue.missing;

GamePackValue _optional(Object? value) =>
    value == null ? GamePackValue.missing : GamePackValue.of(value);
