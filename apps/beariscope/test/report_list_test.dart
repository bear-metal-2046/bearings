import 'dart:convert';
import 'dart:io';

import 'package:beariscope/pages/gamepacks/report_list.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grove/grove.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';

void main() {
  testWidgets('team notes can be filtered by source and sorted by date', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const event = '2026marea';
    final release = GamePack(
      id: 'rebuilt-2026',
      document: jsonDecode(
        File(
          '../../packages/gamepack/test/fixtures/example_rebuilt_gamepack.json',
        ).readAsStringSync(),
      ) as Json,
    );

    GamePackReport report({
      required String id,
      required String form,
      required DateTime capturedAt,
      required Map<String, Object?> answers,
    }) => GamePackReport(
      id: id,
      event: const EntityRef(event),
      team: const EntityRef('frc2877'),
      gamePack: const EntityRef('rebuilt-2026'),
      capturedAt: capturedAt,
      form: form,
      answers: answers,
    );

    // One note from each source so filtering has something to test.
    final reports = [
      report(
        id: 'field',
        form: 'notes',
        capturedAt: DateTime.utc(2026, 3, 1, 9),
        answers: {'field_note': 'Field observation'},
      ),
      report(
        id: 'match',
        form: 'match',
        capturedAt: DateTime.utc(2026, 3, 2, 9),
        answers: {'endgame_notes': 'Match observation'},
      ),
      report(
        id: 'pit',
        form: 'pit',
        capturedAt: DateTime.utc(2026, 3, 3, 9),
        answers: {'pit_notes': 'Pit observation'},
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeGamePackReportsProvider(event)
              .overrideWithValue(AsyncData(reports)),
          scoutRosterProvider.overrideWithValue(const AsyncData(<Scout>[])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: GamePackTeamReports(
              event: event,
              team: 'frc2877',
              release: release,
              kinds: const {
                GamePackFormKind.notes,
                GamePackFormKind.match,
                GamePackFormKind.pit,
              },
              notesOnly: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const fieldTitle = 'Field notes · Team 2877';
    const matchTitle = 'Match scouting · Team 2877';
    const pitTitle = 'Pit scouting · Team 2877';

    double top(String title) => tester.getTopLeft(find.text(title)).dy;

    // Newest first is still the default.
    expect(find.text(fieldTitle), findsOneWidget);
    expect(find.text(matchTitle), findsOneWidget);
    expect(find.text(pitTitle), findsOneWidget);
    expect(top(pitTitle), lessThan(top(matchTitle)));
    expect(top(matchTitle), lessThan(top(fieldTitle)));

    // Flip the order and check that the cards actually move.
    await tester.tap(find.byTooltip('Sort notes by date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first'));
    await tester.pumpAndSettle();

    expect(top(fieldTitle), lessThan(top(matchTitle)));
    expect(top(matchTitle), lessThan(top(pitTitle)));

    // Only pit notes should be left.
    await tester.tap(find.byTooltip('Filter notes by source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pit scouting'));
    await tester.pumpAndSettle();

    expect(find.text(pitTitle), findsOneWidget);
    expect(find.text(matchTitle), findsNothing);
    expect(find.text(fieldTitle), findsNothing);

    // The filter is multi-select, so add Field notes as well.
    await tester.tap(find.byTooltip('Filter notes by source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Field notes'));
    await tester.pumpAndSettle();

    expect(find.text(pitTitle), findsOneWidget);
    expect(find.text(fieldTitle), findsOneWidget);
    expect(find.text(matchTitle), findsNothing);

    // Clearing should bring everything back.
    await tester.tap(find.byTooltip('Filter notes by source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();

    expect(find.text(fieldTitle), findsOneWidget);
    expect(find.text(matchTitle), findsOneWidget);
    expect(find.text(pitTitle), findsOneWidget);
  });
}
