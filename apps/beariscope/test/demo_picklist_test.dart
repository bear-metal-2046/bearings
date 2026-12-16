import 'dart:convert';

import 'package:beariscope/pages/picklists/picklist_model.dart';
import 'package:beariscope/pages/picklists/picklist_provider.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/providers/demo_sandbox_provider.dart';
import 'package:beariscope/providers/shared_preferences_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NewtonEvent extends CurrentEvent {
  @override
  String build() => '2026new';
}

class _SignedOut extends AuthStatusNotifier {
  @override
  AuthStatus build() => AuthStatus.unauthenticated;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('demo picklists never read or overwrite real drafts', () async {
    final snapshot = await loadBundledDemoSnapshot();
    final original = Picklist(
      id: 'team-draft',
      eventKey: snapshot.eventKey,
      title: 'Private team draft',
      emoji: '🐻',
      teamKeys: const ['frc2046'],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    const storageKey = PicklistLibraryNotifier.storageKey;
    final stored = jsonEncode([original.toJson()]);
    SharedPreferences.setMockInitialValues({storageKey: stored});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        currentEventProvider.overrideWith(_NewtonEvent.new),
        sharedPreferencesProvider.overrideWithValue(prefs),
        authStatusProvider.overrideWith(_SignedOut.new),
      ],
    );
    addTearDown(container.dispose);
    final demo = container.read(demoModeProvider.notifier);
    List<Picklist> picklists() => container.read(picklistLibraryProvider);

    expect(picklists().single.id, original.id);
    demo.enter(snapshot);
    final examples = picklists();
    expect(examples, hasLength(2));
    expect(examples.map((item) => item.id), isNot(contains(original.id)));
    expect(container.read(sharedPicklistsProvider), isNull);
    final example = examples.first;
    final library = container.read(picklistLibraryProvider.notifier);
    expect(library.canEdit(example), isTrue);
    expect(library.open(example.id), isNull);

    await library.customize(example.id, title: 'Demo edit');
    final created = await library.create(title: 'Demo draft');
    expect(
      picklists().map((item) => item.title),
      containsAll(['Demo edit', created.title]),
    );
    expect(prefs.getString(storageKey), stored);

    demo.reset();
    expect(
      picklists().map((item) => item.title),
      unorderedEquals(examples.map((item) => item.title)),
    );
    await library.delete(example.id);
    expect(picklists(), hasLength(1));

    demo.exit();
    expect(picklists().single.id, original.id);
    expect(prefs.getString(storageKey), stored);
    demo.enter(snapshot);
    expect(picklists(), hasLength(2));
  });
}
