import 'dart:convert';

import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:honeycomb/honeycomb.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  test(
    'admin CRUD creates, inspects, updates, resets password, and deletes Auth0 users',
    () async {
      final store = EntityStore(
        sqlite3.openInMemory(),
        bearingsEntityRegistry(),
      );
      addTearDown(store.close);

      const adminId = 'auth0|admin';
      const scoutRoleId = 'scout';

      store.mutate(
        EntityMutation(
          mutationId: 'role-scout',
          type: groveRoleEntity.type,
          id: scoutRoleId,
          version: 1,
          kind: MutationKind.create,
          data: GroveRole(
            id: scoutRoleId,
            name: 'Scout',
            permissions: const [gamePackReadPermission],
          ).toJson(),
        ),
        'bootstrap',
      );
      store.mutate(
        EntityMutation(
          mutationId: 'user-admin',
          type: groveUserEntity.type,
          id: adminId,
          version: 1,
          kind: MutationKind.create,
          data: GroveUser(id: adminId, name: 'Admin User').toJson(),
        ),
        'bootstrap',
      );

      final auth0Users = <String, Json>{};
      final passwordResets = <String>[];

      final accounts = AccountService(
        store: store,
        issuer: Uri.parse('https://example.auth0.com/'),
        deviceCredentials: null,
        managementClientId: 'mgmt-client',
        managementClientSecret: 'mgmt-secret',
        client: MockClient((request) async {
          if (request.url.path == '/oauth/token') {
            return http.Response(
              '{"access_token":"mgmt-token","expires_in":600}',
              200,
            );
          }
          if (request.url.path == '/dbconnections/change_password' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Json;
            passwordResets.add(body['email'] as String);
            return http.Response('ok', 200);
          }
          expect(request.headers['authorization'], 'Bearer mgmt-token');
          if (request.url.path == '/api/v2/users' && request.method == 'POST') {
            final body = jsonDecode(request.body) as Json;
            const createdId = 'auth0|created-1';
            final user = <String, dynamic>{
              'user_id': createdId,
              'name': body['name'],
              'email': body['email'],
              'email_verified': body['email_verified'] ?? false,
              'blocked': false,
              'created_at': '2026-12-01T00:00:00.000Z',
              'updated_at': '2026-12-01T00:00:00.000Z',
              'logins_count': 0,
              'identities': [
                {
                  'provider': 'auth0',
                  'connection': body['connection'],
                  'isSocial': false,
                },
              ],
            };
            auth0Users[createdId] = user;
            return http.Response(jsonEncode(user), 201);
          }
          if (request.url.path.startsWith('/api/v2/users/')) {
            final id = Uri.decodeComponent(
              request.url.path.substring('/api/v2/users/'.length),
            );
            final existing = auth0Users[id];
            if (existing == null) return http.Response('{}', 404);
            if (request.method == 'GET') {
              return http.Response(jsonEncode(existing), 200);
            }
            if (request.method == 'PATCH') {
              final patch = jsonDecode(request.body) as Json;
              existing.addAll(patch);
              existing['updated_at'] = '2026-12-02T00:00:00.000Z';
              return http.Response(jsonEncode(existing), 200);
            }
            if (request.method == 'DELETE') {
              auth0Users.remove(id);
              return http.Response('', 204);
            }
          }
          return http.Response('unexpected', 500);
        }),
      );
      addTearDown(accounts.close);

      final authorization = EntityAuthorization(
        store,
        bootstrapSubject: adminId,
      );
      final actor = AuthenticatedActor(
        adminId,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        clientId: 'admin-client',
      );
      void authorize({
        String? targetUserId,
        Iterable<String> roles = const [],
        bool requireMutate = true,
      }) => authorization.authorizeUserAdmin(
        actor,
        targetUserId: targetUserId,
        roles: roles,
        requireMutate: requireMutate,
      );

      // 1. Create user with initial role and setup email
      final created = await accounts.runAdmin(
        actor,
        'adminCreateUser',
        {
          'name': 'Jane Scout',
          'email': 'jane@example.com',
          'roles': [scoutRoleId],
        },
        authorize: authorize,
      );
      expect(created['userId'], 'auth0|created-1');
      expect(created['passwordResetSent'], isTrue);
      expect(passwordResets, ['jane@example.com']);

      final stored = GroveUser.fromJson(
        store.get(groveUserEntity.type, 'auth0|created-1')!.data,
      );
      expect(stored.name, 'Jane Scout');
      expect(stored.email, 'jane@example.com');
      expect(stored.roles.map((r) => r.id), [scoutRoleId]);

      // 2. Inspect Auth0 details
      final details = await accounts.runAdmin(
        actor,
        'adminGetUserDetails',
        {'userId': 'auth0|created-1'},
        authorize: authorize,
      );
      expect(details['blocked'], isFalse);
      expect(details['emailVerified'], isFalse);
      expect((details['identities'] as List).length, 1);

      // 3. Update email, blocked status, and clear roles
      final updated = await accounts.runAdmin(
        actor,
        'adminUpdateUser',
        {
          'userId': 'auth0|created-1',
          'name': 'Jane Updated',
          'email': 'jane.updated@example.com',
          'blocked': true,
          'roles': <String>[],
        },
        authorize: authorize,
      );
      expect(updated['blocked'], isTrue);

      final updatedStored = GroveUser.fromJson(
        store.get(groveUserEntity.type, 'auth0|created-1')!.data,
      );
      expect(updatedStored.name, 'Jane Updated');
      expect(updatedStored.email, 'jane.updated@example.com');
      expect(updatedStored.roles, isEmpty);

      // 4. Trigger password reset
      await accounts.runAdmin(
        actor,
        'adminResetPassword',
        {'userId': 'auth0|created-1'},
        authorize: authorize,
      );
      expect(passwordResets, ['jane@example.com', 'jane.updated@example.com']);

      // 5. Self-delete is rejected
      expect(
        () => accounts.runAdmin(
          actor,
          'adminDeleteUser',
          {'userId': adminId},
          authorize: authorize,
        ),
        throwsArgumentError,
      );

      // 6. Delete target user
      await accounts.runAdmin(
        actor,
        'adminDeleteUser',
        {'userId': 'auth0|created-1'},
        authorize: authorize,
      );
      expect(auth0Users.containsKey('auth0|created-1'), isFalse);
      expect(
        store.get(groveUserEntity.type, 'auth0|created-1')?.deleted,
        isTrue,
      );
      final audit = authorization.auditPage(actor, {
        'entityId': 'auth0|created-1',
      });
      expect(
        (audit['entries'] as List).cast<Json>().map((entry) => entry['action']),
        [
          'delete',
          'password_reset_sent',
          'block',
          'update',
          'password_setup_sent',
          'create',
        ],
      );
      expect(jsonEncode(audit), contains('jane.updated@example.com'));
    },
  );

  test(
    'authorizeUserAdmin enforces capability and privilege escalation rules',
    () {
      final store = EntityStore(
        sqlite3.openInMemory(),
        bearingsEntityRegistry(),
      );
      addTearDown(store.close);

      store.mutate(
        EntityMutation(
          mutationId: 'r-user-mgr',
          type: groveRoleEntity.type,
          id: 'user_mgr',
          version: 1,
          kind: MutationKind.create,
          data: GroveRole(
            id: 'user_mgr',
            name: 'User Manager',
            permissions: const ['identity.user.read', 'identity.user.mutate'],
          ).toJson(),
        ),
        'bootstrap',
      );
      store.mutate(
        EntityMutation(
          mutationId: 'r-super',
          type: groveRoleEntity.type,
          id: 'super',
          version: 1,
          kind: MutationKind.create,
          data: GroveRole(
            id: 'super',
            name: 'Super',
            permissions: const [
              'identity.user.read',
              'identity.user.mutate',
              'authorization.role.mutate',
            ],
          ).toJson(),
        ),
        'bootstrap',
      );
      store.mutate(
        EntityMutation(
          mutationId: 'u-mgr',
          type: groveUserEntity.type,
          id: 'auth0|mgr',
          version: 1,
          kind: MutationKind.create,
          data: GroveUser(
            id: 'auth0|mgr',
            roles: [const EntityRef<GroveRole>('user_mgr')],
          ).toJson(),
        ),
        'bootstrap',
      );
      store.mutate(
        EntityMutation(
          mutationId: 'u-super',
          type: groveUserEntity.type,
          id: 'auth0|super',
          version: 1,
          kind: MutationKind.create,
          data: GroveUser(
            id: 'auth0|super',
            roles: [const EntityRef<GroveRole>('super')],
          ).toJson(),
        ),
        'bootstrap',
      );
      store.mutate(
        EntityMutation(
          mutationId: 'u-plain',
          type: groveUserEntity.type,
          id: 'auth0|plain',
          version: 1,
          kind: MutationKind.create,
          data: GroveUser(id: 'auth0|plain').toJson(),
        ),
        'bootstrap',
      );

      final authz = EntityAuthorization(store, bootstrapSubject: 'auth0|root');
      final mgr = AuthenticatedActor(
        'auth0|mgr',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final plain = AuthenticatedActor(
        'auth0|plain',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );

      // Plain user cannot manage users
      expect(
        () => authz.authorizeUserAdmin(plain, targetUserId: 'auth0|plain'),
        throwsA(isA<GroveException>()),
      );

      // User manager cannot mutate a more privileged user
      expect(
        () => authz.authorizeUserAdmin(mgr, targetUserId: 'auth0|super'),
        throwsA(isA<GroveException>()),
      );

      // User manager cannot assign a more privileged role
      expect(
        () => authz.authorizeUserAdmin(
          mgr,
          targetUserId: 'auth0|plain',
          roles: const ['super'],
        ),
        throwsA(isA<GroveException>()),
      );

      // User manager CAN mutate a plain user and assign a role they hold
      authz.authorizeUserAdmin(
        mgr,
        targetUserId: 'auth0|plain',
        roles: const ['user_mgr'],
      );
    },
  );

  test('lists recent user logins from Auth0 logs', () async {
    final store = EntityStore(sqlite3.openInMemory(), bearingsEntityRegistry());
    addTearDown(store.close);

    const adminId = 'auth0|admin';
    const targetId = 'auth0|scout-1';
    final accounts = AccountService(
      store: store,
      issuer: Uri.parse('https://example.auth0.com/'),
      deviceCredentials: null,
      managementClientId: 'mgmt-id',
      managementClientSecret: 'mgmt-secret',
      client: MockClient((request) async {
        if (request.url.path == '/oauth/token') {
          return http.Response(
            '{"access_token":"mgmt-token","expires_in":600}',
            200,
          );
        }
        if (request.url.path == '/api/v2/clients') {
          return http.Response(
            jsonEncode([
              {'client_id': 'client-beariscope', 'name': 'Beariscope'},
            ]),
            200,
          );
        }
        final encodedTarget = Uri.encodeComponent(targetId);
        if (request.url.path == '/api/v2/users/$encodedTarget/logs') {
          return http.Response(
            jsonEncode([
              {
                'date': '2026-12-09T16:00:00Z',
                'type': 's',
                'client_id': 'client-beariscope',
                'client_name': 'Beariscope',
                'ip': '192.0.2.10',
                'user_agent':
                    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)',
              },
              {
                'date': '2026-12-09T15:59:00Z',
                'type': 'fp',
                'description': 'Wrong email or password.',
                'client_id': 'client-beariscope',
                'ip': '192.0.2.10',
              },
            ]),
            200,
          );
        }
        return http.Response(
          'unexpected ${request.method} ${request.url}',
          500,
        );
      }),
    );
    addTearDown(accounts.close);

    final actor = AuthenticatedActor(
      adminId,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
    void authorize({
      String? targetUserId,
      Iterable<String> roles = const [],
      bool requireMutate = true,
    }) {}

    final snapshot = await accounts.runAdmin(
      actor,
      'adminGetUserLogins',
      {'userId': targetId},
      authorize: authorize,
    );
    final logins = (snapshot['logins'] as List).cast<Json>();
    expect(logins, hasLength(2));
    expect(logins.first['success'], isTrue);
    expect(logins.first['client'], 'Beariscope');
    expect(logins.last['success'], isFalse);
  });

  test(
    'lists and revokes device credentials grouped by client and device',
    () async {
      final store = EntityStore(
        sqlite3.openInMemory(),
        bearingsEntityRegistry(),
      );
      addTearDown(store.close);

      const adminId = 'auth0|admin';
      const targetId = 'auth0|scout-1';
      store.mutate(
        EntityMutation(
          mutationId: 'seed-target',
          type: groveUserEntity.type,
          id: targetId,
          version: groveUserEntity.version,
          kind: MutationKind.create,
          data: GroveUser(
            id: targetId,
            name: 'Alex Scout',
            email: 'alex@example.com',
          ).toJson(),
        ),
        adminId,
      );

      final credentials = <Json>[
        {
          'id': 'dcr_1',
          'type': 'refresh_token',
          'client_id': 'client-beariscope',
          'device_name': 'Chrome',
        },
        {
          'id': 'dcr_2',
          'type': 'rotating_refresh_token',
          'client_id': 'client-beariscope',
          'device_name': 'Chrome',
        },
        {
          'id': 'dcr_3',
          'type': 'refresh_token',
          'client_id': 'client-admin',
          'device_name': 'Firefox',
        },
      ];

      final accounts = AccountService(
        store: store,
        issuer: Uri.parse('https://example.auth0.com/'),
        deviceCredentials: null,
        managementClientId: 'mgmt-id',
        managementClientSecret: 'mgmt-secret',
        client: MockClient((request) async {
          if (request.url.path == '/oauth/token') {
            return http.Response(
              '{"access_token":"mgmt-token","expires_in":600}',
              200,
            );
          }
          if (request.url.path == '/api/v2/clients') {
            return http.Response(
              jsonEncode([
                {'client_id': 'client-beariscope', 'name': 'Beariscope'},
                {'client_id': 'client-admin', 'name': 'Admin Control'},
              ]),
              200,
            );
          }
          if (request.url.path == '/api/v2/device-credentials' &&
              request.method == 'GET') {
            final type = request.url.queryParameters['type'];
            return http.Response(
              jsonEncode(
                credentials.where((item) => item['type'] == type).toList(),
              ),
              200,
            );
          }
          if (request.url.path.startsWith('/api/v2/device-credentials/') &&
              request.method == 'DELETE') {
            final id = request.url.path.substring(
              '/api/v2/device-credentials/'.length,
            );
            credentials.removeWhere((item) => item['id'] == id);
            return http.Response('', 204);
          }
          return http.Response(
            'unexpected ${request.method} ${request.url}',
            500,
          );
        }),
      );
      addTearDown(accounts.close);

      final actor = AuthenticatedActor(
        adminId,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      void authorize({
        String? targetUserId,
        Iterable<String> roles = const [],
        bool requireMutate = true,
      }) {}

      final snapshot = await accounts.runAdmin(
        actor,
        'adminGetUserDevices',
        {'userId': targetId},
        authorize: authorize,
      );
      expect(snapshot['supported'], isTrue);
      final devices = (snapshot['devices'] as List).cast<Json>();
      expect(devices, hasLength(2));
      expect(devices.first['client'], 'Beariscope');
      expect(devices.first['device'], 'Chrome');
      expect(devices.first['tokenCount'], 2);
      expect(devices.first['credentialIds'], ['dcr_1', 'dcr_2']);

      await accounts.runAdmin(
        actor,
        'adminRevokeDeviceCredentials',
        {
          'userId': targetId,
          'credentialIds': ['dcr_1', 'dcr_2'],
          'client': 'Beariscope',
          'device': 'Chrome',
        },
        authorize: authorize,
      );
      expect(credentials, hasLength(1));

      final audit = store.audit.page({}, {groveUserEntity.type});
      final entries = (audit['entries'] as List).cast<Json>();
      expect(entries.first['action'], 'device_revoked');
    },
  );
}
