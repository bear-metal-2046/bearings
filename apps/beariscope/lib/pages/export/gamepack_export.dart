import 'package:beariscope/pages/export/export_options.dart';
import 'package:beariscope/pages/export/save_helper.dart';
import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:beariscope/pages/main_view.dart';
import 'package:beariscope/pages/scout_audit/gamepack_audit_logic.dart';
import 'package:beariscope/pages/scout_audit/gamepack_audit_provider.dart';
import 'package:core/core.dart';
import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:ui/ui.dart';

class GamePackExportPage extends ConsumerStatefulWidget {
  const GamePackExportPage({super.key, required this.event});

  final String event;

  @override
  ConsumerState<GamePackExportPage> createState() => _GamePackExportPageState();
}

class _GamePackExportPageState extends ConsumerState<GamePackExportPage> {
  final _excluded = <String>{};
  final _firstMatch = TextEditingController();
  final _lastMatch = TextEditingController();
  final _selectedTeams = <String>{};

  bool _filterByTeam = false;
  bool _filterByMatchRange = false;
  bool _includeScout = false;
  bool _anonymizeScouts = false;
  bool _colorCodeAccuracy = false;
  bool _applyScaling = false;
  bool _includeCorrectionTodoList = false;
  ColorThresholds _colorThresholds = ColorThresholds.defaults;
  CorrectionThresholds _correctionThresholds = CorrectionThresholds.defaults;
  bool _saving = false;

  @override
  void dispose() {
    _firstMatch.dispose();
    _lastMatch.dispose();
    super.dispose();
  }

  (int? first, int? last) _parsedMatchRange() {
    if (!_filterByMatchRange) return (null, null);
    int? parse(TextEditingController input) {
      final text = input.text.trim();
      if (text.isEmpty) return null;
      final number = int.tryParse(text);
      if (number == null || number < 1) {
        throw const FormatException('Enter a positive qualification number.');
      }
      return number;
    }

    final first = parse(_firstMatch);
    final last = parse(_lastMatch);
    if (first != null && last != null && first > last) {
      throw const FormatException(
        'The first qualification must precede the last.',
      );
    }
    return (first, last);
  }

  Future<void> _save(
    GamePackEventAnalysis analysis,
    Map<String, String> roster,
    Map<String, String> scoutNames,
    GamePackAuditSnapshot? auditSnapshot, {
    required bool canExportScout,
  }) async {
    setState(() => _saving = true);
    try {
      final (first, last) = _parsedMatchRange();
      final teams = _filterByTeam
          ? Set<String>.from(_selectedTeams)
          : const <String>{};
      if (_filterByTeam && teams.isEmpty) {
        throw const FormatException(
          'Select at least one team, or turn off team filtering.',
        );
      }
      final bytes = buildGamePackWorkbook(
        analysis: analysis,
        sheets: analysis.gamePack.definition.outputs.sheets.where(
          (sheet) => !_excluded.contains(sheet.id),
        ),
        teamNames: roster,
        scoutNames: scoutNames,
        includeScout: _includeScout && canExportScout,
        anonymizeScouts: _anonymizeScouts,
        teams: teams,
        matchFrom: first,
        matchTo: last,
        colorCodeAccuracy: _colorCodeAccuracy,
        colorThresholds: _colorThresholds,
        applyScaling: _applyScaling,
        correctionThresholds: _correctionThresholds,
        includeCorrectionTodoList: _includeCorrectionTodoList,
        auditSnapshot: auditSnapshot,
      );
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      if (mounted) {
        await saveOrShareExcel(context, bytes, '${widget.event}_$stamp.xlsx');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Export failed. $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = MainViewController.of(context);
    final canExportScout =
        ref
            .watch(permissionCheckerProvider)
            ?.hasPermission(PermissionKey.scoutsRead) ==
        true;
    final analysis = ref.watch(gamePackEventAnalysisProvider(widget.event));
    final competitionTeams =
        (ref.watch(competitionTeamsProvider(widget.event)).value?.items ??
                const <CompetitionTeam>[])
            .toList()
          ..sort((a, b) => a.number.compareTo(b.number));
    final roster = {
      for (final team in competitionTeams)
        team.id: team.nickname ?? team.name ?? 'Team ${team.number}',
    };
    final scouts = ref.watch(scoutRosterProvider).value ?? const <Scout>[];
    final scoutNames = {for (final s in scouts) s.uuid: s.name};
    final auditSnapshot = ref
        .watch(gamePackAuditSnapshotProvider(widget.event))
        .value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Export Data'),
        leading: controller.isDesktop
            ? null
            : IconButton(
                icon: const Icon(LucideIcons.menu),
                onPressed: controller.openDrawer,
              ),
      ),
      body: analysis.when(
        loading: () => const Center(child: BearingsSpinner()),
        error: (error, _) => BearingsStatusView(
          icon: LucideIcons.circleAlert,
          title: 'Export unavailable',
          subtitle: '$error',
        ),
        data: (pack) {
          if (pack == null) {
            return const Center(child: Text('No GamePack assigned'));
          }
          final outputs = pack.gamePack.definition.outputs;
          final sheets = outputs.sheets;
          if (sheets.isEmpty && auditSnapshot == null) {
            return const BearingsStatusView(
              title: 'No export sheets',
              subtitle:
                  'Set up a workbook in GamePack Builder under Export Sheets.',
              icon: LucideIcons.table,
            );
          }

          int? firstMatch;
          int? lastMatch;
          var validRange = true;
          try {
            (firstMatch, lastMatch) = _parsedMatchRange();
          } on FormatException {
            validRange = false;
          }
          final filteredAnalysis = _filterMatchesIfNeeded(
            pack,
            matchFrom: validRange ? firstMatch : null,
            matchTo: validRange ? lastMatch : null,
          );
          final previewTeams = _filterByTeam
              ? _selectedTeams
              : const <String>{};
          final previewSession = filteredAnalysis.session(
            filteredAnalysis.gamePack.definition.analysis,
            scaleMinDeviation: _applyScaling
                ? _correctionThresholds.minDeviation
                : 0.0,
            scaleMaxScalar: _applyScaling
                ? _correctionThresholds.maxScalar
                : null,
          );
          final selectedSheets = sheets
              .where((sheet) => !_excluded.contains(sheet.id))
              .toList();
          final hasScoutColumn = selectedSheets.any(
            (sheet) => sheet.columns.any(
              (column) => column.info == GamePackColumnInfo.scout,
            ),
          );
          final hasCompareRules =
              pack.gamePack.definition.analysis.compareCalculations.isNotEmpty;
          final hasScaleRules =
              pack.gamePack.definition.analysis.scaleCalculations.isNotEmpty;

          return BearingsCardList(
            children: [
              if (pack.offline)
                const Card.outlined(
                  child: ListTile(
                    leading: Icon(LucideIcons.cloudOff),
                    title: Text('Exporting cached records'),
                    subtitle: Text(
                      'Connect to sync the newest reports before exporting.',
                    ),
                  ),
                ),
              BearingsSettingGroup(
                title: 'Worksheets',
                children: [
                  if (sheets.isEmpty)
                    const ListTile(
                      title: Text('No custom GamePack sheets configured'),
                      subtitle: Text(
                        'You can still export the Correction To-Do List below.',
                      ),
                    ),
                  for (final sheet in sheets)
                    CheckboxListTile(
                      title: Text(sheet.name),
                      subtitle: Text(
                        '${sheet.rows.description} · ${sheet.values(previewSession, teamNames: roster, teams: previewTeams).length} rows',
                      ),
                      value: !_excluded.contains(sheet.id),
                      onChanged: _saving
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                _excluded.remove(sheet.id);
                              } else {
                                _excluded.add(sheet.id);
                              }
                            }),
                    ),
                  if (auditSnapshot != null)
                    CheckboxListTile(
                      title: const Text('Correction To-Do List'),
                      subtitle: Text(
                        '${auditSnapshot.totalCount} open Scout Audit ${auditSnapshot.totalCount == 1 ? 'issue' : 'issues'}',
                      ),
                      value: _includeCorrectionTodoList,
                      onChanged: _saving
                          ? null
                          : (checked) => setState(
                              () =>
                                  _includeCorrectionTodoList = checked == true,
                            ),
                    ),
                ],
              ),
              BearingsSettingGroup(
                title: 'Filters',
                children: [
                  SwitchListTile(
                    title: const Text('Filter by team'),
                    subtitle: Text(
                      _filterByTeam
                          ? '${_selectedTeams.length} of ${competitionTeams.length} teams selected'
                          : 'Include all ${competitionTeams.length} teams',
                    ),
                    value: _filterByTeam,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _filterByTeam = value;
                            if (value &&
                                _selectedTeams.isEmpty &&
                                competitionTeams.isNotEmpty) {
                              _selectedTeams.addAll(
                                competitionTeams.map((t) => t.id),
                              );
                            }
                          }),
                  ),
                  if (_filterByTeam)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Row(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () => setState(
                                        () => _selectedTeams.addAll(
                                          competitionTeams.map((t) => t.id),
                                        ),
                                      ),
                                child: const Text('Select all'),
                              ),
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () => setState(_selectedTeams.clear),
                                child: const Text('Clear'),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final team in competitionTeams)
                                FilterChip(
                                  label: Text('${team.number}'),
                                  selected: _selectedTeams.contains(team.id),
                                  onSelected: _saving
                                      ? null
                                      : (selected) => setState(() {
                                          if (selected) {
                                            _selectedTeams.add(team.id);
                                          } else {
                                            _selectedTeams.remove(team.id);
                                          }
                                        }),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  SwitchListTile(
                    title: const Text('Filter by match range'),
                    subtitle: Text(
                      _filterByMatchRange
                          ? 'Restrict qualification match rows'
                          : 'Include all scheduled and played matches',
                    ),
                    value: _filterByMatchRange,
                    onChanged: _saving
                        ? null
                        : (value) =>
                              setState(() => _filterByMatchRange = value),
                  ),
                  if (_filterByMatchRange)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _firstMatch,
                              enabled: !_saving,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'From qual #',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _lastMatch,
                              enabled: !_saving,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'To qual #',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (hasCompareRules || hasScaleRules)
                BearingsSettingGroup(
                  title: 'TBA Validation & Scaling',
                  children: [
                    if (hasCompareRules) ...[
                      SwitchListTile(
                        title: const Text('Color-code TBA accuracy'),
                        subtitle: const Text(
                          'Highlight match rows by deviation from official TBA scores',
                        ),
                        value: _colorCodeAccuracy,
                        onChanged: _saving
                            ? null
                            : (value) =>
                                  setState(() => _colorCodeAccuracy = value),
                      ),
                      if (_colorCodeAccuracy) ...[
                        _SliderRow(
                          label:
                              'Yellow threshold (${(_colorThresholds.good * 100).round()}%)',
                          value: _colorThresholds.good,
                          min: 0.05,
                          max: 0.40,
                          divisions: 7,
                          onChanged: _saving
                              ? null
                              : (v) => setState(
                                  () => _colorThresholds = _colorThresholds
                                      .copyWith(good: v),
                                ),
                        ),
                        _SliderRow(
                          label:
                              'Orange threshold (${(_colorThresholds.warning * 100).round()}%)',
                          value: _colorThresholds.warning,
                          min: 0.10,
                          max: 0.50,
                          divisions: 8,
                          onChanged: _saving
                              ? null
                              : (v) => setState(
                                  () => _colorThresholds = _colorThresholds
                                      .copyWith(warning: v),
                                ),
                        ),
                        _SliderRow(
                          label:
                              'Red threshold (${(_colorThresholds.bad * 100).round()}%)',
                          value: _colorThresholds.bad,
                          min: 0.15,
                          max: 0.60,
                          divisions: 9,
                          onChanged: _saving
                              ? null
                              : (v) => setState(
                                  () => _colorThresholds = _colorThresholds
                                      .copyWith(bad: v),
                                ),
                        ),
                      ],
                    ],
                    if (hasScaleRules) ...[
                      SwitchListTile(
                        title: const Text('Auto-correction scaling thresholds'),
                        subtitle: const Text(
                          'Clamp and deadband TBA score scaling during export',
                        ),
                        value: _applyScaling,
                        onChanged: _saving
                            ? null
                            : (value) => setState(() => _applyScaling = value),
                      ),
                      if (_applyScaling) ...[
                        _SliderRow(
                          label:
                              'Min deviation (${(_correctionThresholds.minDeviation * 100).round()}%)',
                          value: _correctionThresholds.minDeviation,
                          min: 0.0,
                          max: 0.25,
                          divisions: 5,
                          onChanged: _saving
                              ? null
                              : (v) => setState(
                                  () => _correctionThresholds =
                                      _correctionThresholds.copyWith(
                                        minDeviation: v,
                                      ),
                                ),
                        ),
                        _SliderRow(
                          label:
                              'Max scalar (${_correctionThresholds.maxScalar.toStringAsFixed(1)}x)',
                          value: _correctionThresholds.maxScalar,
                          min: 1.0,
                          max: 3.0,
                          divisions: 8,
                          onChanged: _saving
                              ? null
                              : (v) => setState(
                                  () => _correctionThresholds =
                                      _correctionThresholds.copyWith(
                                        maxScalar: v,
                                      ),
                                ),
                        ),
                      ],
                    ],
                  ],
                ),
              if (canExportScout && hasScoutColumn)
                BearingsSettingGroup(
                  title: 'Scout Privacy',
                  children: [
                    SwitchListTile(
                      title: const Text('Include scout names'),
                      value: _includeScout,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _includeScout = value),
                    ),
                    if (_includeScout)
                      SwitchListTile(
                        title: const Text('Anonymize scouters'),
                        subtitle: const Text(
                          'Replace scout names with Scout 1, Scout 2, …',
                        ),
                        value: _anonymizeScouts,
                        onChanged: _saving
                            ? null
                            : (value) =>
                                  setState(() => _anonymizeScouts = value),
                      ),
                  ],
                ),
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Text(
                        'Export preview',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Chip(
                            label: Text(
                              '${selectedSheets.length + (_includeCorrectionTodoList ? 1 : 0)} sheets',
                            ),
                          ),
                          Chip(
                            label: Text(
                              _filterByTeam
                                  ? '${_selectedTeams.length} teams'
                                  : 'All teams (${competitionTeams.length})',
                            ),
                          ),
                          if (_filterByMatchRange && validRange)
                            Chip(
                              label: Text(
                                'Qual ${firstMatch ?? 1}–${lastMatch ?? 'end'}',
                              ),
                            ),
                          if (_colorCodeAccuracy)
                            const Chip(label: Text('Accuracy colors')),
                          if (_applyScaling)
                            const Chip(label: Text('Bounded scaling')),
                          if (_includeScout && _anonymizeScouts)
                            const Chip(label: Text('Anonymized scouts')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed:
                    _saving ||
                        (selectedSheets.isEmpty && !_includeCorrectionTodoList)
                    ? null
                    : () => _save(
                        pack,
                        roster,
                        scoutNames,
                        auditSnapshot,
                        canExportScout: canExportScout,
                      ),
                icon: const Icon(LucideIcons.download),
                label: Text(
                  _saving ? 'Preparing workbook…' : 'Export Excel workbook',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

GamePackEventAnalysis _filterMatchesIfNeeded(
  GamePackEventAnalysis analysis, {
  int? matchFrom,
  int? matchTo,
}) {
  if (matchFrom == null && matchTo == null) return analysis;
  final qualification = RegExp(r'_qm([0-9]+)$');
  return analysis.filterMatches((match) {
    final number = int.tryParse(
      qualification.firstMatch(match)?.group(1) ?? '',
    );
    return number != null &&
        (matchFrom == null || number >= matchFrom) &&
        (matchTo == null || number <= matchTo);
  });
}

String sanitizeExcelSheetName(String raw, Set<String> usedNames) {
  final stripped = raw
      .replaceAll(RegExp(r'[\[\]\*\?:/\\]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final base = stripped.isEmpty ? 'Sheet' : stripped;
  var candidate = base.length <= 31 ? base : base.substring(0, 31).trim();
  if (candidate.isEmpty) candidate = 'Sheet';
  if (usedNames.add(candidate.toLowerCase())) return candidate;
  var suffixIndex = 2;
  while (true) {
    final suffix = ' ($suffixIndex)';
    final prefixLen = 31 - suffix.length;
    final prefix = base.length <= prefixLen
        ? base
        : base.substring(0, prefixLen).trimRight();
    final attempt = '$prefix$suffix';
    if (usedNames.add(attempt.toLowerCase())) return attempt;
    suffixIndex++;
  }
}

List<int> buildGamePackWorkbook({
  required GamePackEventAnalysis analysis,
  Iterable<GamePackWorksheet>? sheets,
  Map<String, String> teamNames = const {},
  Map<String, String> scoutNames = const {},
  bool includeScout = false,
  bool anonymizeScouts = false,
  Set<String> teams = const {},
  int? matchFrom,
  int? matchTo,
  bool colorCodeAccuracy = false,
  ColorThresholds colorThresholds = ColorThresholds.defaults,
  bool applyScaling = false,
  CorrectionThresholds correctionThresholds = CorrectionThresholds.defaults,
  bool includeCorrectionTodoList = false,
  GamePackAuditSnapshot? auditSnapshot,
}) {
  final filtered = _filterMatchesIfNeeded(
    analysis,
    matchFrom: matchFrom,
    matchTo: matchTo,
  );
  final chosen = (sheets ?? filtered.gamePack.definition.outputs.sheets)
      .toList();
  final hasTodoSheet = includeCorrectionTodoList && auditSnapshot != null;
  if (chosen.isEmpty && !hasTodoSheet) {
    throw StateError('Select at least one sheet to export.');
  }

  final effectiveScoutNames = <String, String>{...scoutNames};
  if (includeScout && anonymizeScouts) {
    final ids =
        filtered.reports
            .map((r) => r.scout?.id)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    for (final (idx, id) in ids.indexed) {
      effectiveScoutNames[id] = 'Scout ${idx + 1}';
    }
  }

  final session = filtered.session(
    filtered.gamePack.definition.analysis,
    scaleMinDeviation: applyScaling ? correctionThresholds.minDeviation : 0.0,
    scaleMaxScalar: applyScaling ? correctionThresholds.maxScalar : null,
  );

  // Build TBA deviation lookup when accuracy color-coding is enabled.
  final fieldDeviations = <(String, String, String), double>{};
  final allianceDeviations = <(String, String), double>{};
  if (colorCodeAccuracy &&
      filtered.gamePack.definition.analysis.compareCalculations.isNotEmpty) {
    final compareSession = filtered.session(
      filtered.gamePack.definition.analysis,
      compareIncludeUnflagged: true,
    );
    final eventScope = GamePackScope(event: filtered.event);
    for (final cmp
        in filtered.gamePack.definition.analysis.compareCalculations) {
      GamePackValue res;
      try {
        res = compareSession.evaluate((
          graph: cmp.calculationId,
          output: filtered.gamePack.definition.analysis
              .calculationById(cmp.calculationId)!
              .result,
        ), scope: eventScope).result;
      } on GamePackLimitExceeded {
        continue;
      }
      if (res.data case final List<GamePackValue> items) {
        for (final item in items) {
          final m = item.atPath('match').data as String?;
          final a = item.atPath('alliance').data as String?;
          final pct = item.atPath('deviation_percent').data as num?;
          if (m == null || a == null || pct == null) continue;
          final rel = pct.toDouble() / 100.0;
          if (cmp.scoutedField.isNotEmpty) {
            fieldDeviations[(m, a, cmp.scoutedField)] = rel;
          }
          if (cmp.extraScoutedField case final extra? when extra.isNotEmpty) {
            fieldDeviations[(m, a, extra)] = rel;
          }
          final prev = allianceDeviations[(m, a)];
          if (prev == null || rel > prev) {
            allianceDeviations[(m, a)] = rel;
          }
        }
      }
    }
  }

  ExcelColor? colorForDeviation(double? rel) {
    if (rel == null) return null;
    if (rel >= colorThresholds.bad) {
      return ExcelColor.fromHexString('#FEE2E2');
    }
    if (rel >= colorThresholds.warning) {
      return ExcelColor.fromHexString('#FFEDD5');
    }
    if (rel >= colorThresholds.good) {
      return ExcelColor.fromHexString('#FEF9C3');
    }
    return null;
  }

  final workbook = Excel.createExcel();
  final usedSheetNames = <String>{};
  String? firstSheetName;
  final headerStyle = CellStyle(
    bold: true,
    backgroundColorHex: ExcelColor.fromHexString('#DBEAFE'),
  );

  Sheet openSheet(String rawName) {
    final safeName = sanitizeExcelSheetName(rawName, usedSheetNames);
    if (firstSheetName == null) {
      firstSheetName = safeName;
      final defaultName = workbook.getDefaultSheet();
      if (defaultName != null && defaultName != safeName) {
        workbook.rename(defaultName, safeName);
      }
    }
    return workbook[safeName];
  }

  for (final config in chosen) {
    final sheet = openSheet(config.name);
    for (var col = 0; col < config.columns.length; col++) {
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0),
      );
      cell.value = TextCellValue(config.columns[col].heading);
      cell.cellStyle = headerStyle;
    }

    var rowIndex = 1;
    for (final row in config.valuesWithContext(
      session,
      teamNames: teamNames,
      scoutNames: effectiveScoutNames,
      teams: teams,
      includeScout: includeScout,
    )) {
      final matchId = row.scope?.match;
      final alliance = row.scope?.alliance;
      for (var col = 0; col < row.cells.length; col++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
        );
        cell.value = _valueCell(row.cells[col]);
        if (colorCodeAccuracy && matchId != null && alliance != null) {
          final column = config.columns[col];
          final fieldDev = column.path != null
              ? fieldDeviations[(matchId, alliance, column.path!)]
              : column.output != null
              ? fieldDeviations[(matchId, alliance, column.output!.output)]
              : null;
          final bgColor = colorForDeviation(
            fieldDev ??
                (column.path != null || column.output != null
                    ? allianceDeviations[(matchId, alliance)]
                    : null),
          );
          if (bgColor != null) {
            cell.cellStyle = CellStyle(backgroundColorHex: bgColor);
          }
        }
      }
      rowIndex++;
    }
  }

  if (hasTodoSheet) {
    final sheet = openSheet('Correction To-Do List');
    const headers = ['Issue Type', 'Match', 'Target', 'Details'];
    for (var col = 0; col < headers.length; col++) {
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0),
      );
      cell.value = TextCellValue(headers[col]);
      cell.cellStyle = headerStyle;
    }
    var rowIndex = 1;
    void addTodo(String type, String match, String target, String details) {
      final values = [type, match, target, details];
      for (var col = 0; col < values.length; col++) {
        sheet
            .cell(
              CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
            )
            .value = TextCellValue(
          values[col],
        );
      }
      rowIndex++;
    }

    for (final issue in auditSnapshot.incompleteMatches) {
      addTodo(
        'Incomplete Match',
        issue.matchLabel,
        issue.missingSlots
            .map(
              (s) =>
                  s.teamKey?.replaceFirst('frc', '') ?? s.position.displayName,
            )
            .join(', '),
        '${issue.scoutedCount}/${issue.expectedCount} scouted',
      );
    }
    for (final issue in auditSnapshot.notInTba) {
      addTodo(
        'Not in TBA',
        issue.matchLabel,
        issue.teamLabel != null
            ? 'Team ${issue.teamLabel}'
            : issue.positionLabel,
        issue.scoutName ?? issue.positionLabel,
      );
    }
    for (final issue in auditSnapshot.duplicates) {
      addTodo(
        'Duplicate',
        issue.matchLabel,
        issue.teamKey?.replaceFirst('frc', '') ?? issue.positionLabel,
        issue.identical
            ? '${issue.entries.length} identical reports'
            : '${issue.entries.length} conflicting reports (${issue.diffByField.length} fields differ)',
      );
    }
    for (final issue in auditSnapshot.incorrectData) {
      addTodo(
        'Incorrect Data',
        issue.matchLabel,
        '${issue.alliance.toUpperCase()} (${issue.metricLabel})',
        'Scouted ${issue.scouted} vs TBA ${issue.official} (${issue.deviationPercent.toStringAsFixed(1)}% diff)',
      );
    }
  }

  if (firstSheetName != null) {
    workbook.setDefaultSheet(firstSheetName!);
  }
  final encoded = workbook.encode();
  if (encoded == null) {
    throw StateError('Failed to encode Excel workbook.');
  }
  return encoded;
}

CellValue? _cell(Object? value) => switch (value) {
  final int value => IntCellValue(value),
  final double value => DoubleCellValue(value),
  final bool value => BoolCellValue(value),
  final String value => TextCellValue(value),
  _ => null,
};

CellValue? _valueCell(GamePackValue value) {
  if (!value.isKnown) return null;
  final data = value.data;
  return _cell(data) ??
      TextCellValue(
        data is List<GamePackValue>
            ? data.map(formatGamePackValue).join(', ')
            : formatGamePackValue(value),
      );
}
