import 'package:beariscope/pages/gamepacks/report_list.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grove/grove.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/widgets/bearings_spinner.dart';

void main() {
  const event = '2026demo';
  const team = 'frc2046';

  GamePackForm form(
    String id,
    String label,
    GamePackFormKind kind,
    String field,
  ) {
    return GamePackForm(
      id: id,
      label: label,
      kind: kind,
      pages: [
        GamePackFormPage.scrolling(
          id: '${id}_page',
          label: label,
          sections: [
            GamePackSection.controls(
              id: '${id}_section',
              label: label,
              controls: [
                GamePackControl(
                  field: field,
                  type: GamePackControlType.multiline,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  final definition = GamePackDefinition.typed(
    name: 'Notes test pack',
    fields: const [
      GamePackField('match_notes', 'Match notes', type: GamePackType.text),
      GamePackField('pit_notes', 'Pit notes', type: GamePackType.text),
      GamePackField('field_note', 'Field note', type: GamePackType.text),
    ],
    forms: [
      form('match', 'Match scouting', GamePackFormKind.match, 'match_notes'),
      form('pit', 'Pit scouting', GamePackFormKind.pit, 'pit_notes'),
      form('notes', 'Field notes', GamePackFormKind.notes, 'field_note'),
    ],
  );

  late GamePack pack;
  late Grove grove;

  setUp(() {
    pack = GamePack(id: 'notes-pack', document: definition.toJson());
    final registry = bearingsEntityRegistry();
    grove = Grove(
      registry: registry,
      transport: MemoryGroveTransport(registry),
    );
  });

  Future<void> seedReports({bool includeNotes = true}) async {
    final base = DateTime.utc(2026, 3, 1, 12);
    await grove.create(
      GamePackReport(
        id: 'match-1',
        event: const EntityRef(event),
        team: const EntityRef(team),
        gamePack: const EntityRef('notes-pack'),
        capturedAt: base,
        form: 'match',
        answers: const {'match_notes': 'Match note'},
      ),
    );
    await grove.create(
      GamePackReport(
        id: 'pit-1',
        event: const EntityRef(event),
        team: const EntityRef(team),
        gamePack: const EntityRef('notes-pack'),
        capturedAt: base.add(const Duration(hours: 1)),
        form: 'pit',
        answers: const {'pit_notes': 'Pit note'},
      ),
    );
    if (!includeNotes) return;
    await grove.create(
      GamePackReport(
        id: 'notes-1',
        event: const EntityRef(event),
        team: const EntityRef(team),
        gamePack: const EntityRef('notes-pack'),
        capturedAt: base.add(const Duration(hours: 2)),
        form: 'notes',
        answers: const {'field_note': 'Field note'},
      ),
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    bool notesOnly = true,
    Set<GamePackFormKind> sourceFilter = const {},
    ReportSortOrder sortOrder = ReportSortOrder.newestToOldest,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bearingsGroveProvider.overrideWithValue(grove)],
        child: MaterialApp(
          home: Scaffold(
            body: GamePackTeamReports(
              event: event,
              team: team,
              release: pack,
              kinds: const {
                GamePackFormKind.match,
                GamePackFormKind.pit,
                GamePackFormKind.notes,
              },
              notesOnly: notesOnly,
              sourceFilter: sourceFilter,
              sortOrder: sortOrder,
            ),
          ),
        ),
      ),
    );
    /* Grove reads need real time, so wait until the spinner is gone. */
    for (var attempt = 0; attempt < 50; attempt++) {
      if (find.byType(BearingsSpinner).evaluate().isEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  // Grove saves run on real async, which fake test time never advances.
  Future<void> seed(WidgetTester tester, {bool includeNotes = true}) =>
      tester.runAsync(() => seedReports(includeNotes: includeNotes));

  double topOf(WidgetTester tester, String title) =>
      tester.getTopLeft(find.text(title)).dy;

  testWidgets('defaults to all sources sorted newest first', (tester) async {
    await seed(tester);
    await mount(tester);

    final match = topOf(tester, 'Match scouting · Team 2046');
    final pit = topOf(tester, 'Pit scouting · Team 2046');
    final notes = topOf(tester, 'Field notes · Team 2046');
    expect(notes, lessThan(pit));
    expect(pit, lessThan(match));
  });

  testWidgets('filters notes by one or more sources', (tester) async {
    await seed(tester);

    await mount(tester, sourceFilter: {GamePackFormKind.match});

    expect(find.text('Match scouting · Team 2046'), findsOneWidget);
    expect(find.text('Pit scouting · Team 2046'), findsNothing);
    expect(find.text('Field notes · Team 2046'), findsNothing);

    // Several sources can be shown at once.
    await mount(
      tester,
      sourceFilter: {GamePackFormKind.match, GamePackFormKind.pit},
    );

    expect(find.text('Match scouting · Team 2046'), findsOneWidget);
    expect(find.text('Pit scouting · Team 2046'), findsOneWidget);
    expect(find.text('Field notes · Team 2046'), findsNothing);
  });

  testWidgets('sorts oldest first when selected', (tester) async {
    await seed(tester);
    await mount(tester, sortOrder: ReportSortOrder.oldestToNewest);

    final match = topOf(tester, 'Match scouting · Team 2046');
    final pit = topOf(tester, 'Pit scouting · Team 2046');
    final notes = topOf(tester, 'Field notes · Team 2046');
    expect(match, lessThan(pit));
    expect(pit, lessThan(notes));
  });

  testWidgets('match reports keep their old view without controls', (
    tester,
  ) async {
    await seed(tester);
    await mount(tester, notesOnly: false);

    final match = topOf(tester, 'Match scouting · Team 2046');
    final pit = topOf(tester, 'Pit scouting · Team 2046');
    final notes = topOf(tester, 'Field notes · Team 2046');
    expect(notes, lessThan(pit));
    expect(pit, lessThan(match));
  });

  testWidgets('same-time notes keep a steady order in both directions', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final at = DateTime.utc(2026, 3, 1, 12);
      for (final id in ['note-a', 'note-b']) {
        await grove.create(
          GamePackReport(
            id: id,
            event: const EntityRef(event),
            team: const EntityRef(team),
            gamePack: const EntityRef('notes-pack'),
            capturedAt: at,
            form: 'notes',
            answers: const {'field_note': 'Same time'},
          ),
        );
      }
    });
    await mount(tester);

    double top(String id) => tester
        .getTopLeft(find.byKey(PageStorageKey(('gamepack_report', id))))
        .dy;

    expect(top('note-b'), lessThan(top('note-a')));

    await mount(tester, sortOrder: ReportSortOrder.oldestToNewest);

    expect(top('note-a'), lessThan(top('note-b')));
  });

  testWidgets('shows an empty message for a source with no notes', (
    tester,
  ) async {
    await seed(tester, includeNotes: false);
    await mount(tester, sourceFilter: {GamePackFormKind.notes});

    expect(find.text('No notes for this source'), findsOneWidget);
  });

  testWidgets('filter menu toggles sources and picks one sort', (tester) async {
    var filter = const NoteFilterState();
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            appBar: AppBar(
              actions: [
                NoteFilterMenu(
                  availableSources: const {
                    GamePackFormKind.match,
                    GamePackFormKind.pit,
                    GamePackFormKind.notes,
                  },
                  filter: filter,
                  onChanged: (value) => setState(() => filter = value),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Future<void> pick(String label) async {
      await tester.tap(find.byTooltip('Filter notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await pick('Match scouting');
    expect(filter.sources, {GamePackFormKind.match});

    await pick('Pit scouting');
    expect(filter.sources, {GamePackFormKind.match, GamePackFormKind.pit});

    // Picking every source falls back to all sources.
    await pick('Field notes');
    expect(filter.sources, isEmpty);

    // Tapping a chosen source again removes it.
    await pick('Match scouting');
    await pick('Match scouting');
    expect(filter.sources, isEmpty);

    // Sort stays a single choice.
    await pick('Oldest to newest');
    expect(filter.sortOrder, ReportSortOrder.oldestToNewest);

    await pick('Newest to oldest');
    expect(filter.sortOrder, ReportSortOrder.newestToOldest);
  });
}
