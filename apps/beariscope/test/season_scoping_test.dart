import 'package:beariscope/pages/gamepacks/gamepacks_page.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/providers/shared_preferences_provider.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grove/grove.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixed2027Event extends CurrentEvent {
  @override
  String build() => '2027wabon';
}

void main() {
  test('availableSeasons stops at 2026 and includes next year', () {
    expect(availableSeasons(2026), [2027, 2026]);
    expect(availableSeasons(2028), [2029, 2028, 2027, 2026]);
  });

  test(
    'pickDefaultEventKey picks upcoming event or most recent past event',
    () {
      final events = [
        EventOption(
          key: '2027waahs',
          firstKey: '2027waahs',
          name: 'Auburn',
          shortName: 'Auburn',
          eventType: EventOption.district,
          startDate: DateTime(2027, 3, 5),
        ),
        EventOption(
          key: '2027wabon',
          firstKey: '2027wabon',
          name: 'Bonney Lake',
          shortName: 'Bonney Lake',
          eventType: EventOption.district,
          startDate: DateTime(2027, 3, 20),
        ),
      ];

      expect(
        pickDefaultEventKey(events, now: DateTime(2027, 2, 1)),
        '2027waahs',
      );
      expect(
        pickDefaultEventKey(events, now: DateTime(2027, 3, 12)),
        '2027wabon',
      );
      expect(
        pickDefaultEventKey(events, now: DateTime(2027, 11, 1)),
        '2027wabon',
      );
    },
  );

  test(
    'seasonOverrideProvider persists override and rolls over currentEvent',
    () async {
      SharedPreferences.setMockInitialValues({
        'current_event_key': '2026wabon',
      });
      final prefs = await SharedPreferences.getInstance();

      final registry = bearingsEntityRegistry();
      final grove = Grove(
        registry: registry,
        transport: MemoryGroveTransport(registry),
      );
      const team = CompetitionTeam(
        id: 'frc2046',
        number: 2046,
        location: CompetitionLocation(),
      );
      await grove.create(
        CompetitionEvent(
          id: '2026wabon',
          season: 2026,
          name: 'PNW Bonney Lake 2026',
          code: 'wabon',
          startDate: DateTime(2026, 3, 20),
          location: const CompetitionLocation(),
        ),
      );
      await grove.create(
        const EventTeam(
          id: '2026wabon:frc2046',
          season: 2026,
          event: EntityRef('2026wabon'),
          team: EntityRef('frc2046'),
          profile: team,
        ),
      );
      await grove.create(
        CompetitionEvent(
          id: '2027waahs',
          season: 2027,
          name: 'PNW Auburn 2027',
          code: 'waahs',
          startDate: DateTime(2027, 3, 5),
          location: const CompetitionLocation(),
        ),
      );
      await grove.create(
        const EventTeam(
          id: '2027waahs:frc2046',
          season: 2027,
          event: EntityRef('2027waahs'),
          team: EntityRef('frc2046'),
          profile: team,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bearingsGroveProvider.overrideWithValue(grove),
          currentCalendarYearProvider.overrideWithValue(2027),
        ],
      );
      addTearDown(container.dispose);

      // Defaults to calendar year (2027) and is not marked overridden.
      expect(container.read(currentSeasonProvider), 2027);
      expect(container.read(isSeasonOverriddenProvider), isFalse);

      // Wait for Grove query for 2027 team events to resolve.
      final eventsSub = container.listen(teamEventsProvider, (_, _) {});
      addTearDown(eventsSub.close);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Saved 2026wabon rolls over to 2027waahs automatically.
      expect(container.read(currentEventProvider), '2027waahs');

      // Overriding to 2026 marks overridden and restores 2026wabon.
      await container
          .read(seasonOverrideProvider.notifier)
          .setSeasonOverride(2026);
      expect(container.read(currentSeasonProvider), 2026);
      expect(container.read(isSeasonOverriddenProvider), isTrue);
      expect(prefs.getInt('season_override'), 2026);
      expect(container.read(currentEventProvider), '2026wabon');

      // Resetting back to Auto clears the override.
      await container
          .read(seasonOverrideProvider.notifier)
          .setSeasonOverride(null);
      expect(container.read(currentSeasonProvider), 2027);
      expect(container.read(isSeasonOverriddenProvider), isFalse);
      expect(prefs.getInt('season_override'), isNull);
    },
  );

  testWidgets('GamePacksPage only displays GamePacks for the active season', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final registry = bearingsEntityRegistry();
    final grove = Grove(
      registry: registry,
      transport: MemoryGroveTransport(registry),
    );
    await grove.create(
      const CompetitionEvent(
        id: '2027wabon',
        season: 2027,
        name: 'PNW Bonney Lake 2027',
        code: 'wabon',
        location: CompetitionLocation(),
      ),
    );

    GamePackDefinition packFor(String name, int season) =>
        GamePackDefinition.typed(
          name: name,
          season: season,
          fields: const [GamePackField('count', 'Count')],
          forms: [
            GamePackForm(
              id: 'match',
              label: 'Match',
              kind: GamePackFormKind.match,
              pages: [
                GamePackFormPage.scrolling(
                  id: 'p1',
                  label: 'Page 1',
                  sections: [
                    GamePackSection.controls(
                      id: 's1',
                      label: 'Section 1',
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
        );

    await grove.create(
      GamePack(
        id: 'pack-2026',
        document: packFor('Old 2026 Pack', 2026).toJson(),
      ),
    );
    await grove.create(
      GamePack(
        id: 'pack-2027',
        document: packFor('New 2027 Pack', 2027).toJson(),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentCalendarYearProvider.overrideWithValue(2027),
          currentEventProvider.overrideWith(_Fixed2027Event.new),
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

    expect(find.text('New 2027 Pack'), findsOneWidget);
    expect(find.text('Old 2026 Pack'), findsNothing);
  });
}
