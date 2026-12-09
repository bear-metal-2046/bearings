import 'package:grove/grove.dart';

import 'authorization/access.dart';
import 'authorization/role.dart';
import 'competition/competition_entities.dart';
import 'gamepack/gamepack_entities.dart';
import 'identity/user.dart';
import 'scouting/scout.dart';
import 'strategy/picklist.dart';

const competitionReadPermission = 'external.read';
const deviceProvisionPermission = 'device.provision';
const groveAuditReadPermission = 'audit.read';

Iterable<String> bearingsPermissions(EntityRegistry registry) sync* {
  yield competitionReadPermission;
  yield deviceProvisionPermission;
  yield groveAuditReadPermission;
  yield gamePackReadPermission;
  yield gamePackManagePermission;
  yield gamePackReportReadPermission;
  yield gamePackSubmitPermission;
  yield gamePackCorrectPermission;
  for (final descriptor in registry.descriptors) {
    if (descriptor.type == groveAccessEntity.type ||
        descriptor.type == gamePackEntity.type ||
        descriptor.type == gamePackFixtureEntity.type ||
        descriptor.type == eventGamePackEntity.type ||
        descriptor.type == gamePackReportEntity.type ||
        descriptor.serverManaged) {
      continue;
    }
    yield '${descriptor.type}.read';
    yield '${descriptor.type}.mutate';
  }
}

EntityRegistry bearingsEntityRegistry() {
  final registry = EntityRegistry()
    ..register(gamePackEntity)
    ..register(gamePackFixtureEntity)
    ..register(tbaMatchRevisionEntity)
    ..register(eventGamePackEntity)
    ..register(gamePackReportEntity)
    ..register(grovePicklistEntity)
    ..register(scoutEntity)
    ..register(groveUserEntity)
    ..register(groveRoleEntity)
    ..register(groveAccessEntity);
  registerCompetitionEntities(registry);
  return registry;
}
