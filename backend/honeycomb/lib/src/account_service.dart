import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:honeycomb/src/authorization.dart';
import 'package:honeycomb/src/entity_store.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

/// Keeps shared Auth0 profile fields in Grove and hosts uploaded photos.
class AccountService {
  AccountService({
    required this.store,
    required this.issuer,
    required this.deviceCredentials,
    this.managementClientId,
    this.managementClientSecret,
    this.publicApiUrl,
    http.Client? client,
  }) : _client = client ?? http.Client() {
    store.database.execute('''
CREATE TABLE IF NOT EXISTS profile_photos (
  id TEXT PRIMARY KEY,
  owner TEXT NOT NULL UNIQUE,
  photo BLOB NOT NULL
)
''');
    store.database.execute('''
CREATE TABLE IF NOT EXISTS profile_photo_uploads (
  id TEXT PRIMARY KEY,
  owner TEXT NOT NULL,
  photo BLOB NOT NULL,
  created_at INTEGER NOT NULL
)
''');
    store.database.execute('''
CREATE INDEX IF NOT EXISTS profile_photo_uploads_owner
ON profile_photo_uploads (owner)
''');
    store.database.execute('''
CREATE TABLE IF NOT EXISTS auth0_user_profiles (
  id TEXT PRIMARY KEY,
  updated_at TEXT,
  data TEXT NOT NULL
)
''');
  }

  final EntityStore store;
  final Uri issuer;
  final String? managementClientId;
  final String? managementClientSecret;
  final Uri? publicApiUrl;
  final Json? deviceCredentials;
  final http.Client _client;
  ({String token, DateTime expires})? _managementToken;
  Future<String>? _loadingToken;
  Map<String, String>? _clientNames;
  final _accountWrites = <String, Future<void>>{};

  static const _profileFields = {
    'name': 'name',
    'email': 'email',
    'email_verified': 'emailVerified',
    'picture': 'avatarUrl',
  };
  static const _identityActor = 'honeycomb:auth0';

  /// Whether Honeycomb can access the Auth0 Management API.
  bool get managementEnabled =>
      (managementClientId?.isNotEmpty ?? false) &&
      (managementClientSecret?.isNotEmpty ?? false);

  void close() => _client.close();

  Future<T> _serialize<T>(String id, Future<T> Function() work) async {
    final job = (_accountWrites[id] ?? Future<void>.value()).then(
      (_) => work(),
    );
    final tail = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _accountWrites[id] = tail;
    try {
      return await job;
    } finally {
      if (identical(_accountWrites[id], tail)) {
        unawaited(_accountWrites.remove(id));
      }
    }
  }

  Future<Json> run(AuthenticatedActor actor, String action, Json args) async {
    if (actor.id.endsWith('@clients')) {
      throw const GroveException('forbidden', 'A user account is required');
    }
    if (action == 'refreshProfile') {
      _requireLiveAccount(actor.id, actor);
      if (managementEnabled) await refreshUser(actor.id);
      return {};
    }
    return _serialize(actor.id, () => _run(actor, action, args));
  }

  /// Runs an admin operation against Auth0 and Grove after authorization.
  Future<Json> runAdmin(
    AuthenticatedActor actor,
    String action,
    Json args, {
    required void Function({
      String? targetUserId,
      Iterable<String> roles,
      bool requireMutate,
    })
    authorize,
  }) async {
    if (!managementEnabled) {
      throw const GroveException(
        'unavailable',
        'Auth0 management is not configured',
      );
    }
    switch (action) {
      case 'adminGetUserDetails':
        final userId = _requireUserId(args);
        authorize(targetUserId: userId, requireMutate: false);
        final profile = await _user('GET', userId);
        final identities = (profile['identities'] as List? ?? const [])
            .whereType<Json>()
            .map(
              (item) => <String, dynamic>{
                'provider': item['provider'],
                'connection': item['connection'],
                'isSocial': item['isSocial'] == true,
              },
            )
            .toList();
        return {
          'userId': profile['user_id'] ?? userId,
          'blocked': profile['blocked'] == true,
          'emailVerified': profile['email_verified'] == true,
          'createdAt': profile['created_at'],
          'updatedAt': profile['updated_at'],
          'lastLogin': profile['last_login'],
          'loginsCount': profile['logins_count'],
          'identities': identities,
        };
      case 'adminRefreshUser':
        final userId = _requireUserId(args);
        authorize(targetUserId: userId, requireMutate: false);
        _managementToken = null;
        await refreshUser(userId);
        return {'userId': userId};
      case 'adminGetUserLogins':
        final userId = _requireUserId(args);
        authorize(targetUserId: userId, requireMutate: false);
        return _getUserLogins(userId);
      case 'adminGetUserDevices':
        final userId = _requireUserId(args);
        authorize(targetUserId: userId, requireMutate: false);
        return _getUserDevices(userId);
      case 'adminRevokeDeviceCredentials':
        final userId = _requireUserId(args);
        authorize(targetUserId: userId, requireMutate: true);
        final ids = (args['credentialIds'] as List? ?? const [])
            .whereType<String>()
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toList();
        if (ids.isEmpty) {
          throw ArgumentError('credentialIds required');
        }
        await _revokeDeviceCredentials(
          actor: actor,
          userId: userId,
          credentialIds: ids,
          device: args['device'] as String?,
          client: args['client'] as String?,
          all: args['all'] == true,
        );
        return {'userId': userId};
      case 'adminCreateUser':
        final email = _requireValidEmail(args['email']);
        final name = _requireValidName(args['name']);
        final rawPassword = args['password'] as String?;
        final hasPassword = rawPassword != null && rawPassword.isNotEmpty;
        final password = hasPassword ? rawPassword : _generateTempPassword();
        final connection =
            (args['connection'] as String?)?.trim().isNotEmpty == true
            ? (args['connection'] as String).trim()
            : 'Username-Password-Authentication';
        final emailVerified = args['emailVerified'] == true;
        final verifyEmail = args.containsKey('verifyEmail')
            ? args['verifyEmail'] == true
            : !emailVerified;
        final sendPasswordReset = args.containsKey('sendPasswordReset')
            ? args['sendPasswordReset'] == true
            : !hasPassword;
        final roles = _parseRoleIds(args['roles']);
        authorize(roles: roles);

        final created = await _request(
          'POST',
          issuer.resolve('api/v2/users'),
          token: await _token(),
          body: {
            'connection': connection,
            'email': email,
            'name': name,
            'password': password,
            'email_verified': emailVerified,
            'verify_email': verifyEmail,
          },
        );
        final userId = created['user_id'] as String?;
        if (userId == null || userId.isEmpty) {
          throw const GroveException(
            'unavailable',
            'Auth0 did not return a user ID',
          );
        }
        await _serialize(userId, () async {
          final record = _mergeProfile(
            userId,
            {for (final field in _profileFields.keys) field: created[field]},
            actor: actor.id,
            updatedAt: created['updated_at'] as String?,
            explicit: _profileFields.keys.toSet(),
            extraChanges: roles.isEmpty
                ? const []
                : [
                    FieldChange(['roles'], roles),
                  ],
          );
          if (record == null) {
            throw const GroveException('unavailable', 'Account is unavailable');
          }
        });
        var passwordResetSent = false;
        if (sendPasswordReset && actor.clientId != null) {
          try {
            await _request(
              'POST',
              issuer.resolve('dbconnections/change_password'),
              body: {
                'client_id': actor.clientId,
                'email': email,
                'connection': connection,
              },
              decode: false,
            );
            passwordResetSent = true;
          } catch (_) {
            // User was already created in Auth0; report reset status back.
          }
        }
        if (passwordResetSent) {
          _auditAccountAction(actor, userId, 'password_setup_sent');
        }
        return {
          'userId': userId,
          'email': created['email'] ?? email,
          'name': created['name'] ?? name,
          'passwordResetSent': passwordResetSent,
        };
      case 'adminUpdateUser':
        final userId = _requireUserId(args);
        final hasRoles = args.containsKey('roles') && args['roles'] != null;
        final roles = hasRoles
            ? _parseRoleIds(args['roles'])
            : const <String>[];
        return _serialize(userId, () async {
          authorize(targetUserId: userId, roles: roles);
          final patch = <String, dynamic>{};
          if (args.containsKey('name') && args['name'] != null) {
            patch['name'] = _requireValidName(args['name']);
          }
          if (args.containsKey('email') && args['email'] != null) {
            patch['email'] = _requireValidEmail(args['email']);
          }
          if (args.containsKey('emailVerified') &&
              args['emailVerified'] != null) {
            patch['email_verified'] = args['emailVerified'] == true;
          }
          if (args.containsKey('verifyEmail') && args['verifyEmail'] != null) {
            patch['verify_email'] = args['verifyEmail'] == true;
          }
          if (args.containsKey('blocked') && args['blocked'] != null) {
            patch['blocked'] = args['blocked'] == true;
          }
          Json? updatedAuth0;
          if (patch.isNotEmpty) {
            updatedAuth0 = await _user('PATCH', userId, patch);
          }
          final profileUpdates = <String, dynamic>{
            if (updatedAuth0 != null)
              for (final key in _profileFields.keys)
                if (patch.containsKey(key) && updatedAuth0.containsKey(key))
                  key: updatedAuth0[key],
          };
          final extraChanges = <FieldChange>[
            if (hasRoles) FieldChange(['roles'], roles),
          ];
          if (profileUpdates.isNotEmpty || extraChanges.isNotEmpty) {
            _mergeProfile(
              userId,
              profileUpdates,
              actor: actor.id,
              updatedAt: updatedAuth0?['updated_at'] as String?,
              explicit: profileUpdates.keys.toSet(),
              extraChanges: extraChanges,
            );
          }
          if (updatedAuth0 != null && patch['blocked'] is bool) {
            _auditAccountAction(
              actor,
              userId,
              (updatedAuth0['blocked'] ?? patch['blocked']) == true
                  ? 'block'
                  : 'unblock',
            );
          }
          return {
            'userId': userId,
            if (updatedAuth0 != null && updatedAuth0.containsKey('blocked'))
              'blocked': updatedAuth0['blocked'] == true,
          };
        });
      case 'adminResetPassword':
        final userId = _requireUserId(args);
        return _serialize(userId, () async {
          authorize(targetUserId: userId);
          await _triggerPasswordReset(userId, actor.clientId);
          _auditAccountAction(actor, userId, 'password_reset_sent');
          return {'userId': userId};
        });
      case 'adminDeleteUser':
        final userId = _requireUserId(args);
        if (userId == actor.id) {
          throw ArgumentError(
            'Use Account Settings to delete your own account',
          );
        }
        return _serialize(userId, () async {
          authorize(targetUserId: userId);
          await _user('DELETE', userId);
          _retire(userId, actor.id);
          return {'userId': userId};
        });
      default:
        throw ArgumentError('Unknown admin account action');
    }
  }

  void _auditAccountAction(
    AuthenticatedActor actor,
    String userId,
    String action,
  ) {
    store.audit.record(
      revision: store.revision + 1,
      actor: actor.id,
      type: groveUserEntity.type,
      id: userId,
      action: action,
    );
  }

  Future<Map<String, String>> _loadClientNames() async {
    final cached = _clientNames;
    if (cached != null) return cached;
    try {
      final token = await _token();
      final result = await _requestJson(
        'GET',
        issuer.resolve(
          'api/v2/clients?fields=client_id,name&include_fields=true',
        ),
        token: token,
      );
      if (result is List) {
        final names = <String, String>{};
        for (final item in result.whereType<Json>()) {
          final id = item['client_id'];
          final name = item['name'];
          if (id is String && name is String && name.isNotEmpty) {
            names[id] = name;
          }
        }
        return _clientNames = names;
      }
    } on GroveException {
      // Missing read:clients scope falls back to raw IDs or log client_name.
    }
    return const {};
  }

  Future<Json> _getUserLogins(String userId) async {
    final encoded = Uri.encodeComponent(userId);
    final token = await _token();

    Future<List<Json>> fetchLogs() async {
      final payload = await _requestJson(
        'GET',
        issuer.resolve(
          'api/v2/users/$encoded/logs?per_page=25&page=0&sort=date:-1',
        ),
        token: token,
      );
      return (payload is List ? payload : const []).whereType<Json>().toList();
    }

    final results = await Future.wait([fetchLogs(), _loadClientNames()]);
    final rawLogs = results[0] as List<Json>;
    final clients = results[1] as Map<String, String>;

    final logins = <Json>[];
    for (final log in rawLogs) {
      final type = log['type'] as String? ?? '';
      if (!_loginLogTypes.containsKey(type)) continue;
      final clientId = log['client_id'] as String?;
      final clientName =
          (log['client_name'] as String?)?.trim().isNotEmpty == true
          ? log['client_name'] as String
          : (clientId != null ? clients[clientId] : null);
      logins.add({
        'date': log['date'],
        'type': type,
        'success': _loginLogTypes[type]!,
        if (log['description'] is String) 'description': log['description'],
        if (clientName != null) 'client': clientName,
        if (log['ip'] is String) 'ip': log['ip'],
        if (log['user_agent'] is String) 'userAgent': log['user_agent'],
      });
    }

    return {'userId': userId, 'logins': logins};
  }

  String? _userLabel(String userId) {
    final record = store.get(groveUserEntity.type, userId);
    if (record == null) return null;
    final name = record.data['name'] as String?;
    return (name != null && name.isNotEmpty)
        ? name
        : record.data['email'] as String?;
  }

  Future<Json> _getUserDevices(String userId) async {
    final encoded = Uri.encodeQueryComponent(userId);
    final token = await _token();

    Future<List<Json>> fetchType(String type) async {
      final payload = await _requestJson(
        'GET',
        issuer.resolve('api/v2/device-credentials?user_id=$encoded&type=$type'),
        token: token,
      );
      return (payload is List ? payload : const []).whereType<Json>().toList();
    }

    try {
      final results = await Future.wait([
        fetchType('refresh_token'),
        fetchType('rotating_refresh_token'),
        _loadClientNames(),
      ]);
      final raw = [
        ...(results[0] as List<Json>),
        ...(results[1] as List<Json>),
      ];
      final clients = results[2] as Map<String, String>;

      // Group tokens by (client_id, device_name) to match Auth0's Devices tab.
      final grouped =
          <
            (String, String),
            ({String client, String device, List<String> ids})
          >{};
      for (final item in raw) {
        final id = item['id'];
        if (id is! String || id.isEmpty) continue;
        final clientId = item['client_id'] as String? ?? '';
        final clientName =
            clients[clientId] ?? (clientId.isEmpty ? 'Auth0' : clientId);
        final deviceName = (item['device_name'] as String?)?.trim() ?? '';
        final key = (clientId, deviceName);
        final entry = grouped.putIfAbsent(
          key,
          () => (
            client: clientName,
            device: deviceName.isEmpty ? 'Unknown device' : deviceName,
            ids: <String>[],
          ),
        );
        entry.ids.add(id);
      }

      final devices =
          [
            for (final entry in grouped.values)
              {
                'credentialIds': entry.ids,
                'client': entry.client,
                'device': entry.device,
                'tokenCount': entry.ids.length,
              },
          ]..sort(
            (a, b) =>
                (b['tokenCount'] as int).compareTo(a['tokenCount'] as int),
          );

      return {
        'userId': userId,
        'supported': true,
        'devices': devices,
      };
    } on _Auth0HttpError catch (error) {
      if (error.statusCode == 402 ||
          error.statusCode == 403 ||
          error.statusCode == 404) {
        if (error.statusCode == 403) _managementToken = null;
        return {
          'userId': userId,
          'supported': false,
          'error': error.message,
          'devices': const <Json>[],
        };
      }
      rethrow;
    }
  }

  Future<void> _revokeDeviceCredentials({
    required AuthenticatedActor actor,
    required String userId,
    required List<String> credentialIds,
    String? device,
    String? client,
    bool all = false,
  }) async {
    final token = await _token();
    await Future.wait([
      for (final id in credentialIds)
        _request(
          'DELETE',
          issuer.resolve(
            'api/v2/device-credentials/${Uri.encodeComponent(id)}',
          ),
          token: token,
          decode: false,
          allowMissing: true,
        ),
    ]);
    final label = _userLabel(userId);
    store.audit.record(
      revision: store.revision + 1,
      actor: actor.id,
      type: groveUserEntity.type,
      id: userId,
      action: all ? 'all_devices_revoked' : 'device_revoked',
      details: {
        if (label != null) 'label': label,
        if (device != null && device.isNotEmpty) 'device': device,
        if (client != null && client.isNotEmpty) 'client': client,
        'count': credentialIds.length,
      },
    );
  }

  static const _loginLogTypes = <String, bool>{
    's': true, // Success Login
    'seacft': true, // Success Exchange (Authorization Code for Access Token)
    'sepft': true, // Success Exchange (Password for Access Token)
    'sercft': true, // Success Exchange (Refresh Token)
    'ssa': true, // Success Silent Auth
    'slo': true, // Success Logout
    'f': false, // Failed Login
    'fp': false, // Failed Login (Incorrect Password)
    'fu': false, // Failed Login (Invalid Email/Username)
    'feacft': false, // Failed Exchange
    'fercft': false, // Failed Refresh Token Exchange
    'limit_wc': false, // Blocked Account / Too many logins
  };

  String _requireUserId(Json args) {
    final userId = args['userId'];
    if (userId is! String || userId.isEmpty || userId.length > 256) {
      throw ArgumentError('Valid userId required');
    }
    return userId;
  }

  String _requireValidEmail(Object? raw) {
    if (raw is! String) throw ArgumentError('Invalid email address');
    final email = raw.trim();
    if (email.isEmpty ||
        email.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      throw ArgumentError('Invalid email address');
    }
    return email;
  }

  String _requireValidName(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) {
      throw ArgumentError('Enter a display name');
    }
    return raw.trim();
  }

  List<String> _parseRoleIds(Object? raw) {
    if (raw == null) return const [];
    if (raw is! List) throw ArgumentError('Roles must be a list of role IDs');
    final ids = <String>[];
    for (final item in raw) {
      if (item is! String || item.isEmpty) {
        throw ArgumentError('Invalid role ID');
      }
      if (!ids.contains(item)) ids.add(item);
    }
    return ids;
  }

  String _generateTempPassword() {
    const lower = 'abcdefghijkmnopqrstuvwxyz';
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const digits = '23456789';
    const symbols = '!@#\$%^&*-_+=';
    const all = '$lower$upper$digits$symbols';
    final rng = Random.secure();
    final chars = <String>[
      lower[rng.nextInt(lower.length)],
      upper[rng.nextInt(upper.length)],
      digits[rng.nextInt(digits.length)],
      symbols[rng.nextInt(symbols.length)],
      for (var i = 0; i < 20; i++) all[rng.nextInt(all.length)],
    ]..shuffle(rng);
    return chars.join();
  }

  Future<void> _triggerPasswordReset(String userId, String? clientId) async {
    final profile = await _user('GET', userId);
    final email = profile['email'] as String?;
    final identities = (profile['identities'] as List? ?? const [])
        .whereType<Json>();
    final identity = identities
        .where(
          (item) => item['provider'] == 'auth0' && item['isSocial'] == false,
        )
        .firstOrNull;
    final connection = identity?['connection'] as String?;
    if (email == null || connection == null || clientId == null) {
      throw const GroveException(
        'invalid_request',
        'This account uses an external sign-in provider',
      );
    }
    await _request(
      'POST',
      issuer.resolve('dbconnections/change_password'),
      body: {
        'client_id': clientId,
        'email': email,
        'connection': connection,
      },
      decode: false,
    );
  }

  Future<Json> _run(AuthenticatedActor actor, String action, Json args) async {
    _requireLiveAccount(actor.id, actor);
    switch (action) {
      case 'changeEmail':
        final email = args['email'] as String;
        if (email.length > 254 ||
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
          throw ArgumentError('Invalid email address');
        }
        final result = await _user('PATCH', actor.id, {
          'email': email,
          'email_verified': false,
          'verify_email': true,
        });
        final updated = result['email'] as String;
        _mergeProfile(
          actor.id,
          {
            'email': updated,
            'email_verified': result['email_verified'] ?? false,
          },
          actor: actor.id,
          explicit: const {'email', 'email_verified'},
        );
        return {'email': updated};
      case 'resetPassword':
        await _triggerPasswordReset(actor.id, actor.clientId);
        _auditAccountAction(actor, actor.id, 'password_reset_sent');
        return {};
      case 'deleteAccount':
        await _user('DELETE', actor.id);
        _retire(actor.id, actor.id);
        return {};
      case 'uploadPhoto':
        return {'url': await _savePhoto(actor.id, args['jpeg'] as String)};
      default:
        throw ArgumentError('Unknown account action');
    }
  }

  /// Whether the mutation writes shared profile data to Auth0.
  bool syncsMutation(EntityMutation mutation) =>
      managementEnabled &&
      mutation.type == groveUserEntity.type &&
      mutation.kind == MutationKind.update &&
      !mutation.id.endsWith('@clients') &&
      mutation.changes.any(
        (change) => const {'name', 'avatarUrl'}.contains(change.path.first),
      );

  /// Confirms a Grove profile edit with Auth0 before committing the mutation.
  Future<EntityRecord> syncMutation(
    EntityMutation mutation,
    AuthenticatedActor actor, {
    required void Function() authorize,
  }) => _serialize(mutation.id, () async {
    authorize();
    if (store.mutationReceipt(mutation, actor.id) case final receipt?) {
      return receipt;
    }
    // Validate the entire Grove mutation before changing the Auth0 profile.
    final proposed = commitMutation(
      store.registry,
      mutation,
      store.get(mutation.type, mutation.id),
      0,
    );
    final fields = {
      for (final entry in _profileFields.entries)
        if (const {'name', 'picture'}.contains(entry.key) &&
            mutation.changes.any((change) => change.path.first == entry.value))
          entry.key: proposed.data[entry.value],
    };
    if (fields.containsKey('name') &&
        ((fields['name'] as String?)?.trim().isEmpty ?? true)) {
      throw ArgumentError('Enter a display name');
    }
    if (fields.containsKey('picture')) {
      final picture = Uri.tryParse((fields['picture'] as String?) ?? '');
      if (picture == null ||
          picture.scheme != 'https' ||
          picture.host.isEmpty) {
        throw ArgumentError('Profile photo URL must use HTTPS');
      }
    }
    final result = await _user('PATCH', mutation.id, fields);
    final updatedProfile = {
      for (final key in fields.keys)
        if (result[key] case final String value) key: value,
    };
    final record = _mergeProfile(
      mutation.id,
      updatedProfile,
      actor: actor.id,
      explicit: updatedProfile.keys.toSet(),
      mutation: mutation,
      authorize: authorize,
    );
    if (record == null) {
      throw const GroveException('unavailable', 'Account is unavailable');
    }
    return record;
  });

  /// Fetches one page of Auth0's directory index.
  Future<Json> listUsers(int page, {String? query}) async {
    final url = issuer
        .resolve('api/v2/users')
        .replace(
          queryParameters: {
            'search_engine': 'v3',
            'page': '$page',
            'per_page': '100',
            'include_totals': 'true',
            'fields': 'user_id,updated_at',
            'include_fields': 'true',
            if (query != null) 'q': query,
          },
        );
    return _request('GET', url, token: await _token());
  }

  /// Profiles previously observed through the Management API.
  Set<String> get importedUserIds => store.database
      .select('SELECT id FROM auth0_user_profiles')
      .map((row) => row['id'] as String)
      .toSet();

  /// Refreshes a user by ID and returns whether an API lookup was needed.
  Future<bool> refreshUser(
    String id, {
    String? catalogVersion,
    bool confirmDeletion = false,
    Json reportedChanges = const {},
  }) => _serialize(id, () async {
    if (id.endsWith('@clients') ||
        (store.get(groveUserEntity.type, id)?.deleted ?? false)) {
      return false;
    }
    final known = store.database.select(
      'SELECT updated_at FROM auth0_user_profiles WHERE id = ?',
      [id],
    ).firstOrNull?['updated_at'];
    if (catalogVersion != null &&
        known == catalogVersion &&
        store.database.select(
          'SELECT 1 FROM profile_photo_uploads WHERE owner = ? LIMIT 1',
          [id],
        ).isEmpty) {
      return false;
    }
    final Json profile;
    try {
      profile = await _user('GET', id);
    } on GroveException catch (error) {
      if (error.code != 'not_found') rethrow;
      if (confirmDeletion || known != null) _retire(id, _identityActor);
      return true;
    }
    if (profile['user_id'] != id) {
      throw const GroveException('unavailable', 'Invalid Auth0 user profile');
    }
    _mergeProfile(
      id,
      {for (final field in _profileFields.keys) field: profile[field]},
      actor: _identityActor,
      updatedAt: profile['updated_at'] as String?,
      explicit: {
        for (final entry in reportedChanges.entries)
          if (profile[entry.key] == entry.value) entry.key,
      },
    );
    // A response can be lost after Auth0 applies a photo change. Retain
    // uncertain uploads until an authoritative refresh can clean them up.
    store.database.execute(
      'DELETE FROM profile_photo_uploads WHERE owner = ? AND created_at < ?',
      [
        id,
        DateTime.now()
            .subtract(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      ],
    );
    return true;
  });

  void _requireLiveAccount(String id, AuthenticatedActor actor) {
    if (!actor.expiresAt.isAfter(DateTime.now()) ||
        (store.get(groveUserEntity.type, id)?.deleted ?? true)) {
      throw const GroveException('unauthenticated', 'Account is unavailable');
    }
  }

  EntityRecord? _mergeProfile(
    String id,
    Json profile, {
    required String actor,
    String? updatedAt,
    Set<String> explicit = const {},
    List<FieldChange> extraChanges = const [],
    EntityMutation? mutation,
    void Function()? authorize,
  }) {
    final current = store.get(groveUserEntity.type, id);
    if (current?.deleted ?? false) return null;
    final saved =
        store.database.select(
              'SELECT data FROM auth0_user_profiles WHERE id = ?',
              [id],
            ).firstOrNull?['data']
            as String?;
    final previous = saved == null
        ? <String, dynamic>{}
        : jsonDecode(saved) as Json;
    final pendingPhoto = _pendingPhotoId(id, profile['picture'] as String?);
    final changes = <FieldChange>[
      ...extraChanges,
      ...?mutation?.changes.where(
        (change) => !profile.keys.any(
          (key) => _profileFields[key] == change.path.first,
        ),
      ),
    ];
    final imported = <String, dynamic>{...previous};
    for (final entry in profile.entries) {
      final field = _profileFields[entry.key]!;
      final remote = field == 'emailVerified'
          ? entry.value as bool?
          : entry.value as String?;
      imported[entry.key] = remote;
      final local = current?.data[field];
      if (local == remote) continue;
      final firstSeen = !previous.containsKey(entry.key);
      final keepLegacyValue =
          firstSeen &&
          local != null &&
          const {'name', 'avatarUrl'}.contains(field);
      if (explicit.contains(entry.key) ||
          (field == 'avatarUrl' && pendingPhoto != null) ||
          (firstSeen ? !keepLegacyValue : previous[entry.key] != remote)) {
        changes.add(FieldChange([field], remote));
      }
    }
    void saveRelatedRows() {
      store.database.execute(
        'REPLACE INTO auth0_user_profiles (id, updated_at, data) VALUES (?, ?, ?)',
        [id, updatedAt, jsonEncode(imported)],
      );
      if (pendingPhoto != null) _promotePhoto(pendingPhoto);
    }

    if (current != null && changes.isEmpty && mutation == null) {
      store.database.execute('BEGIN IMMEDIATE');
      try {
        saveRelatedRows();
        store.database.execute('COMMIT');
      } catch (_) {
        if (!store.database.autocommit) store.database.execute('ROLLBACK');
        rethrow;
      }
      return current;
    }
    final write =
        mutation ??
        EntityMutation(
          mutationId: const Uuid().v4(),
          type: groveUserEntity.type,
          id: id,
          version: groveUserEntity.version,
          kind: current == null ? MutationKind.create : MutationKind.update,
          data: current == null
              ? applyChanges(GroveUser(id: id).toJson(), changes)
              : null,
          changes: current == null ? const [] : changes,
        );
    return store.mutate(
      write,
      actor,
      authorize: authorize,
      writeRelatedRows: saveRelatedRows,
      confirmedChanges: mutation == null ? null : changes,
    );
  }

  void _retire(String id, String actor) {
    final record = store.get(groveUserEntity.type, id);
    if (record == null || record.deleted) return;
    store.mutate(
      EntityMutation(
        mutationId: const Uuid().v4(),
        type: groveUserEntity.type,
        id: id,
        version: groveUserEntity.version,
        kind: MutationKind.delete,
      ),
      actor,
      writeRelatedRows: () {
        store.database.execute('DELETE FROM profile_photos WHERE owner = ?', [
          id,
        ]);
        store.database.execute(
          'DELETE FROM profile_photo_uploads WHERE owner = ?',
          [id],
        );
        store.database.execute('DELETE FROM auth0_user_profiles WHERE id = ?', [
          id,
        ]);
      },
    );
  }

  Future<String> _savePhoto(String owner, String encoded) async {
    final base = publicApiUrl;
    if (base == null || base.scheme != 'https' || !base.path.endsWith('/')) {
      throw const GroveException(
        'unavailable',
        'Photo publishing is not configured',
      );
    }
    final bytes = base64Decode(encoded);
    if (bytes.length < 4 ||
        bytes.length > 2 * 1024 * 1024 ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[bytes.length - 2] != 0xff ||
        bytes.last != 0xd9) {
      throw ArgumentError('Upload a JPEG photo under 2 MiB');
    }
    final id = const Uuid().v4();
    final url = base.resolve('account/photo/$id').toString();
    if (managementEnabled) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final staleBeforeMs = nowMs - const Duration(hours: 1).inMilliseconds;
      store.database.execute(
        'DELETE FROM profile_photo_uploads WHERE created_at < ?',
        [staleBeforeMs],
      );
      store.database.execute(
        '''
DELETE FROM profile_photo_uploads
           WHERE owner = ? AND id NOT IN (
             SELECT id FROM profile_photo_uploads
             WHERE owner = ?
             ORDER BY created_at DESC LIMIT 2
           )''',
        [owner, owner],
      );
      // Keep the old URL live while the new photo is being published to Auth0.
      store.database.execute(
        '''
INSERT INTO profile_photo_uploads (id, owner, photo, created_at)
           VALUES (?, ?, ?, ?)''',
        [id, owner, bytes, nowMs],
      );
      final Json result;
      try {
        result = await _user('PATCH', owner, {'picture': url});
      } on _Auth0HttpError catch (error) {
        if (error.statusCode >= 400 && error.statusCode < 500) {
          store.database.execute(
            'DELETE FROM profile_photo_uploads WHERE id = ?',
            [id],
          );
        }
        rethrow;
      }
      final picture = result['picture'] as String;
      _mergeProfile(
        owner,
        {'picture': picture},
        actor: owner,
        explicit: const {'picture'},
      );
      return picture;
    }
    store.mutate(
      EntityMutation(
        mutationId: const Uuid().v4(),
        type: groveUserEntity.type,
        id: owner,
        version: groveUserEntity.version,
        kind: MutationKind.update,
        changes: [
          FieldChange(['avatarUrl'], url),
        ],
      ),
      owner,
      writeRelatedRows: () {
        store.database.execute(
          'INSERT OR REPLACE INTO profile_photos (id, owner, photo) VALUES (?, ?, ?)',
          [id, owner, bytes],
        );
      },
    );
    return url;
  }

  String? _pendingPhotoId(String owner, String? url) {
    final base = publicApiUrl;
    if (base == null || url == null) return null;
    final id = Uri.tryParse(url)?.pathSegments.lastOrNull;
    if (id == null || base.resolve('account/photo/$id').toString() != url) {
      return null;
    }
    return store.database.select(
          'SELECT id FROM profile_photo_uploads WHERE id = ? AND owner = ?',
          [id, owner],
        ).isEmpty
        ? null
        : id;
  }

  void _promotePhoto(String id) {
    store.database.execute(
      '''
INSERT OR REPLACE INTO profile_photos (id, owner, photo)
SELECT id, owner, photo FROM profile_photo_uploads WHERE id = ?
''',
      [id],
    );
    store.database.execute('DELETE FROM profile_photo_uploads WHERE id = ?', [
      id,
    ]);
  }

  Uint8List? photo(String id) {
    final recentAfter = DateTime.now()
        .subtract(const Duration(minutes: 15))
        .millisecondsSinceEpoch;
    return store.database
            .select(
              '''
SELECT photo FROM profile_photos WHERE id = ?
             UNION ALL SELECT photo FROM profile_photo_uploads
             WHERE id = ? AND created_at >= ?''',
              [id, id, recentAfter],
            )
            .firstOrNull?['photo']
        as Uint8List?;
  }

  Future<Json> _user(String method, String id, [Json? body]) async => _request(
    method,
    issuer.resolve('api/v2/users/${Uri.encodeComponent(id)}'),
    body: body,
    token: await _token(),
    allowMissing: method == 'DELETE',
    missingIsNotFound: method == 'GET',
  );

  Future<String> _token() async {
    final current = _managementToken;
    if (current != null && current.expires.isAfter(DateTime.now())) {
      return current.token;
    }
    return _loadingToken ??= _fetchToken().whenComplete(
      () => _loadingToken = null,
    );
  }

  Future<String> _fetchToken() async {
    final id = managementClientId;
    final secret = managementClientSecret;
    if (id == null || id.isEmpty || secret == null || secret.isEmpty) {
      throw const GroveException(
        'unavailable',
        'Auth0 management is not configured',
      );
    }
    final payload = await _request(
      'POST',
      issuer.resolve('oauth/token'),
      body: {
        'grant_type': 'client_credentials',
        'client_id': id,
        'client_secret': secret,
        'audience': issuer.resolve('api/v2/').toString(),
      },
    );
    final token = payload['access_token'] as String;
    final seconds = payload['expires_in'] as int;
    _managementToken = (
      token: token,
      expires: DateTime.now().add(Duration(seconds: max(0, seconds - 30))),
    );
    return token;
  }

  Future<Json> _request(
    String method,
    Uri uri, {
    Json? body,
    String? token,
    bool decode = true,
    bool allowMissing = false,
    bool missingIsNotFound = false,
  }) async {
    final result = await _requestJson(
      method,
      uri,
      body: body,
      token: token,
      decode: decode,
      allowMissing: allowMissing,
      missingIsNotFound: missingIsNotFound,
    );
    return result is Json ? result : {};
  }

  Future<Object?> _requestJson(
    String method,
    Uri uri, {
    Json? body,
    String? token,
    bool decode = true,
    bool allowMissing = false,
    bool missingIsNotFound = false,
  }) async {
    final abort = Completer<void>();
    final timeout = Timer(const Duration(seconds: 10), abort.complete);
    try {
      final request = http.AbortableRequest(
        method,
        uri,
        abortTrigger: abort.future,
      )..followRedirects = false;
      if (body != null) {
        request.headers['content-type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      if (token != null) request.headers['authorization'] = 'Bearer $token';
      final response = await _client
          .send(request)
          .then(http.Response.fromStream);
      if (token != null && response.statusCode == 401) {
        _managementToken = null;
      }
      if (allowMissing && response.statusCode == 404) return {};
      if (missingIsNotFound && response.statusCode == 404) {
        throw const GroveException('not_found', 'Auth0 account does not exist');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 409 &&
            (body?.containsKey('email') ?? false)) {
          throw const GroveException(
            'conflict',
            'Email address is already in use',
          );
        }
        String? detail;
        if (response.statusCode >= 400 &&
            response.statusCode < 500 &&
            response.body.isNotEmpty) {
          try {
            final parsed = jsonDecode(response.body);
            if (parsed is Json && parsed['message'] is String) {
              detail = (parsed['message'] as String).trim();
            }
          } catch (_) {}
        }
        throw _Auth0HttpError(response.statusCode, detail: detail);
      }
      return decode && response.body.isNotEmpty
          ? jsonDecode(response.body)
          : <String, dynamic>{};
    } on TimeoutException {
      throw const GroveException('unavailable', 'Auth0 did not respond');
    } on http.ClientException catch (error) {
      if (error.message.contains('aborted')) {
        throw const GroveException('unavailable', 'Auth0 did not respond');
      }
      throw const GroveException('unavailable', 'Auth0 is unavailable');
    } finally {
      timeout.cancel();
    }
  }
}

class _Auth0HttpError extends GroveException {
  _Auth0HttpError(this.statusCode, {String? detail})
    : super(
        statusCode == 400 ? 'invalid_request' : 'unavailable',
        detail != null && detail.isNotEmpty
            ? detail
            : 'Auth0 could not complete the account operation (HTTP $statusCode)',
      );

  final int statusCode;
}
