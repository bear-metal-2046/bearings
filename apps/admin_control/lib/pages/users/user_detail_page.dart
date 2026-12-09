import 'dart:async';

import 'package:admin_control/pages/audit/audit_page.dart';
import 'package:admin_control/pages/users/user_modals.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:grove/grove.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

class UserDetailPage extends ConsumerStatefulWidget {
  const UserDetailPage({super.key, required this.userId});

  final String userId;

  @override
  ConsumerState<UserDetailPage> createState() => _UserDetailPageState();
}

class _UserDetailPageState extends ConsumerState<UserDetailPage> {
  Auth0UserDetails? _auth0Details;
  Object? _detailsError;
  bool _loadingDetails = true;
  Auth0UserDevicesSnapshot? _devices;
  Object? _devicesError;
  bool _loadingDevices = true;
  List<Auth0LoginEvent>? _logins;
  Object? _loginsError;
  bool _loadingLogins = true;
  bool _showAllLogins = false;
  bool _busyAccessAction = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadAuth0Details();
      _loadDevices();
      _loadLogins();
    });
  }

  Future<void> _loadDevices() async {
    if (!mounted) return;
    setState(() {
      _loadingDevices = true;
      _devicesError = null;
    });
    try {
      final snapshot = await ref
          .read(rbacManagementServiceProvider)
          .getUserDevices(widget.userId);
      if (!mounted) return;
      setState(() {
        _devices = snapshot;
        _loadingDevices = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _devicesError = error;
        _loadingDevices = false;
      });
    }
  }

  Future<void> _loadLogins() async {
    if (!mounted) return;
    setState(() {
      _loadingLogins = true;
      _loginsError = null;
    });
    try {
      final logins = await ref
          .read(rbacManagementServiceProvider)
          .getUserLogins(widget.userId);
      if (!mounted) return;
      setState(() {
        _logins = logins;
        _loadingLogins = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loginsError = error;
        _loadingLogins = false;
      });
    }
  }

  Future<void> _loadAuth0Details({bool forceRefresh = false}) async {
    if (!mounted) return;
    setState(() {
      _loadingDetails = true;
      _detailsError = null;
    });
    try {
      final service = ref.read(rbacManagementServiceProvider);
      if (forceRefresh) {
        await service.refreshUser(widget.userId);
      }
      final details = await service.getUserDetails(widget.userId);
      if (forceRefresh) {
        unawaited(_loadDevices());
        unawaited(_loadLogins());
      }
      if (!mounted) return;
      setState(() {
        _auth0Details = details;
        _loadingDetails = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _detailsError = error;
        _loadingDetails = false;
      });
    }
  }

  Future<void> _removeSingleRole(GroveUser user, GroveRole role) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Remove Role',
      message:
          'Remove "${role.name}" from ${user.name ?? user.email ?? user.id}?',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Remove',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    final nextRoles =
        user.roles.map((r) => r.id).where((id) => id != role.id).toList()
          ..sort();
    try {
      await ref
          .read(rbacManagementServiceProvider)
          .updateUserRoles(userId: user.id, roles: nextRoles);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove role: $error')),
        );
      }
    }
  }

  Future<void> _removeAllRoles(GroveUser user) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Remove All Roles',
      message:
          'Remove all assigned roles from ${user.name ?? user.email ?? user.id}? '
          'They will lose all Bearings permissions until reassigned.',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Remove All Roles',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccessAction = true);
    try {
      await ref
          .read(rbacManagementServiceProvider)
          .updateUserRoles(userId: user.id, roles: const []);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Removed all roles from user.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove roles: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyAccessAction = false);
    }
  }

  Future<void> _toggleBlocked(GroveUser user, bool block) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: block ? 'Block Auth0 Account' : 'Unblock Auth0 Account',
      message: block
          ? 'Block ${user.name ?? user.email ?? user.id} in Auth0? They will not be able to sign in.'
          : 'Unblock ${user.name ?? user.email ?? user.id} in Auth0 so they can sign in again?',
      actions: [
        const BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: block ? 'Block' : 'Unblock',
          result: true,
          role: block
              ? BearingsAlertActionRole.destructive
              : BearingsAlertActionRole.primary,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccessAction = true);
    try {
      await ref
          .read(rbacManagementServiceProvider)
          .updateUser(userId: user.id, blocked: block);
      await _loadAuth0Details();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(block ? 'Account blocked.' : 'Account unblocked.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update block status: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyAccessAction = false);
    }
  }

  Future<void> _revokeDevice(GroveUser user, Auth0UserDevice device) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Unlink device',
      message:
          'Revoke ${device.tokenCount == 1 ? 'the refresh token' : 'all ${device.tokenCount} refresh tokens'} '
          'for ${device.client} on ${device.device}? '
          '${user.name ?? user.email ?? user.id} will need to sign in again on that device.',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Revoke',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccessAction = true);
    try {
      await ref
          .read(rbacManagementServiceProvider)
          .revokeDeviceCredentials(
            userId: user.id,
            credentialIds: device.credentialIds,
            device: device.device,
            client: device.client,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unlinked ${device.client} on ${device.device}.'),
        ),
      );
      await _loadDevices();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to unlink device: $error')),
      );
    } finally {
      if (mounted) setState(() => _busyAccessAction = false);
    }
  }

  Future<void> _revokeAllDevices(GroveUser user, bool isSelf) async {
    final ids = [
      for (final device in _devices?.devices ?? const <Auth0UserDevice>[])
        ...device.credentialIds,
    ];
    if (ids.isEmpty) return;

    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Sign out everywhere',
      message: isSelf
          ? 'This will revoke all ${ids.length} of your refresh tokens across every device.'
          : 'Revoke all ${ids.length} refresh tokens for ${user.name ?? user.email ?? user.id}? '
                'They will need to sign in again on every device.',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Sign out everywhere',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccessAction = true);
    try {
      await ref
          .read(rbacManagementServiceProvider)
          .revokeDeviceCredentials(
            userId: user.id,
            credentialIds: ids,
            all: true,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Unlinked all devices.')));
      await _loadDevices();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to unlink devices: $error')),
      );
    } finally {
      if (mounted) setState(() => _busyAccessAction = false);
    }
  }

  Future<void> _deleteUser(GroveUser user) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Delete Auth0 User',
      message:
          'Permanently delete ${user.name ?? user.email ?? user.id} from Auth0 and Bearings? '
          'This action cannot be undone.',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Delete User',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccessAction = true);
    try {
      await ref.read(rbacManagementServiceProvider).deleteUser(user.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Deleted ${user.name ?? user.email ?? user.id}'),
          ),
        );
        context.pop();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete user: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyAccessAction = false);
    }
  }

  Future<void> _sendPasswordReset(GroveUser user) async {
    final confirmed = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Send Password Reset',
      message:
          'Send a password reset email to ${user.email ?? user.name ?? user.id}?',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Send',
          result: true,
          role: BearingsAlertActionRole.primary,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccessAction = true);
    try {
      await ref.read(rbacManagementServiceProvider).resetUserPassword(user.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password reset email sent.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send reset email: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyAccessAction = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
    final currentSubject = ref.watch(groveSubjectProvider).value;
    final connected =
        ref.watch(honeycombConnectionProvider).value ==
        GroveConnectionState.connected;

    return usersAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('User')),
        body: const Center(child: BearingsSpinner()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('User')),
        body: BearingsStatusView(
          icon: LucideIcons.circleAlert,
          iconColor: Theme.of(context).colorScheme.error,
          title: 'User unavailable',
          subtitle: groveLoadMessage(error, appName: 'Admin Control'),
        ),
      ),
      data: (usersResult) {
        final user = usersResult.items
            .where((item) => item.id == widget.userId)
            .firstOrNull;
        if (user == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('User')),
            body: const BearingsStatusView(
              icon: LucideIcons.userX,
              title: 'User not found',
              subtitle: 'This user may have been deleted.',
            ),
          );
        }

        final isSelf = currentSubject == user.id;
        final allRoles = [
          ...(rolesAsync.value?.items ?? const <GroveRole>[]),
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final roleMap = {for (final r in allRoles) r.id: r};

        final assignedRoles = [
          for (final ref in user.roles) ?roleMap[ref.id],
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

        // Map each effective permission -> list of roles that grant it!
        final permissionSources = <String, List<GroveRole>>{};
        for (final role in assignedRoles) {
          for (final permKey in role.permissions) {
            (permissionSources[permKey] ??= []).add(role);
          }
        }

        // Group combined permissions by category in registry display order.
        final groupedPermissions =
            <String, List<(PermissionMetadata, List<GroveRole>)>>{};
        for (final meta in permissions) {
          final sources = permissionSources[meta.key];
          if (sources != null) {
            (groupedPermissions[meta.group] ??= []).add((meta, sources));
          }
        }
        for (final entry in permissionSources.entries) {
          if (!permissionMap.containsKey(entry.key)) {
            (groupedPermissions['Other'] ??= []).add((
              PermissionMetadata(
                key: entry.key,
                name: entry.key,
                description: 'Unrecognized permission key.',
                group: 'Other',
              ),
              entry.value,
            ));
          }
        }

        final canManageUsers =
            connected &&
            usersResult.complete &&
            rolesAsync.value?.complete == true &&
            (checker?.hasPermission(PermissionKey.usersManage) ?? false);

        final dateFormat = DateFormat.yMMMd().add_jm();

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                user.name?.isNotEmpty == true
                    ? user.name!
                    : (user.email ?? user.id),
              ),
              bottom: const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelPadding: EdgeInsets.symmetric(horizontal: 12),
                tabs: [
                  Tab(text: 'Overview'),
                  Tab(text: 'Access'),
                  Tab(text: 'Devices & sign-ins'),
                ],
              ),
              actions: [
                if (checker?.hasAllPermissions([
                      PermissionKey.auditRead,
                      PermissionKey.usersRead,
                    ]) ==
                    true)
                  IconButton(
                    tooltip: 'View history',
                    icon: const Icon(LucideIcons.history),
                    onPressed: () => context.push(
                      auditHistoryLocation(groveUserEntity.type, user.id),
                    ),
                  ),
                IconButton(
                  tooltip: 'Refresh from Auth0',
                  icon: const Icon(LucideIcons.refreshCw),
                  onPressed: _loadingDetails
                      ? null
                      : () => _loadAuth0Details(forceRefresh: true),
                ),
              ],
            ),
            body: TabBarView(
              children: [
                _buildOverview(
                  context,
                  user: user,
                  dateFormat: dateFormat,
                  canManageUsers: canManageUsers,
                  hasAssignedRoles: assignedRoles.isNotEmpty,
                  isSelf: isSelf,
                ),
                _buildAccess(
                  context,
                  user: user,
                  allRoles: allRoles,
                  assignedRoles: assignedRoles,
                  groupedPermissions: groupedPermissions,
                  permissionCount: permissionSources.length,
                  canManageUsers: canManageUsers,
                  checker: checker,
                ),
                BearingsCardList(
                  listKey: const PageStorageKey('user-devices-and-sign-ins'),
                  padding: _tabPadding,
                  spacing: 24,
                  children: [
                    _DevicesSection(
                      loading: _loadingDevices,
                      error: _devicesError,
                      snapshot: _devices,
                      busy: _busyAccessAction,
                      canManageUsers: canManageUsers,
                      onRetry: _loadDevices,
                      onRevokeDevice: (device) => _revokeDevice(user, device),
                      onRevokeAll: () => _revokeAllDevices(user, isSelf),
                    ),
                    _LoginsSection(
                      loading: _loadingLogins,
                      error: _loginsError,
                      logins: _logins,
                      showAllLogins: _showAllLogins,
                      dateFormat: dateFormat,
                      onRetry: _loadLogins,
                      onToggleShowAllLogins: () =>
                          setState(() => _showAllLogins = !_showAllLogins),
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

  static const _tabPadding = EdgeInsets.fromLTRB(16, 16, 16, 32);

  Widget _buildOverview(
    BuildContext context, {
    required GroveUser user,
    required DateFormat dateFormat,
    required bool canManageUsers,
    required bool hasAssignedRoles,
    required bool isSelf,
  }) {
    final theme = Theme.of(context);
    return BearingsCardList(
      listKey: const PageStorageKey('user-overview'),
      padding: _tabPadding,
      spacing: 12,
      children: [
        Card(
          color: theme.colorScheme.surfaceContainer,
          margin: EdgeInsets.zero,
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundImage: (user.avatarUrl ?? '').isNotEmpty
                          ? NetworkImage(user.avatarUrl!)
                          : null,
                      child: (user.avatarUrl ?? '').isEmpty
                          ? const Icon(LucideIcons.user, size: 26)
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name?.isNotEmpty == true
                                ? user.name!
                                : 'Unnamed User',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if ((user.email ?? '').isNotEmpty)
                            SelectableText(
                              user.email!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          SelectableText(
                            user.id,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (canManageUsers)
                      IconButton(
                        tooltip: 'Edit profile',
                        icon: const Icon(LucideIcons.pencil),
                        onPressed: () async {
                          final updated = await showEditUserProfileModal(
                            context: context,
                            ref: ref,
                            user: user,
                            initialEmailVerified: _auth0Details?.emailVerified,
                          );
                          if (updated && mounted) {
                            await _loadAuth0Details();
                          }
                        },
                      ),
                  ],
                ),
                if (_loadingDetails)
                  const Row(
                    spacing: 10,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: BearingsSpinner(strokeWidth: 2),
                      ),
                      Text('Loading Auth0 status…'),
                    ],
                  )
                else if (_detailsError != null)
                  Text(
                    'Auth0 status unavailable: $_detailsError',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else if (_auth0Details != null) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _UserStatusPill(
                        icon: _auth0Details!.blocked
                            ? LucideIcons.ban
                            : LucideIcons.circleCheck,
                        label: _auth0Details!.blocked
                            ? 'Blocked in Auth0'
                            : 'Active',
                        color: _auth0Details!.blocked
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                      _UserStatusPill(
                        icon: _auth0Details!.emailVerified
                            ? LucideIcons.mailCheck
                            : LucideIcons.mailWarning,
                        label: _auth0Details!.emailVerified
                            ? 'Email verified'
                            : 'Email unverified',
                        color: _auth0Details!.emailVerified
                            ? theme.colorScheme.primary
                            : theme.colorScheme.tertiary,
                      ),
                      for (final identity in _auth0Details!.identities)
                        _UserStatusPill(
                          icon: identity.isSocial
                              ? LucideIcons.globe
                              : LucideIcons.keyRound,
                          label: identity.connection.isNotEmpty
                              ? identity.connection
                              : identity.provider,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                  if (_auth0Details!.lastLogin != null ||
                      _auth0Details!.createdAt != null)
                    Text(
                      [
                        if (_auth0Details!.lastLogin != null)
                          'Last login: ${dateFormat.format(_auth0Details!.lastLogin!.toLocal())}',
                        if (_auth0Details!.loginsCount != null)
                          '${_auth0Details!.loginsCount} logins',
                        if (_auth0Details!.createdAt != null)
                          'Created: ${dateFormat.format(_auth0Details!.createdAt!.toLocal())}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (canManageUsers)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: BearingsSettingGroup(
              title: 'Account actions',
              children: [
                ListTile(
                  leading: const Icon(LucideIcons.rotateCcwKey),
                  title: const Text('Send password reset email'),
                  subtitle: const Text(
                    'Email an Auth0 password reset link to this user.',
                  ),
                  enabled:
                      !_busyAccessAction &&
                      (_auth0Details == null ||
                          _auth0Details!.isDatabaseAccount),
                  onTap: () => _sendPasswordReset(user),
                ),
                ListTile(
                  leading: const Icon(LucideIcons.shieldOff),
                  title: const Text('Remove all roles'),
                  subtitle: const Text(
                    'Revoke all Bearings permissions while keeping the Auth0 account.',
                  ),
                  enabled: !_busyAccessAction && hasAssignedRoles,
                  onTap: () => _removeAllRoles(user),
                ),
                if (_auth0Details != null)
                  ListTile(
                    leading: Icon(
                      _auth0Details!.blocked
                          ? LucideIcons.circleCheck
                          : LucideIcons.ban,
                      color: _auth0Details!.blocked
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                    title: Text(
                      _auth0Details!.blocked
                          ? 'Unblock Auth0 account'
                          : 'Block Auth0 account',
                      style: TextStyle(
                        color: _auth0Details!.blocked
                            ? null
                            : theme.colorScheme.error,
                      ),
                    ),
                    subtitle: Text(
                      _auth0Details!.blocked
                          ? 'Allow this user to sign in again.'
                          : 'Prevent this user from signing in via Auth0.',
                    ),
                    enabled: !_busyAccessAction && !isSelf,
                    onTap: () => _toggleBlocked(user, !_auth0Details!.blocked),
                  ),
                ListTile(
                  leading: Icon(
                    LucideIcons.trash2,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    'Delete Auth0 account',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  subtitle: Text(
                    isSelf
                        ? 'Use Account Settings to delete your own account.'
                        : 'Permanently delete this user from Auth0 and Bearings.',
                  ),
                  enabled: !_busyAccessAction && !isSelf,
                  onTap: () => _deleteUser(user),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAccess(
    BuildContext context, {
    required GroveUser user,
    required List<GroveRole> allRoles,
    required List<GroveRole> assignedRoles,
    required Map<String, List<(PermissionMetadata, List<GroveRole>)>>
    groupedPermissions,
    required int permissionCount,
    required bool canManageUsers,
    required PermissionChecker? checker,
  }) {
    final theme = Theme.of(context);
    return BearingsCardList(
      listKey: const PageStorageKey('user-access'),
      padding: _tabPadding,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Assigned Roles (${assignedRoles.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (canManageUsers)
                FilledButton.tonalIcon(
                  onPressed: () => showEditUserRolesModal(
                    context: context,
                    ref: ref,
                    user: user,
                    roles: allRoles,
                    checker: checker,
                  ),
                  icon: const Icon(LucideIcons.shieldPlus, size: 16),
                  label: const Text('Edit Roles'),
                ),
            ],
          ),
        ),
        if (assignedRoles.isEmpty)
          Card(
            color: theme.colorScheme.surfaceContainer,
            margin: EdgeInsets.zero,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No roles assigned. This user currently has no Bearings permissions.',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else
          BearingsSettingGroup(
            children: [
              for (final role in assignedRoles)
                ListTile(
                  leading: Icon(
                    LucideIcons.shield,
                    color: theme.colorScheme.primary,
                  ),
                  title: Text(role.name),
                  subtitle: Text(
                    [
                      if ((role.description ?? '').isNotEmpty)
                        role.description!,
                      '${role.permissions.length} ${role.permissions.length == 1 ? 'permission' : 'permissions'}',
                    ].join(' · '),
                  ),
                  trailing:
                      canManageUsers &&
                          (checker?.hasAllPermissions(role.permissions) ??
                              false)
                      ? IconButton(
                          tooltip: 'Remove role',
                          icon: const Icon(LucideIcons.x),
                          onPressed: () => _removeSingleRole(user, role),
                        )
                      : const Icon(LucideIcons.chevronRight, size: 18),
                  onTap: () =>
                      context.push('/roles/${Uri.encodeComponent(role.id)}'),
                ),
            ],
          ),

        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                'Combined Permissions ($permissionCount)',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Effective access across all assigned roles, showing which roles grant each permission.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (groupedPermissions.isEmpty)
          Card(
            color: theme.colorScheme.surfaceContainer,
            margin: EdgeInsets.zero,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No effective permissions.',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else
          for (final entry in groupedPermissions.entries)
            BearingsSettingGroup(
              title: entry.key,
              children: [
                for (final (perm, grantingRoles) in entry.value)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.check,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                perm.name,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 24),
                          child: Text(
                            perm.description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 24, top: 2),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Granted by:',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              for (final role in grantingRoles)
                                ActionChip(
                                  label: Text(
                                    role.name,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  padding: EdgeInsets.zero,
                                  labelPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: -4,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onPressed: () => context.push(
                                    '/roles/${Uri.encodeComponent(role.id)}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      ],
    );
  }
}

class _UserStatusPill extends StatelessWidget {
  const _UserStatusPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(icon, size: 13, color: color),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DevicesSection extends StatelessWidget {
  const _DevicesSection({
    required this.loading,
    required this.error,
    required this.snapshot,
    required this.busy,
    required this.canManageUsers,
    required this.onRetry,
    required this.onRevokeDevice,
    required this.onRevokeAll,
  });

  final bool loading;
  final Object? error;
  final Auth0UserDevicesSnapshot? snapshot;
  final bool busy;
  final bool canManageUsers;
  final VoidCallback onRetry;
  final ValueChanged<Auth0UserDevice> onRevokeDevice;
  final VoidCallback onRevokeAll;

  static IconData _iconFor(String device) {
    final lower = device.toLowerCase();
    if (lower.contains('iphone') ||
        lower.contains('android') ||
        lower.contains('mobile')) {
      return LucideIcons.smartphone;
    }
    if (lower.contains('ipad') || lower.contains('tablet')) {
      return LucideIcons.tablet;
    }
    if (lower.contains('mac') ||
        lower.contains('windows') ||
        lower.contains('linux')) {
      return LucideIcons.laptop;
    }
    return LucideIcons.globe;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (loading && snapshot == null) {
      return Card(
        color: colors.surfaceContainer,
        margin: EdgeInsets.zero,
        elevation: 0,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            spacing: 12,
            children: [
              SizedBox(width: 18, height: 18, child: BearingsSpinner()),
              Text('Loading authorized devices…'),
            ],
          ),
        ),
      );
    }
    if (error != null && snapshot == null) {
      return Card(
        color: colors.surfaceContainer,
        margin: EdgeInsets.zero,
        elevation: 0,
        child: ListTile(
          leading: Icon(LucideIcons.circleAlert, color: colors.error),
          title: const Text('Could not load devices'),
          subtitle: Text(groveLoadMessage(error!, appName: 'Admin Control')),
          trailing: TextButton(onPressed: onRetry, child: const Text('Retry')),
        ),
      );
    }
    final data = snapshot;
    if (data == null) return const SizedBox.shrink();

    final devices = data.devices;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'Authorized Devices (${devices.length})',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (canManageUsers && data.supported && devices.isNotEmpty)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: colors.error),
                onPressed: busy ? null : onRevokeAll,
                icon: const Icon(LucideIcons.logOut, size: 16),
                label: const Text('Sign out everywhere'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (!data.supported)
          Card(
            color: colors.surfaceContainer,
            margin: EdgeInsets.zero,
            elevation: 0,
            child: ListTile(
              leading: const Icon(LucideIcons.info),
              title: const Text('Device management unavailable'),
              subtitle: Text(
                (data.error?.isNotEmpty ?? false) ? data.error! : 'Grant read:device_credentials and delete:device_credentials to Honeycomb M2M.',
              ),
              trailing: TextButton(
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ),
          )
        else if (devices.isEmpty)
          Card(
            color: colors.surfaceContainer,
            margin: EdgeInsets.zero,
            elevation: 0,
            child: const ListTile(
              leading: Icon(LucideIcons.shieldCheck),
              title: Text('No authorized devices'),
              subtitle: Text('This user has no active refresh tokens.'),
            ),
          )
        else
          BearingsSettingGroup(
            children: [
              for (final device in devices)
                ListTile(
                  leading: Icon(_iconFor(device.device)),
                  title: Text('${device.client} · ${device.device}'),
                  subtitle: Text(
                    '${device.tokenCount} '
                    '${device.tokenCount == 1 ? 'refresh token' : 'refresh tokens'}',
                  ),
                  trailing: canManageUsers
                      ? TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: colors.error,
                          ),
                          onPressed: busy ? null : () => onRevokeDevice(device),
                          child: const Text('Revoke'),
                        )
                      : null,
                ),
            ],
          ),
      ],
    );
  }
}

class _LoginsSection extends StatelessWidget {
  const _LoginsSection({
    required this.loading,
    required this.error,
    required this.logins,
    required this.showAllLogins,
    required this.dateFormat,
    required this.onRetry,
    required this.onToggleShowAllLogins,
  });

  final bool loading;
  final Object? error;
  final List<Auth0LoginEvent>? logins;
  final bool showAllLogins;
  final DateFormat dateFormat;
  final VoidCallback onRetry;
  final VoidCallback onToggleShowAllLogins;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (loading && logins == null) {
      return Card(
        color: colors.surfaceContainer,
        margin: EdgeInsets.zero,
        elevation: 0,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            spacing: 12,
            children: [
              SizedBox(width: 18, height: 18, child: BearingsSpinner()),
              Text('Loading recent logins…'),
            ],
          ),
        ),
      );
    }
    if (error != null && logins == null) {
      return Card(
        color: colors.surfaceContainer,
        margin: EdgeInsets.zero,
        elevation: 0,
        child: ListTile(
          leading: Icon(LucideIcons.circleAlert, color: colors.error),
          title: const Text('Could not load recent logins'),
          subtitle: Text(groveLoadMessage(error!, appName: 'Admin Control')),
          trailing: TextButton(onPressed: onRetry, child: const Text('Retry')),
        ),
      );
    }
    final items = logins;
    if (items == null) return const SizedBox.shrink();
    final visibleLogins = showAllLogins ? items : items.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'Recent Logins',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (items.length > 5)
              TextButton(
                onPressed: onToggleShowAllLogins,
                child: Text(
                  showAllLogins ? 'Show fewer' : 'Show all (${items.length})',
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Card(
            color: colors.surfaceContainer,
            margin: EdgeInsets.zero,
            elevation: 0,
            child: const ListTile(
              leading: Icon(LucideIcons.history),
              title: Text('No recent login events'),
            ),
          )
        else
          BearingsSettingGroup(
            children: [
              for (final login in visibleLogins)
                ListTile(
                  leading: Icon(
                    login.success ? LucideIcons.logIn : LucideIcons.shieldAlert,
                    color: login.success ? colors.primary : colors.error,
                  ),
                  title: Text(_loginTitle(login)),
                  subtitle: Text(
                    [
                      if (login.date != null)
                        dateFormat.format(login.date!.toLocal()),
                      if (login.userAgent != null)
                        _describeDevice(login.userAgent),
                      if (login.ip != null) login.ip!,
                    ].join(' · '),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

String _loginTitle(Auth0LoginEvent login) {
  final client = login.client;
  if (login.type == 'slo') {
    return client == null ? 'Signed out' : 'Signed out of $client';
  }
  if (login.success) {
    return client == null ? 'Signed in' : 'Signed in to $client';
  }
  final detail = login.description?.trim();
  final base = client == null ? 'Failed sign-in' : 'Failed sign-in to $client';
  return detail != null && detail.isNotEmpty ? '$base · $detail' : base;
}

String _describeDevice(String? userAgent) {
  if (userAgent == null || userAgent.trim().isEmpty) return 'Unknown device';
  final ua = userAgent.toLowerCase();
  final os = ua.contains('iphone')
      ? 'iPhone'
      : ua.contains('ipad')
      ? 'iPad'
      : ua.contains('android')
      ? 'Android'
      : ua.contains('mac os x') || ua.contains('macintosh')
      ? 'macOS'
      : ua.contains('windows')
      ? 'Windows'
      : ua.contains('linux') || ua.contains('x11')
      ? 'Linux'
      : null;
  final browser = ua.contains('edg/')
      ? 'Edge'
      : ua.contains('firefox/')
      ? 'Firefox'
      : ua.contains('chrome/') || ua.contains('crios/')
      ? 'Chrome'
      : ua.contains('safari/') && !ua.contains('chrome/')
      ? 'Safari'
      : null;
  if (browser != null && os != null) return '$browser ($os)';
  return os ?? browser ?? 'Device';
}
