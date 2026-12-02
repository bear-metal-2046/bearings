import 'package:beariscope/providers/demo_sandbox_provider.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:services/providers/grove_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bundled Newton demo snapshot loads, mutates locally, and resets',
    () async {
      final snapshot = await loadBundledDemoSnapshot();

      expect(snapshot.eventKey, '2026new');
      expect(snapshot.season, 2026);
      expect(snapshot.demoSubject, 'demo|beariscope-reviewer');

      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(demoModeProvider.notifier).enter(snapshot);
      expect(container.read(isDemoModeProvider), isTrue);
      expect(
        await container.read(groveSubjectProvider.future),
        'demo|beariscope-reviewer',
      );

      final grove = container.read(bearingsGroveProvider);
      final events = await grove.query<CompetitionEvent>().many();
      final teams = await grove.query<CompetitionTeam>().many();
      final matches = await grove.query<CompetitionMatch>().many();
      final packs = await grove.query<GamePack>().many();
      final reports = await grove.query<GamePackReport>().many();
      final scouts = await grove.query<Scout>().many();
      final users = await grove.query<GroveUser>().many();
      final roles = await grove.query<GroveRole>().many();
      final picklists = await grove.query<GrovePicklist>().many();

      expect(events.map((e) => e.id), contains('2026new'));
      expect(teams.length, 75);
      expect(matches.length, 153);
      expect(packs.length, 2);
      expect(reports.length, 1083);
      expect(scouts.length, 12);
      expect(users.length, 5);
      final demoUser = users.singleWhere((u) => u.id == snapshot.demoSubject);
      expect(demoUser.name, 'Demo Account');
      expect(demoUser.email, 'demo@tahomarobotics.org');
      expect(roles.length, 3);
      expect(picklists.length, 2);

      // Ensure all reports are anonymized.
      for (final report in reports) {
        expect(report.author, 'demo|beariscope-reviewer');
        expect(report.scout?.id, startsWith('demo-scout-'));
      }

      // Mutate locally and verify reset restores clean snapshot.
      await grove.create(Scout(uuid: 'temp-scout', name: 'Temporary Scout'));
      final afterAdd = await grove.query<Scout>().many();
      expect(afterAdd.length, 13);

      container.read(demoModeProvider.notifier).reset();
      final resetGrove = container.read(bearingsGroveProvider);
      final afterReset = await resetGrove.query<Scout>().many();
      expect(afterReset.length, 12);
    },
  );
}
