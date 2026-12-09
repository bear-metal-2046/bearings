import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

enum AdminDestination { roles, users, audit }

class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.child});

  final Widget child;

  AdminDestination _selectedFor(String location) {
    if (location == '/audit') return AdminDestination.audit;
    if (location.startsWith('/users')) return AdminDestination.users;
    return AdminDestination.roles;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accessAsync = ref.watch(groveAccessProvider);
    final checker = ref.watch(permissionCheckerProvider);

    final location = GoRouterState.of(context).uri.path;
    final wantsAudit = location == '/audit';
    final canAudit = checker?.hasPermission(PermissionKey.auditRead) == true;
    final canOpenUsersAndRoles = checker?.canOpenUsersAndRoles == true;

    if (wantsAudit && checker == null && accessAsync.isLoading) {
      return const Scaffold(body: Center(child: BearingsSpinner()));
    }

    if ((wantsAudit && !canAudit) ||
        (accessAsync.asData?.value?.complete == true &&
            !canOpenUsersAndRoles &&
            !canAudit)) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Admin Control'),
          actions: [
            const ServerConnectionButton(),
            IconButton(
              tooltip: 'Settings',
              icon: const ProfilePicture(size: 14),
              onPressed: () => context.push('/settings'),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                BearingsStatusView(
                  icon: LucideIcons.shieldOff,
                  iconColor: Theme.of(context).colorScheme.error,
                  title: wantsAudit
                      ? 'Audit access required'
                      : 'Admin access required',
                  subtitle: wantsAudit
                      ? 'Your account needs the View Grove audit history permission.'
                      : 'Your account does not have permission to view or manage users and roles.',
                ),
                if (wantsAudit && canOpenUsersAndRoles)
                  TextButton(
                    onPressed: () => context.go('/roles'),
                    child: const Text('Back to Roles'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final auth = await ref.read(authProvider.future);
                    await auth.logout(federated: true);
                  },
                  icon: const Icon(LucideIcons.logOut),
                  label: const Text('Sign Out'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final selected = _selectedFor(location);
    final isTopLevel =
        wantsAudit || location == '/roles' || location == '/users';
    final colorScheme = Theme.of(context).colorScheme;

    return BearingsAppShell<AdminDestination>(
      destinations: [
        if (canOpenUsersAndRoles || !canAudit) ...const [
          BearingsCapsuleDestination(
            value: AdminDestination.roles,
            label: 'Roles',
            icon: LucideIcons.shield,
          ),
          BearingsCapsuleDestination(
            value: AdminDestination.users,
            label: 'Users',
            icon: LucideIcons.users,
          ),
        ],
        if (canAudit)
          const BearingsCapsuleDestination(
            value: AdminDestination.audit,
            label: 'Audit',
            icon: LucideIcons.history,
          ),
      ],
      selected: selected,
      onSelected: (destination) => context.go('/${destination.name}'),
      showBottomBar: isTopLevel,
      leading: Tooltip(
        message: 'Bearings Admin Control',
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            LucideIcons.shieldCheck,
            size: 22,
            color: colorScheme.onPrimaryContainer,
          ),
        ),
      ),
      railTrailing: [
        const ServerConnectionButton(),
        IconButton(
          tooltip: 'Settings',
          onPressed: () => context.push('/settings'),
          icon: const ProfilePicture(size: 14),
        ),
      ],
      body: child,
    );
  }
}
