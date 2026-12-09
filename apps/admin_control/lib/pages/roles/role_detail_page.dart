import 'package:admin_control/pages/audit/audit_page.dart';
import 'package:admin_control/pages/roles/role_modals.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

class RoleDetailPage extends ConsumerWidget {
  const RoleDetailPage({super.key, required this.roleId});

  final String roleId;

  Future<void> _removeMember(
    BuildContext context,
    WidgetRef ref,
    GroveRole role,
    GroveUser user,
  ) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Remove Member',
      message:
          'Remove ${user.name ?? user.email ?? user.id} from "${role.name}"?',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Remove',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !context.mounted) return;

    final nextRoles =
        user.roles.map((r) => r.id).where((id) => id != role.id).toList()
          ..sort();
    try {
      await ref
          .read(rbacManagementServiceProvider)
          .updateUserRoles(userId: user.id, roles: nextRoles);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove member: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grove = ref.watch(bearingsGroveProvider);
    final permissions = permissionMetadataFor(grove.registry);
    final permissionMap = {for (final p in permissions) p.key: p};

    final rolesAsync = ref
        .watch(groveQueryProvider(grove.query<GroveRole>()))
        .whenData((result) => result.requireAvailable());
    final usersAsync = ref
        .watch(groveQueryProvider(grove.query<GroveUser>()))
        .whenData((result) => result.requireAvailable());

    final checker = ref.watch(permissionCheckerProvider);
    final connected =
        ref.watch(honeycombConnectionProvider).value ==
        GroveConnectionState.connected;

    return rolesAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Role')),
        body: const Center(child: BearingsSpinner()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Role')),
        body: BearingsStatusView(
          icon: LucideIcons.circleAlert,
          iconColor: Theme.of(context).colorScheme.error,
          title: 'Role unavailable',
          subtitle: groveLoadMessage(error, appName: 'Admin Control'),
        ),
      ),
      data: (rolesResult) {
        final role = rolesResult.items
            .where((item) => item.id == roleId)
            .firstOrNull;
        if (role == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Role')),
            body: const BearingsStatusView(
              icon: LucideIcons.shieldOff,
              title: 'Role not found',
              subtitle: 'This role may have been deleted.',
            ),
          );
        }

        final allUsers = usersAsync.value?.items ?? const <GroveUser>[];
        final members =
            allUsers
                .where((user) => user.roles.any((r) => r.id == role.id))
                .toList()
              ..sort(
                (a, b) => (a.name ?? a.email ?? a.id).toLowerCase().compareTo(
                  (b.name ?? b.email ?? b.id).toLowerCase(),
                ),
              );

        final canManageRoles =
            connected &&
            rolesResult.complete &&
            (checker?.hasPermission(PermissionKey.rolesManage) ?? false);
        final canManageUsers =
            connected &&
            rolesResult.complete &&
            usersAsync.value?.complete == true &&
            (checker?.hasPermission(PermissionKey.usersManage) ?? false) &&
            (checker?.hasAllPermissions(role.permissions) ?? false);

        // Group granted permissions by category
        final grantedByGroup = <String, List<PermissionMetadata>>{};
        for (final key in role.permissions) {
          final meta =
              permissionMap[key] ??
              PermissionMetadata(
                key: key,
                name: key,
                description: 'Custom or unrecognized permission.',
                group: 'Other',
              );
          (grantedByGroup[meta.group] ??= []).add(meta);
        }

        final theme = Theme.of(context);
        const tabPadding = EdgeInsets.fromLTRB(16, 16, 16, 32);

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: Text(role.name),
              bottom: const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelPadding: EdgeInsets.symmetric(horizontal: 12),
                tabs: [
                  Tab(text: 'Permissions'),
                  Tab(text: 'Members'),
                ],
              ),
              actions: [
                if (checker?.hasAllPermissions([
                      PermissionKey.auditRead,
                      PermissionKey.rolesRead,
                    ]) ==
                    true)
                  IconButton(
                    tooltip: 'View history',
                    icon: const Icon(LucideIcons.history),
                    onPressed: () => context.push(
                      auditHistoryLocation(groveRoleEntity.type, role.id),
                    ),
                  ),
              ],
            ),
            body: TabBarView(
              children: [
                BearingsCardList(
                  listKey: const PageStorageKey('role-permissions'),
                  padding: tabPadding,
                  spacing: 12,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Text(
                          'Permissions (${role.permissions.length})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (canManageRoles)
                          FilledButton.tonalIcon(
                            onPressed: () => showRoleEditorModal(
                              context: context,
                              ref: ref,
                              role: role,
                              permissions: permissions,
                              checker: checker,
                              assignedUsers: members.length,
                            ),
                            icon: const Icon(
                              LucideIcons.slidersHorizontal,
                              size: 16,
                            ),
                            label: const Text('Edit role'),
                          ),
                      ],
                    ),
                    if (role.permissions.isEmpty)
                      Card(
                        color: theme.colorScheme.surfaceContainer,
                        margin: EdgeInsets.zero,
                        elevation: 0,
                        child: const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'This role does not grant any permissions.',
                          ),
                        ),
                      )
                    else
                      for (final entry in grantedByGroup.entries)
                        BearingsSettingGroup(
                          title: entry.key,
                          children: [
                            for (final perm in entry.value)
                              ListTile(
                                leading: Icon(
                                  LucideIcons.check,
                                  size: 18,
                                  color: theme.colorScheme.primary,
                                ),
                                title: Text(perm.name),
                                subtitle: Text(perm.description),
                              ),
                          ],
                        ),
                  ],
                ),
                BearingsCardList(
                  listKey: const PageStorageKey('role-members'),
                  padding: tabPadding,
                  spacing: 12,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Text(
                          'Members (${members.length})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (canManageUsers)
                          FilledButton.tonalIcon(
                            onPressed: () => showManageRoleMembersModal(
                              context: context,
                              ref: ref,
                              role: role,
                              users: allUsers,
                              canManageUsers: canManageUsers,
                            ),
                            icon: const Icon(LucideIcons.userPlus, size: 16),
                            label: const Text('Manage members'),
                          ),
                      ],
                    ),
                    if (members.isEmpty)
                      Card(
                        color: theme.colorScheme.surfaceContainer,
                        margin: EdgeInsets.zero,
                        elevation: 0,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'No users currently have this role.',
                            style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    else
                      BearingsSettingGroup(
                        children: [
                          for (final user in members)
                            ListTile(
                              leading: CircleAvatar(
                                radius: 18,
                                backgroundImage:
                                    (user.avatarUrl ?? '').isNotEmpty
                                    ? NetworkImage(user.avatarUrl!)
                                    : null,
                                child: (user.avatarUrl ?? '').isEmpty
                                    ? const Icon(LucideIcons.user, size: 18)
                                    : null,
                              ),
                              title: Text(
                                user.name?.isNotEmpty == true
                                    ? user.name!
                                    : (user.email ?? user.id),
                              ),
                              subtitle: (user.email ?? '').isNotEmpty
                                  ? Text(user.email!)
                                  : null,
                              trailing: canManageUsers
                                  ? IconButton(
                                      tooltip: 'Remove from role',
                                      icon: const Icon(LucideIcons.userMinus),
                                      onPressed: () => _removeMember(
                                        context,
                                        ref,
                                        role,
                                        user,
                                      ),
                                    )
                                  : const Icon(
                                      LucideIcons.chevronRight,
                                      size: 18,
                                    ),
                              onTap: () => context.push(
                                '/users/${Uri.encodeComponent(user.id)}',
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
