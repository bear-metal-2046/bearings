import 'dart:math';

import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

bool _isValidEmail(String value) =>
    value.isNotEmpty &&
    value.length <= 254 &&
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);

bool _canDelegateRole(GroveRole role, PermissionChecker? checker) =>
    checker?.hasAllPermissions(role.permissions) ?? false;

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

String _generatePassword() {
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
    for (var i = 0; i < 14; i++) all[rng.nextInt(all.length)],
  ]..shuffle(rng);
  return chars.join();
}

Future<void> showCreateUserModal({
  required BuildContext context,
  required WidgetRef ref,
  required List<GroveRole> roles,
  required PermissionChecker? checker,
}) async {
  final nameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final selectedRoles = <String>{};
  var sendSetupEmail = true;
  var emailVerified = false;
  var obscurePassword = true;
  var saving = false;

  await BearingsModal.show<void>(
    context,
    useRootNavigator: true,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final name = nameController.text.trim();
          final email = emailController.text.trim();
          final password = passwordController.text;

          final nameValid = name.isNotEmpty;
          final emailValid = _isValidEmail(email);
          final passwordValid = sendSetupEmail || password.length >= 8;
          final canSave = !saving && nameValid && emailValid && passwordValid;

          Future<void> handleCreate() async {
            if (!canSave) return;
            setDialogState(() => saving = true);
            final messenger = ScaffoldMessenger.of(context);
            try {
              final result = await ref
                  .read(rbacManagementServiceProvider)
                  .createUser(
                    name: name,
                    email: email,
                    password: sendSetupEmail ? null : password,
                    emailVerified: sendSetupEmail ? false : emailVerified,
                    verifyEmail: sendSetupEmail ? true : !emailVerified,
                    sendPasswordReset: sendSetupEmail,
                    roles: selectedRoles.toList()..sort(),
                  );
              if (!context.mounted) return;
              if (dialogContext.mounted) {
                BearingsModal.complete<void>(dialogContext);
              }
              final message = sendSetupEmail
                  ? result.passwordResetSent
                        ? 'Created $name and sent password setup email.'
                        : 'Created $name (could not send setup email automatically).'
                  : 'Created $name.';
              messenger.showSnackBar(SnackBar(content: Text(message)));
            } catch (error) {
              if (!context.mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text('Failed to create user: $error')),
              );
            } finally {
              if (dialogContext.mounted) {
                setDialogState(() => saving = false);
              }
            }
          }

          return BearingsModal(
            title: 'Create User',
            size: BearingsModalSize.tall,
            canDismiss: !saving,
            actions: const [],
            primaryAction: BearingsModalPrimaryAction(
              label: 'Create User',
              icon: LucideIcons.userPlus,
              enabled: canSave,
              loading: saving,
              onPressed: handleCreate,
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  enabled: !saving,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    hintText: 'First and last name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailController,
                  enabled: !saving,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Email',
                    hintText: 'user@example.com',
                    errorText: email.isNotEmpty && !emailValid
                        ? 'Enter a valid email address'
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Credentials',
                  style: Theme.of(dialogContext).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Send password setup email'),
                  subtitle: const Text(
                    'Generates a random password and emails the user a reset link.',
                  ),
                  value: sendSetupEmail,
                  onChanged: saving
                      ? null
                      : (value) => setDialogState(() => sendSetupEmail = value),
                ),
                if (!sendSetupEmail) ...[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: passwordController,
                          enabled: !saving,
                          obscureText: obscurePassword,
                          onChanged: (_) => setDialogState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Initial password',
                            helperText: 'At least 8 characters',
                            errorText:
                                password.isNotEmpty && password.length < 8
                                ? 'Password must be at least 8 characters'
                                : null,
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                obscurePassword
                                    ? LucideIcons.eye
                                    : LucideIcons.eyeOff,
                              ),
                              onPressed: () => setDialogState(
                                () => obscurePassword = !obscurePassword,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: IconButton.outlined(
                          tooltip: 'Generate strong password',
                          icon: const Icon(LucideIcons.dices),
                          onPressed: saving
                              ? null
                              : () => setDialogState(() {
                                  passwordController.text = _generatePassword();
                                  obscurePassword = false;
                                }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mark email as verified'),
                    subtitle: const Text(
                      'Skip sending an Auth0 verification email.',
                    ),
                    value: emailVerified,
                    onChanged: saving
                        ? null
                        : (value) =>
                              setDialogState(() => emailVerified = value),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Initial Roles',
                  style: Theme.of(dialogContext).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (roles.isEmpty)
                  Text(
                    'No roles defined yet.',
                    style: TextStyle(
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
                  )
                else
                  for (final role in roles)
                    _RoleCheckboxTile(
                      role: role,
                      selected: selectedRoles.contains(role.id),
                      canDelegate: _canDelegateRole(role, checker),
                      enabled: !saving,
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked) {
                            selectedRoles.add(role.id);
                          } else {
                            selectedRoles.remove(role.id);
                          }
                        });
                      },
                    ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// Edits only the user's Auth0 profile fields (name, email, email verification).
Future<bool> showEditUserProfileModal({
  required BuildContext context,
  required WidgetRef ref,
  required GroveUser user,
  bool? initialEmailVerified,
}) async {
  final initialName = user.name ?? '';
  final initialEmail = user.email ?? '';
  final initialVerified = initialEmailVerified ?? user.emailVerified;

  final nameController = TextEditingController(text: initialName);
  final emailController = TextEditingController(text: initialEmail);
  var emailVerifiedDraft = initialVerified;
  var sendVerificationOnEmailChange = true;
  var saving = false;

  final updated = await BearingsModal.show<bool>(
    context,
    useRootNavigator: true,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final currentName = nameController.text.trim();
          final currentEmail = emailController.text.trim();

          final nameChanged = currentName != initialName;
          final emailChanged = currentEmail != initialEmail;
          final verifiedChanged =
              !emailChanged &&
              initialVerified != null &&
              emailVerifiedDraft != initialVerified;

          final nameValid = !nameChanged || currentName.isNotEmpty;
          final emailValid = !emailChanged || _isValidEmail(currentEmail);
          final hasChanges = nameChanged || emailChanged || verifiedChanged;
          final canSave = !saving && hasChanges && nameValid && emailValid;

          Future<void> handleSave() async {
            if (!canSave) return;
            setDialogState(() => saving = true);
            final messenger = ScaffoldMessenger.of(context);
            try {
              final service = ref.read(rbacManagementServiceProvider);
              if (emailChanged || verifiedChanged) {
                await service.updateUser(
                  userId: user.id,
                  name: nameChanged ? currentName : null,
                  email: emailChanged ? currentEmail : null,
                  emailVerified: emailChanged
                      ? !sendVerificationOnEmailChange
                      : emailVerifiedDraft,
                  verifyEmail: emailChanged
                      ? sendVerificationOnEmailChange
                      : null,
                );
              } else {
                await service.updateUserRoles(
                  userId: user.id,
                  name: currentName,
                );
              }
              if (!context.mounted) return;
              if (dialogContext.mounted) {
                BearingsModal.complete<bool>(dialogContext, true);
              }
              messenger.showSnackBar(
                const SnackBar(content: Text('Profile updated')),
              );
            } catch (error) {
              if (!context.mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text('Failed to update profile: $error')),
              );
            } finally {
              if (dialogContext.mounted) {
                setDialogState(() => saving = false);
              }
            }
          }

          return BearingsModal(
            title: 'Edit Profile',
            canDismiss: !saving,
            actions: const [],
            primaryAction: BearingsModalPrimaryAction(
              label: 'Save',
              icon: LucideIcons.check,
              enabled: canSave,
              loading: saving,
              onPressed: handleSave,
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  enabled: !saving,
                  autofocus: true,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Name',
                    errorText: !nameValid ? 'Enter a display name' : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailController,
                  enabled: !saving,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Email',
                    errorText: !emailValid
                        ? 'Enter a valid email address'
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (emailChanged) ...[
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Send email verification'),
                    subtitle: const Text(
                      'Require the user to verify the new email address.',
                    ),
                    value: sendVerificationOnEmailChange,
                    onChanged: saving
                        ? null
                        : (checked) => setDialogState(
                            () =>
                                sendVerificationOnEmailChange = checked ?? true,
                          ),
                  ),
                ] else if (emailVerifiedDraft != null) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Email verified'),
                    subtitle: const Text(
                      'Manually override Auth0 email verification status.',
                    ),
                    value: emailVerifiedDraft!,
                    onChanged: saving
                        ? null
                        : (value) =>
                              setDialogState(() => emailVerifiedDraft = value),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
  return updated == true;
}

/// Edits only the user's role assignments.
Future<void> showEditUserRolesModal({
  required BuildContext context,
  required WidgetRef ref,
  required GroveUser user,
  required List<GroveRole> roles,
  required PermissionChecker? checker,
}) async {
  final initialRoles = user.roles.map((r) => r.id).toSet();
  final selectedRoles = <String>{...initialRoles};
  var saving = false;

  await BearingsModal.show<void>(
    context,
    useRootNavigator: true,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final hasChanges = !_sameSet(selectedRoles, initialRoles);
          final canSave = !saving && hasChanges;

          Future<void> handleSave() async {
            if (!canSave) return;
            setDialogState(() => saving = true);
            final messenger = ScaffoldMessenger.of(context);
            try {
              await ref
                  .read(rbacManagementServiceProvider)
                  .updateUserRoles(
                    userId: user.id,
                    roles: selectedRoles.toList()..sort(),
                  );
              if (!context.mounted) return;
              if (dialogContext.mounted) {
                BearingsModal.complete<void>(dialogContext);
              }
              messenger.showSnackBar(
                const SnackBar(content: Text('Roles updated')),
              );
            } catch (error) {
              if (!context.mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text('Failed to update roles: $error')),
              );
            } finally {
              if (dialogContext.mounted) {
                setDialogState(() => saving = false);
              }
            }
          }

          return BearingsModal(
            title: 'Edit Roles',
            size: BearingsModalSize.tall,
            canDismiss: !saving,
            actions: const [],
            primaryAction: BearingsModalPrimaryAction(
              label: 'Save',
              icon: LucideIcons.check,
              enabled: canSave,
              loading: saving,
              onPressed: handleSave,
            ),
            content: roles.isEmpty
                ? Text(
                    'No roles available.',
                    style: TextStyle(
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final role in roles)
                        _RoleCheckboxTile(
                          role: role,
                          selected: selectedRoles.contains(role.id),
                          canDelegate: _canDelegateRole(role, checker),
                          enabled: !saving,
                          onChanged: (checked) {
                            setDialogState(() {
                              if (checked) {
                                selectedRoles.add(role.id);
                              } else {
                                selectedRoles.remove(role.id);
                              }
                            });
                          },
                        ),
                    ],
                  ),
          );
        },
      );
    },
  );
}

class _RoleCheckboxTile extends StatelessWidget {
  const _RoleCheckboxTile({
    required this.role,
    required this.selected,
    required this.canDelegate,
    required this.enabled,
    required this.onChanged,
  });

  final GroveRole role;
  final bool selected;
  final bool canDelegate;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[
      if ((role.description ?? '').isNotEmpty) role.description!,
      '${role.permissions.length} ${role.permissions.length == 1 ? 'permission' : 'permissions'}',
      if (!canDelegate) 'Requires higher permissions to assign',
    ];
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: selected,
      title: Row(
        spacing: 6,
        children: [
          Flexible(child: Text(role.name)),
          if (!canDelegate)
            Icon(
              LucideIcons.lock,
              size: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
        ],
      ),
      subtitle: Text(subtitleParts.join(' · ')),
      onChanged: enabled && canDelegate
          ? (checked) => onChanged(checked == true)
          : null,
    );
  }
}
