import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

enum _RoleEditorAction { duplicate }

String _slugifyRoleId(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

Future<void> showRoleEditorModal({
  required BuildContext context,
  required WidgetRef ref,
  required List<PermissionMetadata> permissions,
  required PermissionChecker? checker,
  GroveRole? role,
  bool duplicate = false,
  int assignedUsers = 0,
}) async {
  final isEdit = role != null && !duplicate;
  final initialId = duplicate ? '${role?.id ?? ''}_copy' : (role?.id ?? '');
  final initialName = duplicate
      ? '${role?.name ?? ''} Copy'
      : (role?.name ?? '');
  final initialDescription = role?.description ?? '';
  final initialPermissions = <String>{...?role?.permissions};

  final idController = TextEditingController(text: initialId);
  final nameController = TextEditingController(text: initialName);
  final descriptionController = TextEditingController(text: initialDescription);
  final selectedPermissions = <String>{...initialPermissions};
  var idManuallyEdited = isEdit || duplicate;
  var saving = false;
  var deleting = false;

  Future<bool> deleteRole(GroveRole target) async {
    if (assignedUsers > 0) {
      await BearingsAlertDialog.show<void>(
        context: context,
        title: 'Cannot delete role',
        message:
            'This role is assigned to $assignedUsers ${assignedUsers == 1 ? 'user' : 'users'}. '
            'Reassign them before deleting.',
        actions: const [
          BearingsAlertAction(
            label: 'OK',
            role: BearingsAlertActionRole.primary,
          ),
        ],
      );
      return false;
    }

    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Delete Role',
      message: 'Delete "${target.name}"? This cannot be undone.',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Delete',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !context.mounted) return false;

    try {
      await ref.read(rbacManagementServiceProvider).deleteRole(target.id);
      return true;
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete role: $error')),
        );
      }
      return false;
    }
  }

  final groups = permissions.map((p) => p.group).toSet().toList();

  final action = await BearingsModal.show<_RoleEditorAction>(
    context,
    useRootNavigator: true,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final busy = saving || deleting;
          final currentId = idController.text.trim();
          final currentName = nameController.text.trim();
          final currentDescription = descriptionController.text.trim();

          final hasChanges =
              currentId != initialId ||
              currentName != initialName ||
              currentDescription != initialDescription ||
              !_sameSet(selectedPermissions, initialPermissions);

          final canSave =
              !busy &&
              hasChanges &&
              currentId.isNotEmpty &&
              currentName.isNotEmpty &&
              selectedPermissions.isNotEmpty;

          final titleText = isEdit
              ? 'Edit Role'
              : duplicate
              ? 'Duplicate Role'
              : 'Create Role';

          Future<void> handleSave() async {
            if (!canSave) return;
            setDialogState(() => saving = true);
            final messenger = ScaffoldMessenger.of(context);
            final permissionList = selectedPermissions.toList()..sort();
            try {
              final service = ref.read(rbacManagementServiceProvider);
              if (isEdit) {
                await service.updateRole(
                  id: currentId,
                  name: currentName,
                  description: currentDescription,
                  permissions: permissionList,
                  basedOn: role,
                );
              } else {
                await service.createRole(
                  id: currentId,
                  name: currentName,
                  description: currentDescription.isEmpty
                      ? null
                      : currentDescription,
                  permissions: permissionList,
                );
              }
              if (!context.mounted) return;
              if (dialogContext.mounted) {
                BearingsModal.complete<_RoleEditorAction>(dialogContext);
              }
            } catch (error) {
              if (!context.mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text('Failed to save role: $error')),
              );
            } finally {
              if (dialogContext.mounted) {
                setDialogState(() => saving = false);
              }
            }
          }

          final theme = Theme.of(dialogContext);

          return BearingsModal(
            title: titleText,
            size: BearingsModalSize.tall,
            canDismiss: !busy,
            actions: [
              if (isEdit) ...[
                BearingsModalAction(
                  label: 'Duplicate role',
                  icon: LucideIcons.copy,
                  enabled: !busy,
                  onPressed: () => BearingsModal.complete(
                    dialogContext,
                    _RoleEditorAction.duplicate,
                  ),
                ),
                BearingsModalAction(
                  label: assignedUsers == 0
                      ? 'Delete role'
                      : 'Delete ($assignedUsers assigned)',
                  icon: LucideIcons.trash2,
                  enabled: !busy && assignedUsers == 0,
                  onPressed: () async {
                    if (busy) return;
                    setDialogState(() => deleting = true);
                    try {
                      final deleted = await deleteRole(role);
                      if (deleted && dialogContext.mounted) {
                        BearingsModal.complete<_RoleEditorAction>(
                          dialogContext,
                        );
                      }
                    } finally {
                      if (dialogContext.mounted) {
                        setDialogState(() => deleting = false);
                      }
                    }
                  },
                ),
              ],
            ],
            primaryAction: BearingsModalPrimaryAction(
              label: 'Save',
              icon: LucideIcons.check,
              enabled: canSave,
              loading: saving,
              onPressed: handleSave,
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  enabled: !busy,
                  autofocus: !isEdit,
                  onChanged: (value) {
                    setDialogState(() {
                      if (!idManuallyEdited) {
                        idController.text = _slugifyRoleId(value);
                      }
                    });
                  },
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'e.g. Strategy Lead',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: idController,
                  enabled: !isEdit && !busy,
                  onChanged: (_) {
                    idManuallyEdited = true;
                    setDialogState(() {});
                  },
                  decoration: const InputDecoration(
                    labelText: 'Role ID',
                    hintText: 'e.g. strategy_lead',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  enabled: !busy,
                  maxLines: 2,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text('Permissions', style: theme.textTheme.titleMedium),
                    Text(
                      '${selectedPermissions.length} selected',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final group in groups) ...[
                  Builder(
                    builder: (context) {
                      final groupPerms = permissions
                          .where((p) => p.group == group)
                          .toList();
                      final delegableInGroup = groupPerms
                          .where((p) => checker?.hasPermission(p.key) ?? false)
                          .toList();
                      final allDelegableSelected =
                          delegableInGroup.isNotEmpty &&
                          delegableInGroup.every(
                            (p) => selectedPermissions.contains(p.key),
                          );
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(group, style: theme.textTheme.titleSmall),
                            if (delegableInGroup.isNotEmpty)
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => setDialogState(() {
                                        if (allDelegableSelected) {
                                          for (final p in delegableInGroup) {
                                            selectedPermissions.remove(p.key);
                                          }
                                        } else {
                                          for (final p in delegableInGroup) {
                                            selectedPermissions.add(p.key);
                                          }
                                        }
                                      }),
                                child: Text(
                                  allDelegableSelected ? 'Clear' : 'Select all',
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  for (final permission in permissions.where(
                    (p) => p.group == group,
                  ))
                    Builder(
                      builder: (context) {
                        final canDelegate =
                            checker?.hasPermission(permission.key) ?? false;
                        return CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: selectedPermissions.contains(permission.key),
                          title: Row(
                            spacing: 6,
                            children: [
                              Flexible(child: Text(permission.name)),
                              if (!canDelegate)
                                Icon(
                                  LucideIcons.lock,
                                  size: 14,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                            ],
                          ),
                          subtitle: Text(permission.description),
                          onChanged: !busy && canDelegate
                              ? (checked) => setDialogState(() {
                                  if (checked == true) {
                                    selectedPermissions.add(permission.key);
                                  } else {
                                    selectedPermissions.remove(permission.key);
                                  }
                                })
                              : null,
                        );
                      },
                    ),
                ],
              ],
            ),
          );
        },
      );
    },
  );

  if (action == _RoleEditorAction.duplicate && context.mounted) {
    await showRoleEditorModal(
      context: context,
      ref: ref,
      role: role,
      permissions: permissions,
      checker: checker,
      duplicate: true,
    );
  }
}

Future<void> showManageRoleMembersModal({
  required BuildContext context,
  required WidgetRef ref,
  required GroveRole role,
  required List<GroveUser> users,
  required bool canManageUsers,
}) async {
  final initialMemberIds = {
    for (final user in users)
      if (user.roles.any((r) => r.id == role.id)) user.id,
  };
  final selectedMemberIds = <String>{...initialMemberIds};
  final searchController = TextEditingController();
  var searchQuery = '';
  var saving = false;

  await BearingsModal.show<void>(
    context,
    useRootNavigator: true,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final hasChanges = !_sameSet(selectedMemberIds, initialMemberIds);
          final filteredUsers = users.where((user) {
            if (searchQuery.isEmpty) return true;
            final text = '${user.name ?? ''} ${user.email ?? ''} ${user.id}'
                .toLowerCase();
            return text.contains(searchQuery);
          }).toList();

          Future<void> handleSave() async {
            if (saving || !hasChanges) return;
            setDialogState(() => saving = true);
            final messenger = ScaffoldMessenger.of(context);
            final service = ref.read(rbacManagementServiceProvider);
            final toAdd = selectedMemberIds.difference(initialMemberIds);
            final toRemove = initialMemberIds.difference(selectedMemberIds);
            final userMap = {for (final u in users) u.id: u};
            var failures = 0;

            for (final userId in [...toAdd, ...toRemove]) {
              final user = userMap[userId];
              if (user == null) continue;
              final nextRoles = user.roles.map((r) => r.id).toSet();
              if (toAdd.contains(userId)) {
                nextRoles.add(role.id);
              } else {
                nextRoles.remove(role.id);
              }
              try {
                await service.updateUserRoles(
                  userId: userId,
                  roles: nextRoles.toList()..sort(),
                );
              } catch (_) {
                failures++;
              }
            }

            if (!context.mounted) return;
            if (dialogContext.mounted) {
              BearingsModal.complete<void>(dialogContext);
            }
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  failures == 0
                      ? 'Updated members for ${role.name}.'
                      : 'Updated members with $failures failure${failures == 1 ? '' : 's'}.',
                ),
              ),
            );
          }

          return BearingsModal(
            title: '${role.name} Members',
            size: BearingsModalSize.tall,
            canDismiss: !saving,
            actions: const [],
            primaryAction: canManageUsers
                ? BearingsModalPrimaryAction(
                    label: 'Save',
                    icon: LucideIcons.check,
                    enabled: !saving && hasChanges,
                    loading: saving,
                    onPressed: handleSave,
                  )
                : null,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: searchController,
                  enabled: !saving,
                  onChanged: (value) => setDialogState(
                    () => searchQuery = value.trim().toLowerCase(),
                  ),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(LucideIcons.search),
                    hintText: 'Filter users…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${selectedMemberIds.length} of ${users.length} assigned',
                  style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                    color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                if (filteredUsers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('No matching users')),
                  )
                else
                  for (final user in filteredUsers)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: selectedMemberIds.contains(user.id),
                      secondary: CircleAvatar(
                        radius: 16,
                        backgroundImage: (user.avatarUrl ?? '').isNotEmpty
                            ? NetworkImage(user.avatarUrl!)
                            : null,
                        child: (user.avatarUrl ?? '').isEmpty
                            ? const Icon(LucideIcons.user, size: 16)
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
                      onChanged: canManageUsers && !saving
                          ? (checked) => setDialogState(() {
                              if (checked == true) {
                                selectedMemberIds.add(user.id);
                              } else {
                                selectedMemberIds.remove(user.id);
                              }
                            })
                          : null,
                    ),
              ],
            ),
          );
        },
      );
    },
  );
}
