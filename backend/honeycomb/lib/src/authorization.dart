import 'package:core/core.dart';
import 'package:grove/grove.dart';

import 'package:honeycomb/src/entity_store.dart';
import 'package:honeycomb/src/gamepack_mutations.dart';

class AuthenticatedActor {
  const AuthenticatedActor(this.id, {required this.expiresAt, this.clientId});
  final String id;
  final DateTime expiresAt;
  final String? clientId;
}

class EntityAuthorization {
  EntityAuthorization(this.store, {this.bootstrapSubject});
  final EntityStore store;

  /// Explicit Auth0 subject configured by the operator, never first-user-wins.
  final String? bootstrapSubject;
  Set<String> get capabilities => bearingsPermissions(store.registry).toSet();

  Set<String> permissions(AuthenticatedActor actor) {
    if (!actor.expiresAt.isAfter(DateTime.now())) {
      throw const GroveException('unauthenticated', 'Access token expired');
    }
    final userRecord = store.get('identity.user', actor.id);
    if (userRecord?.deleted ?? false) {
      throw const GroveException('unauthenticated', 'Account has been deleted');
    }
    if (bootstrapSubject != null && actor.id == bootstrapSubject) {
      return capabilities;
    }
    if (userRecord == null) return {};
    final user = GroveUser.fromJson(userRecord.data);
    final result = <String>{};
    for (final reference in user.roles) {
      final role = store.get('authorization.role', reference.id);
      if (role != null && !role.deleted) {
        result.addAll(GroveRole.fromJson(role.data).permissions);
      }
    }
    return result;
  }

  String _readCapability(String type) => switch (type) {
    'gamepack' || 'gamepack.assignment' => gamePackReadPermission,
    'gamepack.fixture' => gamePackManagePermission,
    'gamepack.report' => gamePackReportReadPermission,
    _ when store.registry.isServerManaged(type) => competitionReadPermission,
    _ => '$type.read',
  };

  /// Restricts the audit feed to human auditors and readable entity types.
  Json auditPage(AuthenticatedActor actor, Json filters) {
    final allowed = permissions(actor);
    if (actor.id.endsWith('@clients') ||
        !allowed.contains(groveAuditReadPermission)) {
      throw const GroveException('forbidden', 'Audit capability required');
    }
    return store.audit.page(filters, {
      for (final descriptor in store.registry.descriptors)
        if (descriptor.type != groveAccessEntity.type &&
            allowed.contains(_readCapability(descriptor.type)))
          descriptor.type,
    });
  }

  void read(AuthenticatedActor actor, QueryDescription query) {
    final allowed = permissions(actor);
    _requireLiveEntity(query.type);
    if (allowed.contains(_readCapability(query.type))) return;
    if (query.type == gamePackReportEntity.type &&
        allowed.contains(gamePackManagePermission) &&
        query.limit == 1 &&
        query.order.isEmpty &&
        query.filters.length == 1 &&
        query.filters.single.operator == FilterOperator.equal &&
        (query.filters.single.field == 'event' ||
            query.filters.single.field == 'gamePack')) {
      return;
    }
    if (query.type == gamePackReportEntity.type &&
        !actor.id.endsWith('@clients') &&
        allowed.contains(gamePackSubmitPermission) &&
        allowed.contains(gamePackReadPermission) &&
        query.filters.any(
          (f) =>
              f.field == 'author' &&
              f.operator == FilterOperator.equal &&
              f.value == actor.id,
        )) {
      return;
    }
    final idFilters = query.filters
        .where((f) => f.field == 'id' && f.operator == FilterOperator.equal)
        .toList();
    if (idFilters.length == 1) {
      final id = idFilters.single.value;
      if ((query.type == 'identity.user' ||
              query.type == 'authorization.access') &&
          id == actor.id) {
        return;
      }
      if (query.type == 'authorization.role') {
        final user = store.get('identity.user', actor.id);
        if (user != null &&
            !user.deleted &&
            GroveUser.fromJson(user.data).roles.any((r) => r.id == id)) {
          return;
        }
      }
    }
    throw const GroveException('forbidden', 'Entity read capability required');
  }

  QuerySnapshot query(AuthenticatedActor actor, QueryDescription query) {
    read(actor, query);
    if (query.type != 'authorization.access') return store.query(query);
    return schemaQuery(store.registry, query, [
      EntityRecord(
        type: query.type,
        id: actor.id,
        version: 1,
        data: GroveAccess(actor.id, permissions(actor)).toJson(),
      ),
    ], store.revision);
  }

  bool _isOwnReportCorrection(
    AuthenticatedActor actor,
    Json data,
    String parentId,
  ) {
    if (actor.id.endsWith('@clients')) return false;
    final parent = store.get(gamePackReportEntity.type, parentId);
    return parent != null &&
        !parent.deleted &&
        parent.data['author'] == actor.id &&
        parent.data['scout'] == data['scout'] &&
        parent.data['retracted'] != true &&
        data['retracted'] != true;
  }

  bool _isPitReportCorrection(String parentId, Json data) {
    final parent = store.get(gamePackReportEntity.type, parentId);
    if (parent == null ||
        parent.deleted ||
        parent.data['retracted'] == true ||
        data['retracted'] == true) {
      return false;
    }
    final formId = parent.data['form'];
    final gamePackId = parent.data['gamePack'];
    if (formId is! String ||
        gamePackId is! String ||
        data['form'] != formId ||
        data['gamePack'] != gamePackId) {
      return false;
    }
    final gamePackRecord = store.get(gamePackEntity.type, gamePackId);
    if (gamePackRecord == null || gamePackRecord.deleted) return false;
    try {
      final pack = gamePackEntity.read(gamePackRecord);
      return pack.definition.formById(formId).kind == GamePackFormKind.pit;
    } on FormatException {
      return false;
    }
  }

  void mutate(AuthenticatedActor actor, EntityMutation mutation) {
    final allowed = permissions(actor);
    _requireLiveEntity(mutation.type);
    if (mutation.kind == MutationKind.create && mutation.data == null) {
      throw ArgumentError('Create mutations require data');
    }
    if (mutation.type == gamePackEntity.type ||
        mutation.type == gamePackFixtureEntity.type ||
        mutation.type == eventGamePackEntity.type) {
      if (!allowed.contains(gamePackManagePermission)) {
        throw const GroveException(
          'forbidden',
          'GamePack manage permission required',
        );
      }
      if (mutation.kind != MutationKind.create) {
        read(
          actor,
          QueryDescription(
            type: mutation.type,
            filters: [
              QueryFilter('id', FilterOperator.equal, mutation.id),
            ],
          ),
        );
      }
      return;
    }
    if (mutation.type == gamePackReportEntity.type) {
      authorizeGamePackReportMutation(mutation);
      final data = mutation.data!;
      final parentId = data['supersedes'];
      final isCorrection = parentId is String;
      final canCorrect =
          allowed.contains(gamePackCorrectPermission) &&
          allowed.contains(gamePackReportReadPermission);
      final canSubmit = allowed.contains(gamePackSubmitPermission);
      final canSubmitOwnCorrection =
          isCorrection &&
          canSubmit &&
          _isOwnReportCorrection(actor, data, parentId);
      final canSubmitPitCorrection =
          isCorrection && canSubmit && _isPitReportCorrection(parentId, data);
      if (!allowed.contains(gamePackReadPermission) ||
          (isCorrection
              ? !canCorrect &&
                    !canSubmitOwnCorrection &&
                    !canSubmitPitCorrection
              : !canSubmit)) {
        throw const GroveException(
          'forbidden',
          'GamePack report permission required',
        );
      }
      return;
    }
    if (store.registry.isServerManaged(mutation.type)) {
      throw const GroveException(
        'forbidden',
        'Server-managed entities are read-only',
      );
    }
    if (mutation.type == groveUserEntity.type &&
        (mutation.changes.any(
              (change) =>
                  const {'email', 'emailVerified'}.contains(change.path.first),
            ) ||
            mutation.data?['email'] != null ||
            mutation.data?['emailVerified'] != null)) {
      throw const GroveException(
        'forbidden',
        'Email updates require the identity service',
      );
    }
    final selfProfileEdit =
        !actor.id.endsWith('@clients') &&
        mutation.type == 'identity.user' &&
        mutation.id == actor.id &&
        mutation.kind == MutationKind.update &&
        mutation.changes.isNotEmpty &&
        mutation.changes.every(
          (c) =>
              c.path.length == 1 &&
              const {'name', 'avatarUrl'}.contains(c.path.first),
        );
    if (selfProfileEdit) {
      final updated = applyChanges(
        _liveData(store.get(mutation.type, mutation.id)),
        mutation.changes,
      );
      _validateUserProfile(updated, changes: mutation.changes);
      return;
    }
    if (!allowed.contains('${mutation.type}.mutate')) {
      throw const GroveException(
        'forbidden',
        'Entity mutate capability required',
      );
    }
    if (mutation.kind != MutationKind.create) {
      // Update/delete receipts contain the affected row. A mutate grant alone
      // cannot be used to obtain records the actor cannot read.
      read(
        actor,
        QueryDescription(
          type: mutation.type,
          filters: [QueryFilter('id', FilterOperator.equal, mutation.id)],
        ),
      );
    }
    if (mutation.type == 'strategy.picklist' &&
        mutation.kind == MutationKind.update) {
      final previous = _liveData(store.get(mutation.type, mutation.id));
      final history = previous['teamChanges'] as Map;
      for (final change in mutation.changes) {
        if (change.path.first != 'teamChanges') continue;
        if (change.path.length != 2 ||
            change.remove ||
            (history.containsKey(change.path.last) &&
                history[change.path.last] != change.value)) {
          throw ArgumentError('Picklist operations are immutable');
        }
      }
    }
    if (mutation.type == 'authorization.role' &&
        mutation.kind != MutationKind.delete) {
      final current = store.get(mutation.type, mutation.id);
      final data = mutation.kind == MutationKind.create
          ? mutation.data!
          : applyChanges(_liveData(current), mutation.changes);
      final role = GroveRole.fromJson(data);
      final old = current == null
          ? <String>{}
          : GroveRole.fromJson(current.data).permissions.toSet();
      // Editing an existing more privileged role is also a delegation of its
      // permissions. Require authority over both removed and retained grants.
      if (!allowed.containsAll({...role.permissions, ...old}) ||
          !capabilities.containsAll(role.permissions)) {
        throw const GroveException(
          'forbidden',
          'Cannot delegate permissions you do not hold',
        );
      }
    }
    if (mutation.type == 'authorization.role' &&
        mutation.kind == MutationKind.delete) {
      final current = store.get(mutation.type, mutation.id);
      if (current != null &&
          !allowed.containsAll(GroveRole.fromJson(current.data).permissions)) {
        throw const GroveException(
          'forbidden',
          'Cannot remove a more privileged role',
        );
      }
    }
    if (mutation.type == 'identity.user') {
      if (mutation.kind == MutationKind.delete) {
        throw const GroveException(
          'forbidden',
          'Account deletion requires the identity service',
        );
      }
      final current = store.get(mutation.type, mutation.id);
      final data = mutation.kind == MutationKind.create
          ? mutation.data!
          : applyChanges(_liveData(current), mutation.changes);
      _validateUserProfile(data, changes: mutation.changes);
      final user = GroveUser.fromJson(data);
      if (bootstrapSubject != null &&
          mutation.id == bootstrapSubject &&
          !allowed.containsAll(capabilities)) {
        throw const GroveException(
          'forbidden',
          'Cannot edit a more privileged user',
        );
      }
      final old = current == null
          ? <EntityRef<GroveRole>>[]
          : GroveUser.fromJson(current.data).roles;
      for (final ref in old) {
        final role = store.get('authorization.role', ref.id);
        if (role != null &&
            !role.deleted &&
            !allowed.containsAll(GroveRole.fromJson(role.data).permissions)) {
          throw const GroveException(
            'forbidden',
            'Cannot edit a more privileged user',
          );
        }
      }
      for (final ref in user.roles) {
        final role = store.get('authorization.role', ref.id);
        if (role == null ||
            role.deleted ||
            !allowed.containsAll(GroveRole.fromJson(role.data).permissions)) {
          throw const GroveException(
            'forbidden',
            'Cannot assign a missing or more privileged role',
          );
        }
      }
    }
  }

  /// Authorizes admin operations against another user's Auth0 account.
  void authorizeUserAdmin(
    AuthenticatedActor actor, {
    String? targetUserId,
    Iterable<String> roles = const [],
    bool requireMutate = true,
  }) {
    if (actor.id.endsWith('@clients')) {
      throw const GroveException('forbidden', 'A user account is required');
    }
    final allowed = permissions(actor);
    if (!allowed.contains('identity.user.read') ||
        (requireMutate && !allowed.contains('identity.user.mutate'))) {
      throw const GroveException(
        'forbidden',
        'User management capability required',
      );
    }
    if (targetUserId != null) {
      if (targetUserId.isEmpty ||
          targetUserId.length > 256 ||
          targetUserId.endsWith('@clients')) {
        throw ArgumentError('Invalid target user ID');
      }
      final current = store.get('identity.user', targetUserId);
      if (current == null || current.deleted) {
        throw const GroveException('not_found', 'User does not exist');
      }
      if (requireMutate) {
        if (bootstrapSubject != null &&
            targetUserId == bootstrapSubject &&
            !allowed.containsAll(capabilities)) {
          throw const GroveException(
            'forbidden',
            'Cannot edit a more privileged user',
          );
        }
        final existingRoles = GroveUser.fromJson(current.data).roles;
        for (final ref in existingRoles) {
          final role = store.get('authorization.role', ref.id);
          if (role != null &&
              !role.deleted &&
              !allowed.containsAll(GroveRole.fromJson(role.data).permissions)) {
            throw const GroveException(
              'forbidden',
              'Cannot edit a more privileged user',
            );
          }
        }
      }
    }
    for (final roleId in roles) {
      final role = store.get('authorization.role', roleId);
      if (role == null ||
          role.deleted ||
          !allowed.containsAll(GroveRole.fromJson(role.data).permissions)) {
        throw const GroveException(
          'forbidden',
          'Cannot assign a missing or more privileged role',
        );
      }
    }
  }

  void _validateUserProfile(Json data, {List<FieldChange> changes = const []}) {
    final touchedFields = changes.map((c) => c.path.first).toSet();
    final nameChanged = touchedFields.contains('name');
    final avatarChanged = touchedFields.contains('avatarUrl');
    if (nameChanged || data['name'] != null) {
      final name = data['name'];
      if (name != null && (name is! String || name.trim().isEmpty)) {
        throw ArgumentError('Enter a display name');
      }
      if (nameChanged && (name is! String || name.trim().isEmpty)) {
        throw ArgumentError('Enter a display name');
      }
    }
    if (avatarChanged || data['avatarUrl'] != null) {
      final avatarUrl = data['avatarUrl'];
      if (avatarUrl != null) {
        if (avatarUrl is! String) {
          throw ArgumentError('Profile photo URL must use HTTPS');
        }
        final uri = Uri.tryParse(avatarUrl);
        if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
          throw ArgumentError('Profile photo URL must use HTTPS');
        }
      }
    }
  }

  Json _liveData(EntityRecord? record) {
    if (record == null || record.deleted) {
      throw const GroveException('not_found', 'Entity does not exist');
    }
    return record.data;
  }

  void _requireLiveEntity(String type) {
    if (type == 'scouting.report') {
      throw const GroveException(
        'unsupported_schema',
        'Legacy scouting reports are retired. Use the event GamePack.',
      );
    }
  }
}
