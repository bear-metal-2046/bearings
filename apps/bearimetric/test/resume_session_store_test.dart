import 'package:bearimetric/data/resume_session_store.dart';
import 'package:bearimetric/models/resume_scouting_session.dart';
import 'package:bearimetric/models/scouting_session.dart';
import 'package:bearimetric/providers/local_preferences_provider.dart';
import 'package:bearimetric/providers/resume_session_controller.dart';
import 'package:bearimetric/providers/scouting_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;
  late ResumeSessionStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    store = ResumeSessionStore(preferences);
  });

  test(
    'resume window includes exactly two hours and rejects older sessions',
    () {
      final now = DateTime.utc(2026, 11, 6, 18);

      expect(
        ResumeSessionStore.isWithinResumeWindow(
          now.subtract(resumeSessionMaxAge),
          now: now,
        ),
        isTrue,
      );
      expect(
        ResumeSessionStore.isWithinResumeWindow(
          now
              .subtract(resumeSessionMaxAge)
              .subtract(const Duration(seconds: 1)),
          now: now,
        ),
        isFalse,
      );
      expect(
        ResumeSessionStore.isWithinResumeWindow(
          now.add(const Duration(seconds: 1)),
          now: now,
        ),
        isFalse,
      );
    },
  );

  test('intentional scout-selection exit clears the resume snapshot', () async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        resumeSessionStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(scoutingSessionProvider.notifier);
    final snapshot = _snapshot();
    await notifier.restore(snapshot);
    await store.save(snapshot);

    await notifier.exitToScoutSelect();

    expect(await store.load(), isNull);
    expect(container.read(scoutingSessionProvider).scout, isNull);
  });

  test('corrupt persisted data is cleared and ignored', () async {
    await preferences.setString(ResumeSessionStore.storageKey, '{bad json');

    expect(await store.load(), isNull);
    expect(preferences.containsKey(ResumeSessionStore.storageKey), isFalse);
  });

  test(
    'offline restart keeps the saved marker until verification succeeds',
    () async {
      final snapshot = _snapshot();
      await store.save(snapshot);

      // An offline restart cannot verify the remote scout roster or schedule.
      // The resume screen must not clear this local marker on that failure.
      final restartedStore = ResumeSessionStore(preferences);
      expect(await restartedStore.load(), isNotNull);
      expect((await restartedStore.load())!.matchId, snapshot.matchId);
    },
  );

  test('submitting the active match clears only its resume snapshot', () async {
    final controller = ResumeSessionController(store);
    final snapshot = _snapshot();
    final session = ScoutingSession(
      event: snapshot.event,
      position: snapshot.position,
      scout: snapshot.scout,
      matchId: snapshot.matchId,
    );
    controller.capture(session);
    await store.save(snapshot);

    await controller.clearSubmittedMatch(
      eventKey: snapshot.event.key,
      matchId: 'other-match',
      positionIndex: snapshot.position.posIndex,
    );
    expect(await store.load(), isNotNull);

    await controller.clearSubmittedMatch(
      eventKey: snapshot.event.key,
      matchId: snapshot.matchId,
      positionIndex: snapshot.position.posIndex,
    );
    expect(await store.load(), isNull);
  });
}

ResumeScoutingSession _snapshot() {
  return ResumeScoutingSession(
    event: const ScoutingEventSelection(
      key: 'test-event',
      name: 'Test Event',
      year: 2026,
    ),
    position: ScoutPosition.blue1,
    scout: const Scout(name: 'Test Scout', uuid: 'scout-uuid'),
    matchId: 'test-event_qm3',
    lastActiveAt: DateTime.utc(2026, 11, 6, 18),
  );
}
