import 'dart:convert';

import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:honeycomb/honeycomb.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late EntityStore store;
  late EntityAuthorization authorization;
  const bootstrap = 'auth0|bootstrap';

  AuthenticatedActor actor(String id) => AuthenticatedActor(
    id,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
  );

  void create(String type, String id, Json data) {
    store.mutate(
      EntityMutation(
        mutationId: 'create:$type:$id',
        type: type,
        id: id,
        version: 1,
        kind: MutationKind.create,
        data: data,
      ),
      bootstrap,
    );
  }

  setUp(() {
    store = EntityStore(sqlite3.openInMemory(), bearingsEntityRegistry());
    authorization = EntityAuthorization(store, bootstrapSubject: bootstrap);
    addTearDown(store.close);
  });

  test(
    'audit permission and entity read access are enforced on the server',
    () {
      const reader = 'auth0|reader';
      const roleId = 'audit-users';
      final role = GroveRole(
        id: roleId,
        name: 'User auditor',
        permissions: const [groveAuditReadPermission, 'identity.user.read'],
      );
      create(groveRoleEntity.type, roleId, role.toJson());
      final user = GroveUser(id: reader, roles: const [EntityRef(roleId)]);
      create(groveUserEntity.type, reader, user.toJson());

      final page = authorization.auditPage(actor(reader), {});
      expect(page['entityTypes'], [groveUserEntity.type]);
      expect((page['entries'] as List).single['entityId'], reader);
      expect(
        () => authorization.auditPage(actor(reader), {
          'type': groveRoleEntity.type,
        }),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'forbidden',
          ),
        ),
      );
      expect(
        () => authorization.auditPage(actor('auth0|ordinary'), {}),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'forbidden',
          ),
        ),
      );
    },
  );

  test('filters committed changes and returns complete historical values', () {
    const id = 'auth0|scout';
    final type = groveUserEntity.type;
    final user = GroveUser(id: id, name: 'Initial', email: 'old@example.com');
    create(type, id, user.toJson());
    final update = EntityMutation(
      mutationId: 'update-scout',
      type: type,
      id: id,
      version: 1,
      kind: MutationKind.update,
      changes: [
        FieldChange(['name'], 'Requested'),
        FieldChange(['email'], 'new@example.com'),
      ],
    );
    const editor = 'auth0|editor';
    store.mutate(
      update,
      editor,
      confirmedChanges: [
        FieldChange(['name'], 'Confirmed'),
        FieldChange(['email'], 'confirmed@example.com'),
      ],
    );
    store.mutate(update, editor);

    final page = authorization.auditPage(actor(bootstrap), {
      'type': type,
      'entityId': id,
      'actor': editor,
      'action': 'update',
      'from': '2020-01-01T00:00:00Z',
      'until': '2099-01-01T00:00:00Z',
    });
    final entry = (page['entries'] as List).single as Json;
    expect(entry['label'], 'Confirmed');
    expect(
      entry['changes'],
      unorderedEquals([
        {'field': 'name', 'before': 'Initial', 'after': 'Confirmed'},
        {
          'field': 'email',
          'before': 'old@example.com',
          'after': 'confirmed@example.com',
        },
      ]),
    );
    expect(jsonEncode(page), contains('confirmed@example.com'));
    expect(
      authorization.auditPage(actor(bootstrap), {
        'until': '2020-01-01T00:00:00Z',
      })['entries'],
      isEmpty,
    );
  });

  test('imported records sharing one revision group into one entry', () {
    final type = competitionEventEntity.type;
    store.replaceExternalDataset(
      'tba',
      List.generate(
        55,
        (index) => EntityRecord(
          type: type,
          id: 'event-$index',
          version: competitionEventEntity.version,
          data: {'id': 'event-$index', 'name': 'Event $index'},
        ),
      ),
      checkpoint: () {},
    );
    expect(
      authorization.auditPage(actor(bootstrap), {'type': type})['entries'],
      isEmpty,
    );
    final page = authorization.auditPage(actor(bootstrap), {
      'type': type,
      'includeSystem': true,
    });
    final entry = (page['entries'] as List).cast<Json>().single;
    expect(entry['actor'], 'honeycomb:tba');
    expect(entry['action'], 'create');
    expect((entry['group'] as Json)['count'], 55);
    expect((entry['group'] as Json)['entities'], 55);
    expect(entry.containsKey('changes'), isFalse);
    expect(entry['edits'] as List, hasLength(50));
  });

  test('audit cursors page across groups', () {
    final type = competitionEventEntity.type;
    for (var index = 0; index < 30; index++) {
      store
        ..replaceExternalDataset('tba', [
          EntityRecord(
            type: type,
            id: 'event-$index',
            version: competitionEventEntity.version,
            data: {'id': 'event-$index', 'name': 'Event $index'},
          ),
        ], checkpoint: () {})
        ..replaceExternalDataset('tba', [], checkpoint: () {});
    }
    final first = authorization.auditPage(actor(bootstrap), {
      'type': type,
      'includeSystem': true,
    });
    final entries = (first['entries'] as List).cast<Json>();
    expect(entries, hasLength(50));
    final second = authorization.auditPage(actor(bootstrap), {
      'type': type,
      'includeSystem': true,
      'before': first['next'],
    });
    final older = (second['entries'] as List).cast<Json>();
    expect(older, hasLength(10));
    expect({
      for (final entry in [...entries, ...older]) entry['key'],
    }, hasLength(60));
    expect(second['next'], isNull);
    final removed = authorization.auditPage(actor(bootstrap), {
      'includeSystem': true,
      'action': 'delete',
      'entityId': 'event-0',
    });
    expect((removed['entries'] as List).single['label'], 'Event 0');
  });

  group('picklists', () {
    const id = 'list-1';
    final now = DateTime.utc(2026);
    final type = grovePicklistEntity.type;

    GrovePicklist list(List<String> teams) => GrovePicklist(
      id: id,
      eventKey: '2026test',
      title: 'First pick',
      emoji: '🎯',
      createdAt: now,
      updatedAt: now,
    ).replaceTeams(teams, at: now);

    void edit(List<String> teams, String name, {String? editor}) {
      final record = store.get(type, id)!;
      final next = GrovePicklist.fromJson(record.data).replaceTeams(
        teams,
        at: now,
      );
      store.mutate(
        EntityMutation(
          mutationId: name,
          type: type,
          id: id,
          version: grovePicklistEntity.version,
          kind: MutationKind.update,
          changes: [
            FieldChange(['teamChanges'], next.toJson()['teamChanges']),
          ],
        ),
        editor ?? bootstrap,
      );
    }

    test('bursts collapse into one entry with a net team diff', () {
      create(type, id, list(['frc1', 'frc2', 'frc3']).toJson());
      edit(['frc3', 'frc1', 'frc2'], 'a');
      edit(['frc3', 'frc1', 'frc2', 'frc9'], 'b');
      edit(['frc3', 'frc2', 'frc9'], 'c');

      final page = authorization.auditPage(actor(bootstrap), {'type': type});
      final entries = (page['entries'] as List).cast<Json>();
      expect(entries, hasLength(2));
      final grouped = entries.first;
      expect((grouped['group'] as Json)['count'], 3);
      expect(grouped['edits'] as List, hasLength(3));
      final picklist = grouped['picklist'] as Json;
      expect(picklist['added'], ['frc9']);
      expect(picklist['removed'], ['frc1']);
      // Swapping two teams is ambiguous, so either may be reported as moved.
      expect(picklist['moved'], hasLength(1));
      expect(jsonEncode(grouped), isNot(contains('teamChanges')));
      expect(entries.last['action'], 'create');
    });

    test('huge groups ship a capped timeline but an exact count', () {
      create(type, id, list([]).toJson());
      for (var index = 0; index < 60; index++) {
        edit(['frc$index'], 'many-$index');
      }
      final page = authorization.auditPage(actor(bootstrap), {'type': type});
      final grouped = (page['entries'] as List).cast<Json>().first;
      expect((grouped['group'] as Json)['count'], 60);
      expect(grouped['edits'] as List, hasLength(50));
    });

    test('different editors are merged with a net diff', () {
      create(type, id, list(['frc1']).toJson());
      edit(['frc1', 'frc2'], 'a');
      edit(['frc1', 'frc2', 'frc3'], 'b', editor: 'auth0|other');

      final page = authorization.auditPage(actor(bootstrap), {'type': type});
      final entries = (page['entries'] as List).cast<Json>();
      expect(entries, hasLength(2));
      expect(entries.first['actors'], ['auth0|other', bootstrap]);
      expect((entries.first['picklist'] as Json)['added'], ['frc2', 'frc3']);
    });

    test('edits to several entities of one type group without a net diff', () {
      for (final other in ['list-2', 'list-3']) {
        final base = GrovePicklist(
          id: other,
          eventKey: '2026test',
          title: other,
          emoji: '🎯',
          createdAt: now,
          updatedAt: now,
        );
        create(type, other, base.toJson());
      }
      for (final other in ['list-2', 'list-3']) {
        store.mutate(
          EntityMutation(
            mutationId: 'rename-$other',
            type: type,
            id: other,
            version: grovePicklistEntity.version,
            kind: MutationKind.update,
            changes: [
              FieldChange(['title'], 'Renamed $other'),
            ],
          ),
          bootstrap,
        );
      }
      final page = authorization.auditPage(actor(bootstrap), {'type': type});
      final grouped = (page['entries'] as List).cast<Json>().first;
      expect((grouped['group'] as Json)['entities'], 2);
      expect(grouped.containsKey('changes'), isFalse);
      expect((grouped['edits'] as List).first['fields'], ['title']);
    });
  });
}
