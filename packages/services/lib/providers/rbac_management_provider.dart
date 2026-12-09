import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:riverpod/riverpod.dart';
import 'package:services/providers/grove_provider.dart';

class Auth0UserIdentity {
  const Auth0UserIdentity({
    required this.provider,
    required this.connection,
    required this.isSocial,
  });

  final String provider;
  final String connection;
  final bool isSocial;

  factory Auth0UserIdentity.fromJson(Json json) => Auth0UserIdentity(
    provider: json['provider'] as String? ?? 'unknown',
    connection: json['connection'] as String? ?? '',
    isSocial: json['isSocial'] == true,
  );
}

class Auth0UserDetails {
  const Auth0UserDetails({
    required this.userId,
    required this.blocked,
    required this.emailVerified,
    this.createdAt,
    this.updatedAt,
    this.lastLogin,
    this.loginsCount,
    this.identities = const [],
  });

  final String userId;
  final bool blocked;
  final bool emailVerified;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastLogin;
  final int? loginsCount;
  final List<Auth0UserIdentity> identities;

  bool get isDatabaseAccount =>
      identities.any((item) => item.provider == 'auth0' && !item.isSocial);

  factory Auth0UserDetails.fromJson(Json json) {
    DateTime? parseDate(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    return Auth0UserDetails(
      userId: json['userId'] as String? ?? '',
      blocked: json['blocked'] == true,
      emailVerified: json['emailVerified'] == true,
      createdAt: parseDate(json['createdAt']),
      updatedAt: parseDate(json['updatedAt']),
      lastLogin: parseDate(json['lastLogin']),
      loginsCount: json['loginsCount'] as int?,
      identities: (json['identities'] as List? ?? const [])
          .whereType<Json>()
          .map(Auth0UserIdentity.fromJson)
          .toList(),
    );
  }
}

class Auth0LoginEvent {
  const Auth0LoginEvent({
    required this.type,
    required this.success,
    this.date,
    this.description,
    this.client,
    this.ip,
    this.userAgent,
  });

  final String type;
  final bool success;
  final DateTime? date;
  final String? description;
  final String? client;
  final String? ip;
  final String? userAgent;

  factory Auth0LoginEvent.fromJson(Json json) => Auth0LoginEvent(
    type: json['type'] as String? ?? '',
    success: json['success'] == true,
    date: json['date'] is String
        ? DateTime.tryParse(json['date'] as String)
        : null,
    description: json['description'] as String?,
    client: json['client'] as String?,
    ip: json['ip'] as String?,
    userAgent: json['userAgent'] as String?,
  );
}

class Auth0UserDevice {
  const Auth0UserDevice({
    required this.credentialIds,
    required this.client,
    required this.device,
    required this.tokenCount,
  });

  final List<String> credentialIds;
  final String client;
  final String device;
  final int tokenCount;

  factory Auth0UserDevice.fromJson(Json json) => Auth0UserDevice(
    credentialIds: (json['credentialIds'] as List? ?? const [])
        .whereType<String>()
        .toList(),
    client: json['client'] as String? ?? 'Auth0',
    device: json['device'] as String? ?? 'Unknown device',
    tokenCount: json['tokenCount'] as int? ?? 1,
  );
}

class Auth0UserDevicesSnapshot {
  const Auth0UserDevicesSnapshot({
    required this.userId,
    required this.supported,
    this.error,
    this.devices = const [],
  });

  final String userId;
  final bool supported;
  final String? error;
  final List<Auth0UserDevice> devices;

  factory Auth0UserDevicesSnapshot.fromJson(Json json) =>
      Auth0UserDevicesSnapshot(
        userId: json['userId'] as String? ?? '',
        supported: json['supported'] == true,
        error: json['error'] as String?,
        devices: (json['devices'] as List? ?? const [])
            .whereType<Json>()
            .map(Auth0UserDevice.fromJson)
            .toList(),
      );
}

class RbacManagementService {
  const RbacManagementService(this.grove, this.actions);
  final Grove grove;
  final WebSocketGroveTransport? actions;

  WebSocketGroveTransport _requireActions() {
    final transport = actions;
    if (transport == null) {
      throw const GroveException(
        'unavailable',
        'Server actions are unavailable',
      );
    }
    return transport;
  }

  Future<GroveRole> createRole({
    required String id,
    required String name,
    String? description,
    required List<String> permissions,
  }) => grove.create(
    GroveRole(
      id: id,
      name: name,
      description: description,
      permissions: permissions,
    ),
  );

  Future<GroveRole> updateRole({
    required String id,
    String? name,
    String? description,
    List<String>? permissions,
    GroveRole? basedOn,
  }) => grove.update<GroveRole>(
    id,
    (role) => role.copyWith(
      name: name,
      description: description,
      permissions: permissions,
    ),
    basedOn: basedOn,
  );

  Future<void> deleteRole(String id) => grove.delete<GroveRole>(id);

  Future<void> updateUserRoles({
    required String userId,
    String? name,
    List<String>? roles,
  }) async {
    await grove.update<GroveUser>(
      userId,
      (user) => user.copyWith(
        name: name,
        roles: roles?.map(EntityRef<GroveRole>.new).toList(),
      ),
    );
  }

  Future<Auth0UserDetails> getUserDetails(String userId) async {
    final result = await _requireActions().account('adminGetUserDetails', {
      'userId': userId,
    });
    return Auth0UserDetails.fromJson(result);
  }

  Future<void> refreshUser(String userId) async {
    await _requireActions().account('adminRefreshUser', {'userId': userId});
  }

  Future<({String userId, bool passwordResetSent})> createUser({
    required String name,
    required String email,
    String? password,
    String? connection,
    bool emailVerified = false,
    bool? verifyEmail,
    bool? sendPasswordReset,
    List<String> roles = const [],
  }) async {
    final result = await _requireActions().account('adminCreateUser', {
      'name': name.trim(),
      'email': email.trim(),
      if (password != null && password.isNotEmpty) 'password': password,
      if (connection != null && connection.trim().isNotEmpty)
        'connection': connection.trim(),
      'emailVerified': emailVerified,
      'verifyEmail': ?verifyEmail,
      'sendPasswordReset': ?sendPasswordReset,
      'roles': roles,
    });
    return (
      userId: result['userId'] as String? ?? '',
      passwordResetSent: result['passwordResetSent'] == true,
    );
  }

  Future<void> updateUser({
    required String userId,
    String? name,
    String? email,
    bool? emailVerified,
    bool? verifyEmail,
    bool? blocked,
    List<String>? roles,
  }) async {
    await _requireActions().account('adminUpdateUser', {
      'userId': userId,
      if (name != null) 'name': name.trim(),
      if (email != null) 'email': email.trim(),
      'emailVerified': ?emailVerified,
      'verifyEmail': ?verifyEmail,
      'blocked': ?blocked,
      'roles': ?roles,
    });
  }

  Future<void> resetUserPassword(String userId) async {
    await _requireActions().account('adminResetPassword', {'userId': userId});
  }

  Future<void> deleteUser(String userId) async {
    await _requireActions().account('adminDeleteUser', {'userId': userId});
  }

  Future<List<Auth0LoginEvent>> getUserLogins(String userId) async {
    final result = await _requireActions().account('adminGetUserLogins', {
      'userId': userId,
    });
    return (result['logins'] as List? ?? const [])
        .whereType<Json>()
        .map(Auth0LoginEvent.fromJson)
        .toList();
  }

  Future<Auth0UserDevicesSnapshot> getUserDevices(String userId) async {
    final result = await _requireActions().account('adminGetUserDevices', {
      'userId': userId,
    });
    return Auth0UserDevicesSnapshot.fromJson(result);
  }

  Future<void> revokeDeviceCredentials({
    required String userId,
    required List<String> credentialIds,
    String? device,
    String? client,
    bool all = false,
  }) async {
    await _requireActions().account('adminRevokeDeviceCredentials', {
      'userId': userId,
      'credentialIds': credentialIds,
      'device': ?device,
      'client': ?client,
      if (all) 'all': true,
    });
  }
}

final rbacManagementServiceProvider = Provider<RbacManagementService>((ref) {
  final grove = ref.watch(bearingsGroveProvider);
  final transport = grove.transport;
  return RbacManagementService(
    grove,
    transport is WebSocketGroveTransport ? transport : null,
  );
});
