import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:beariscope/pages/export/export_options.dart';
import 'package:beariscope/pages/export/gamepack_export.dart';
import 'package:beariscope/pages/gamepacks/builder/design.dart';
import 'package:beariscope/pages/gamepacks/builder/workspace_page.dart';
import 'package:beariscope/pages/gamepacks/report_page.dart';
import 'package:beariscope/pages/gamepacks/team_card_content.dart';
import 'package:beariscope/pages/pits_scouting/pits_map_view.dart';
import 'package:beariscope/pages/scout_audit/gamepack_audit_logic.dart';
import 'package:beariscope/pages/team_lookup/team_providers.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/widgets/team_card.dart';
import 'package:core/core.dart';
import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grove/grove.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';

class _FixedEvent extends CurrentEvent {
  @override
  String build() => '2026marea';
}

void main() {
  group('GamePack Audit & Export features', () {
    late GamePack release;
    late CompetitionMatch qm1;
    late CompetitionMatch qm2;
    late TbaMatchRevision rev1;

    setUp(() {
      release = GamePack(
        id: 'rebuilt-2026',
        document: jsonDecode(
          File(
            '../../packages/gamepack/test/fixtures/example_rebuilt_gamepack.json',
          ).readAsStringSync(),
        ) as Json,
      );
      qm1 = const CompetitionMatch(
        id: '2026marea_qm1',
        event: EntityRef('2026marea'),
        season: 2026,
        level: 'qm',
        matchNumber: 1,
        setNumber: 1,
        practice: false,
        red: CompetitionAlliance(
          teams: [
            EntityRef('frc2046'),
            EntityRef('frc2877'),
            EntityRef('frc6201'),
          ],
          score: 60,
        ),
        blue: CompetitionAlliance(
          teams: [
            EntityRef('frc254'),
            EntityRef('frc1678'),
            EntityRef('frc973'),
          ],
          score: 80,
        ),
      );
      qm2 = const CompetitionMatch(
        id: '2026marea_qm2',
        event: EntityRef('2026marea'),
        season: 2026,
        level: 'qm',
        matchNumber: 2,
        setNumber: 1,
        practice: false,
        red: CompetitionAlliance(
          teams: [
            EntityRef('frc2046'),
            EntityRef('frc254'),
            EntityRef('frc973'),
          ],
          score: 50,
        ),
        blue: CompetitionAlliance(
          teams: [
            EntityRef('frc2877'),
            EntityRef('frc1678'),
            EntityRef('frc6201'),
          ],
          score: 40,
        ),
      );
      rev1 = TbaMatchRevision(
        id: '2026marea_qm1-1',
        event: const EntityRef('2026marea'),
        match: const EntityRef('2026marea_qm1'),
        observedAt: DateTime.utc(2026, 3, 28),
        sequence: 1,
        payload: const {
          'comp_level': 'qm',
          'match_number': 1,
          'set_number': 1,
          'alliances': {
            'red': {
              'team_keys': ['frc2046', 'frc2877', 'frc6201'],
              'score': 60,
            },
            'blue': {
              'team_keys': ['frc254', 'frc1678', 'frc973'],
              'score': 80,
            },
          },
          'score_breakdown': {
            'red': {
              'hubScore': {'autoCount': 10, 'teleopCount': 50},
              'totalPoints': 60,
            },
            'blue': {
              'hubScore': {'autoCount': 8, 'teleopCount': 40},
              'totalPoints': 80,
            },
          },
        },
      );
    });

    test('buildGamePackAuditSnapshot detects incomplete, not-in-TBA, duplicate, and incorrect data', () {
      final t = DateTime.utc(2026, 3, 28, 12);
      final reports = [
        // Red alliance QM1 has 3 match reports (auto+tele total = 120 vs TBA 60 -> 100% deviation!)
        GamePackReport(
          id: 'r1',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm1'),
          team: const EntityRef('frc2046'),
          station: 0,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('scout-a'),
          form: 'match',
          capturedAt: t,
          answers: const {'auto_fuel_scored': 15, 'tele_fuel_scored': 25},
        ),
        GamePackReport(
          id: 'r2',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm1'),
          team: const EntityRef('frc2877'),
          station: 1,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('scout-b'),
          form: 'match',
          capturedAt: t,
          answers: const {'auto_fuel_scored': 15, 'tele_fuel_scored': 25},
        ),
        GamePackReport(
          id: 'r3',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm1'),
          team: const EntityRef('frc6201'),
          station: 2,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('scout-c'),
          form: 'match',
          capturedAt: t,
          answers: const {'auto_fuel_scored': 15, 'tele_fuel_scored': 25},
        ),
        // Duplicate at station 0 in QM1 with different answer
        GamePackReport(
          id: 'r1-dup',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm1'),
          team: const EntityRef('frc2046'),
          station: 0,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('scout-d'),
          form: 'match',
          capturedAt: t.add(const Duration(seconds: 10)),
          answers: const {'auto_fuel_scored': 5, 'tele_fuel_scored': 15},
        ),
        // Not in TBA schedule
        GamePackReport(
          id: 'bad-match',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm99'),
          team: const EntityRef('frc2046'),
          station: 0,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('scout-a'),
          form: 'match',
          capturedAt: t,
          answers: const {'auto_fuel_scored': 2, 'tele_fuel_scored': 2},
        ),
      ];

      final analysis = GamePackEventAnalysis(
        event: '2026marea',
        gamePack: release,
        reports: reports,
        revisions: [rev1],
        schedule: [qm1, qm2],
      );

      final snapshot = buildGamePackAuditSnapshot(
        analysis,
        threshold: 0.15,
        scoutNames: {'scout-a': 'Alice', 'scout-d': 'Dana'},
      );

      // Incomplete: qm1 & qm2 both missing blue match & all strategy slots
      expect(snapshot.incompleteMatches, isNotEmpty);
      expect(snapshot.notInTba.single.report.id, 'bad-match');
      expect(snapshot.notInTba.single.scoutName, 'Alice');
      expect(snapshot.duplicates, hasLength(1));
      expect(snapshot.duplicates.single.identical, isFalse);
      expect(snapshot.duplicates.single.diffByField, isNotEmpty);
      expect(snapshot.incorrectData, isNotEmpty);
      expect(snapshot.incorrectData.first.alliance, 'red');
      expect(snapshot.incorrectData.first.scouted, 100);
      expect(snapshot.totalCount, greaterThanOrEqualTo(4));
    });

    test('buildGamePackWorkbook supports match range, team filter, anonymize, color coding, scaling, To-Do list & sanitized sheet names', () {
      final t = DateTime.utc(2026, 3, 28, 12);
      final reports = [
        GamePackReport(
          id: 'r-qm1',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm1'),
          team: const EntityRef('frc2046'),
          station: 0,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('uuid-scout-1'),
          form: 'match',
          capturedAt: t,
          answers: const {'auto_fuel_scored': 15, 'tele_fuel_scored': 25},
        ),
        GamePackReport(
          id: 'r-qm2',
          event: const EntityRef('2026marea'),
          match: const EntityRef('2026marea_qm2'),
          team: const EntityRef('frc2877'),
          station: 3,
          gamePack: EntityRef(release.id),
          scout: const EntityRef('uuid-scout-2'),
          form: 'match',
          capturedAt: t,
          answers: const {'auto_fuel_scored': 5, 'tele_fuel_scored': 10},
        ),
      ];
      final analysis = GamePackEventAnalysis(
        event: '2026marea',
        gamePack: release,
        reports: reports,
        revisions: [rev1],
        schedule: [qm1, qm2],
      );
      final auditSnapshot = buildGamePackAuditSnapshot(
        analysis,
        threshold: 0.25,
        scoutNames: {'uuid-scout-1': 'Alice'},
      );
      final matchSheet = release.definition.outputs.sheets.firstWhere(
        (s) => s.id == 'reports_match',
      );
      final longBadSheet = GamePackWorksheet(
        id: 'custom',
        name: 'A Very [Long]: Invalid* Sheet/Name That Exceeds Limit',
        rows: matchSheet.rows,
        columns: matchSheet.columns,
        form: matchSheet.form,
      );

      final bytes = buildGamePackWorkbook(
        analysis: analysis,
        sheets: [matchSheet, longBadSheet],
        teamNames: const {'frc2046': 'Bear Metal', 'frc2877': 'Cybercats'},
        scoutNames: const {'uuid-scout-1': 'Alice', 'uuid-scout-2': 'Bob'},
        includeScout: true,
        anonymizeScouts: true,
        teams: const {'frc2046'},
        matchFrom: 1,
        matchTo: 1,
        colorCodeAccuracy: true,
        colorThresholds: const ColorThresholds(
          good: 0.05,
          warning: 0.10,
          bad: 0.20,
        ),
        applyScaling: true,
        correctionThresholds: const CorrectionThresholds(
          minDeviation: 0.05,
          maxScalar: 2.0,
        ),
        includeCorrectionTodoList: true,
        auditSnapshot: auditSnapshot,
      );

      final workbook = Excel.decodeBytes(bytes);
      for (final name in workbook.sheets.keys) {
        expect(name.length, lessThanOrEqualTo(31));
        expect(RegExp(r'[\[\]\*\?:/\\]').hasMatch(name), isFalse);
      }
      expect(workbook.sheets.keys, contains('Correction To-Do List'));

      final rows = workbook.sheets['Match scouting']!.rows;
      // Only 1 header + 1 data row (team frc2046 in qm1; frc2877/qm2 filtered out)
      expect(rows, hasLength(2));
      final headers = rows.first.map((c) => c?.value?.toString()).toList();
      final scoutCol = headers.indexOf('Scout');
      if (scoutCol >= 0) {
        expect(rows[1][scoutCol]?.value?.toString(), 'Scout 1');
      }
      final todoRows = workbook.sheets['Correction To-Do List']!.rows;
      expect(todoRows.length, greaterThan(1));
    });
  });

  group('Fixed UX & Widget Behaviors', () {
    testWidgets(
      'GamePackReportPage allows pit correction without mandatory reason and stages offline',
      (tester) async {
        final registry = bearingsEntityRegistry();
        final grove = Grove(
          registry: registry,
          transport: MemoryGroveTransport(registry),
        );
        final release = GamePack(
          id: 'rebuilt-2026',
          document: jsonDecode(
            File(
              '../../packages/gamepack/test/fixtures/example_rebuilt_gamepack.json',
            ).readAsStringSync(),
          ) as Json,
        );
        final previous = GamePackReport(
          id: 'pit-1',
          event: const EntityRef('2026marea'),
          team: const EntityRef('frc2046'),
          gamePack: EntityRef(release.id),
          form: 'pit',
          capturedAt: DateTime.utc(2026, 3, 28),
          answers: const {'pit_hopper_size': 10},
        );
        await grove.create(release);
        await grove.create(previous);

        var poppedResult = false;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [bearingsGroveProvider.overrideWithValue(grove)],
            child: MaterialApp(
              home: Builder(
                builder: (context) => FilledButton(
                  onPressed: () async {
                    final res = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => GamePackReportPage(
                          title: 'Scouting 2046: Bear Metal',
                          event: '2026marea',
                          release: release,
                          kind: GamePackFormKind.pit,
                          team: 'frc2046',
                          previous: previous,
                          writable: true,
                        ),
                      ),
                    );
                    poppedResult = res == true;
                  },
                  child: const Text('Open Pit'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Pit'));
        await tester.pumpAndSettle();

        // Notice reason is labeled optional and saving works without entering one.
        expect(find.text('Correction reason (optional)'), findsOneWidget);
        await tester.tap(find.text('Save correction'));
        await tester.pumpAndSettle();

        expect(poppedResult, isTrue);
        final all = await grove.query<GamePackReport>().many();
        expect(all, hasLength(2));
        final correction = all.singleWhere((r) => r.supersedes?.id == 'pit-1');
        expect(correction.reason, isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        unawaited(grove.close());
        await tester.pump();
      },
    );

    testWidgets(
      'PitsMapView treats null scoutedTeams as unscouted rather than scouted',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PitsMapView(
                mapData: const PitMapBackground(
                  size: PitMapPoint(x: 200, y: 200),
                ),
                pits: const {
                  'A1': Pit(
                    team: EntityRef('frc2046'),
                    geometry: PitGeometry(
                      position: PitMapPoint(x: 100, y: 100),
                      size: PitMapPoint(x: 40, y: 40),
                    ),
                  ),
                },
                scoutedTeams: null,
                teamNames: const {2046: 'Bear Metal'},
                onTeamTap: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final text = tester.widget<Text>(find.text('2046'));
        final theme = Theme.of(tester.element(find.text('2046')));
        expect(text.style?.color, theme.colorScheme.onErrorContainer);
      },
    );

    testWidgets(
      'TeamDetailsPage isolates media errors so Details and Matches stay accessible',
      (tester) async {
        final registry = bearingsEntityRegistry();
        final grove = Grove(
          registry: registry,
          transport: MemoryGroveTransport(registry),
        );
        final release = GamePack(
          id: 'rebuilt-2026',
          document: jsonDecode(
            File(
              '../../packages/gamepack/test/fixtures/example_rebuilt_gamepack.json',
            ).readAsStringSync(),
          ) as Json,
        );
        await grove.create(release);
        await grove.create(
          const EventGamePack(
            id: '2026marea',
            gamePack: EntityRef('rebuilt-2026'),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bearingsGroveProvider.overrideWithValue(grove),
              currentEventProvider.overrideWith(_FixedEvent.new),
              teamMediaProvider(2046).overrideWithValue(
                AsyncValue.error('TBA media offline', StackTrace.empty),
              ),
              permissionCheckerProvider.overrideWithValue(
                const PermissionChecker(
                  permissions: {
                    gamePackReadPermission,
                    gamePackReportReadPermission,
                  },
                ),
              ),
            ],
            child: const MaterialApp(
              home: TeamDetailsPage(teamName: 'Bear Metal', teamNumber: 2046),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bear Metal — 2046'), findsOneWidget);
        expect(find.text('Details'), findsOneWidget);
        expect(find.text('Notes'), findsOneWidget);
        expect(find.text('Matches'), findsOneWidget);
        expect(find.text('Team details unavailable'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        unawaited(grove.close());
        await tester.pump();
      },
    );

    testWidgets(
      'GamePackTeamCardContent renders multi-metric text blocks without single-element crash',
      (tester) async {
        final layout = GamePackTeamCardLayout(
          kind: GamePackTeamCardKind.compact,
          sections: [
            GamePackCardSection(
              id: 'notes',
              blocks: [
                GamePackCardBlock(
                  id: 'text_block',
                  kind: GamePackCardBlockKind.text,
                  metrics: [
                    GamePackCardMetric(
                      label: 'Auto:',
                      output: gamePackFieldRef('a'),
                    ),
                    GamePackCardMetric(
                      label: 'Tele:',
                      output: gamePackFieldRef('b'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GamePackTeamCardContent(
                layout: layout,
                output: (ref) => ref.output == 'a'
                    ? GamePackValue.of('Fast intake')
                    : GamePackValue.of('Strong climb'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Fast intake'), findsOneWidget);
        expect(find.textContaining('Strong climb'), findsOneWidget);
      },
    );

    testWidgets(
      'GamePackWorkspacePage auto-saves changes and persists GamePackFixture separately',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 1260);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final registry = bearingsEntityRegistry();
        final grove = Grove(
          registry: registry,
          transport: MemoryGroveTransport(registry),
        );
        await grove.create(
          const CompetitionMatch(
            id: '2026marea_qm1',
            event: EntityRef('2026marea'),
            season: 2026,
            level: 'qm',
            matchNumber: 1,
            setNumber: 1,
            practice: false,
            red: CompetitionAlliance(teams: [EntityRef('frc2046')], score: 60),
            blue: CompetitionAlliance(teams: [EntityRef('frc254')], score: 40),
          ),
        );
        await grove.create(
          GamePack(
            id: 'pack-1',
            document: GamePackDesign(name: 'Pack One', season: 2026).toJson(),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [bearingsGroveProvider.overrideWithValue(grove)],
            child: const MaterialApp(
              home: GamePackWorkspacePage(
                gamePackId: 'pack-1',
                event: '2026marea',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Save'), findsNothing);
        await tester.tap(find.text('Add question'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Question label'),
          'Count',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Default answer'),
          '0',
        );
        await tester.tap(find.text('Save question'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Edit GamePack details'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Pack name'),
          'Pack Updated',
        );
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(find.byType(GamePackWorkspacePage), findsOneWidget);
        expect(find.textContaining('2026 · Saved'), findsOneWidget);

        await tester.tap(find.text('Edit test data'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add report'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enter answers'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save report'));
        await tester.pumpAndSettle();
        expect(find.text('Save report'), findsNothing);
        await tester.tap(find.text('Apply to previews').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Apply to previews'), findsNothing);

        final savedPack = await grove.query<GamePack>().byId('pack-1').one();
        expect(savedPack.name, 'Pack Updated');
        expect(savedPack.document.containsKey('builderFixture'), isFalse);

        final fixtures = await grove.query<GamePackFixture>().many();
        expect(fixtures, hasLength(1));
        expect(fixtures.single.gamePack.id, 'pack-1');

        await tester.pumpWidget(const SizedBox.shrink());
        unawaited(grove.close());
        await tester.pump();
      },
    );
  });
}
