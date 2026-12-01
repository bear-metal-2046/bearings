import 'dart:async';

import 'package:beariscope/main.dart' show routerProvider;
import 'package:beariscope/pages/gamepacks/gamepacks_page.dart';
import 'package:beariscope/providers/app_phase_provider.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grove/grove.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';

class _PilotEvent extends CurrentEvent {
  @override
  String build() => '2026pilot';
}

void main() {
  testWidgets('manages library assignments and saves practice from Settings', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 4000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const event = '2026pilot';
    final definition = GamePackDefinition.typed(
      name: 'Corrected scoring',
      season: 2026,
      fields: const [GamePackField('count', 'Scouted count')],
      forms: [
        GamePackForm(
          id: 'match',
          label: 'Match scouting',
          kind: GamePackFormKind.match,
          pages: [
            GamePackFormPage.scrolling(
              id: 'match',
              label: 'Match',
              sections: [
                GamePackSection.controls(
                  id: 'answers',
                  label: 'Answers',
                  controls: const [
                    GamePackControl(
                      field: 'count',
                      type: GamePackControlType.number,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
      tbaFields: [
        GamePackTbaField(
          id: 'official_points',
          label: 'Official points',
          grain: GamePackGrain.match,
          type: GamePackType.number,
          paths: ['score_breakdown.red.points'],
        ),
      ],
      calculations: [
        GamePackCalculation.recipe(
          id: 'points',
          label: 'Points',
          operation: GamePackRecipe.sum,
          grain: GamePackGrain.event,
          scheduleRows: true,
          inputs: {'value': gamePackFieldRef('official_points')},
        ),
      ],
    );
    final registry = bearingsEntityRegistry();
    final grove = Grove(
      registry: registry,
      transport: MemoryGroveTransport(registry),
    );
    await grove.create(
      const CompetitionEvent(
        id: event,
        season: 2026,
        name: 'Pilot District Event',
        code: 'pilot',
        location: CompetitionLocation(),
      ),
    );
    await grove.create(
      const CompetitionEvent(
        id: '2026practice',
        season: 2026,
        name: 'Practice District Event',
        code: 'practice',
        location: CompetitionLocation(),
      ),
    );
    await grove.create(GamePack(id: 'analysis', document: definition.toJson()));
    await grove.create(
      GamePack(
        id: 'alternate',
        document: {...definition.toJson(), 'name': 'Alternate scoring'},
      ),
    );
    await grove.create(
      GamePack(
        id: 'malformed',
        document: {'name': 'Broken entry', 'unexpectedField': true},
      ),
    );
    await grove.create(
      TbaMatchRevision(
        id: '2026pilot_qm1:17',
        event: const EntityRef(event),
        match: const EntityRef('2026pilot_qm1'),
        observedAt: DateTime.utc(2026, 3),
        sequence: 17,
        payload: {
          'score_breakdown': {
            'red': {'points': 27},
          },
        },
      ),
    );
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentEventProvider.overrideWith(_PilotEvent.new),
            bearingsGroveProvider.overrideWithValue(grove),
            permissionCheckerProvider.overrideWithValue(
              const PermissionChecker(
                permissions: {
                  gamePackReadPermission,
                  gamePackManagePermission,
                  gamePackReportReadPermission,
                },
              ),
            ),
          ],
          child: const MaterialApp(home: GamePacksPage()),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapCardAction(String name, String action) async {
        await tester.tap(find.byTooltip('GamePack options for $name'));
        await tester.pumpAndSettle();
        final button = find.text(action);
        expect(button.hitTestable(), findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      expect(find.text('Alternate scoring'), findsOneWidget);
      expect(find.text('Problem GamePack'), findsOneWidget);
      expect(find.text('Corrected scoring'), findsOneWidget);

      expect(find.byTooltip('Practice settings'), findsNothing);
      expect(find.text('Bearimetric practice'), findsNothing);
      expect(find.text('Change event'), findsNothing);
      expect(find.text('Analysis preview'), findsNothing);
      expect(find.text('Choose field or calculation'), findsNothing);

      // Instant assign via card menu + Undo snackbar.
      await tapCardAction('Corrected scoring', 'Use for Pilot District Event');
      expect(
        (await grove.query<EventGamePack>().byId(event).one()).gamePack!.id,
        'analysis',
      );
      expect(
        find.text('Assigned Corrected scoring to Pilot District Event'),
        findsOneWidget,
      );
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(
        (await grove.query<EventGamePack>().byId(event).one()).gamePack,
        isNull,
      );
      ScaffoldMessenger.of(tester.element(find.byType(GamePacksPage)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();

      // Re-assign from top card Assign picker, then Swap to Alternate scoring.
      await tester.tap(find.text('Assign'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Corrected scoring').hitTestable().last);
      await tester.pumpAndSettle();
      expect(
        (await grove.query<EventGamePack>().byId(event).one()).gamePack!.id,
        'analysis',
      );

      await tester.tap(find.text('Swap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alternate scoring').hitTestable().last);
      await tester.pumpAndSettle();
      expect(
        (await grove.query<EventGamePack>().byId(event).one()).gamePack!.id,
        'alternate',
      );

      await tapCardAction('Broken entry', 'Delete GamePack');
      await tester.tap(find.text('Delete GamePack'));
      await tester.pumpAndSettle();
      expect(find.text('Problem GamePack'), findsNothing);
      expect(
        (await grove.query<GamePack>().result()).items.map((pack) => pack.id),
        unorderedEquals(['analysis', 'alternate']),
      );

      // Instant unassign from top card + Undo restores assignment.
      await tester.tap(find.byTooltip('Unassign from event'));
      await tester.pumpAndSettle();
      expect(
        (await grove.query<EventGamePack>().byId(event).one()).gamePack,
        isNull,
      );
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(
        (await grove.query<EventGamePack>().byId(event).one()).gamePack!.id,
        'alternate',
      );
      await grove.create(
        GamePackReport(
          id: 'saved-report',
          event: const EntityRef(event),
          gamePack: const EntityRef('alternate'),
          form: 'match',
          capturedAt: DateTime.utc(2026, 3),
          answers: const {'count': 5},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unassign from event'), findsNothing);
      expect(find.text('Locked').hitTestable(), findsOneWidget);
      await tapCardAction('Alternate scoring', 'Edit other sections');
      expect(
        find.textContaining('Forms are locked because an event assigned'),
        findsOneWidget,
      );
      final settingsContainer = ProviderContainer(
        overrides: [
          appPhaseProvider.overrideWithValue(AppPhase.ready),
          currentEventProvider.overrideWith(_PilotEvent.new),
          bearingsGroveProvider.overrideWithValue(grove),
          permissionCheckerProvider.overrideWithValue(
            const PermissionChecker(
              permissions: {gamePackReadPermission, gamePackManagePermission},
            ),
          ),
        ],
      );
      addTearDown(settingsContainer.dispose);
      final router = settingsContainer.read(routerProvider);
      router.go('/settings');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: settingsContainer,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bearimetric Practice'));
      await tester.pumpAndSettle();
      expect(
        GoRouterState.of(tester.element(find.text('Practice event'))).uri.path,
        '/settings/practice',
      );
      await tester.tap(find.text('Practice event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Practice District Event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Practice GamePack'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alternate scoring'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save practice settings'));
      await tester.pumpAndSettle();
      final practice = await grove
          .query<EventGamePack>()
          .byId(practiceGamePackKey)
          .one();
      expect(practice.practiceEvent?.id, '2026practice');
      expect(practice.gamePack?.id, 'alternate');
      expect(find.text('Practice settings saved'), findsOneWidget);
      expect(find.text('Practice District Event'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      unawaited(grove.close());
      await tester.pump();
    }
  });
}
