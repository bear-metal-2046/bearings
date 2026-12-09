import 'package:admin_control/pages/roles/role_modals.dart';
import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

class RolesListPage extends ConsumerStatefulWidget {
  const RolesListPage({super.key});

  @override
  ConsumerState<RolesListPage> createState() => _RolesListPageState();
}

class _RolesListPageState extends ConsumerState<RolesListPage> {
  final FocusNode _pageFocusNode = FocusNode();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pageFocusNode.requestFocus();
    });
  }

  void _onSearchChanged() {
    final next = _searchController.text.trim().toLowerCase();
    if (next == _searchQuery) return;
    if (mounted) setState(() => _searchQuery = next);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _pageFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleTypeToSearch(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.character == null ||
        _searchFocusNode.hasFocus) {
      return KeyEventResult.ignored;
    }
    final character = event.character!;
    _searchFocusNode.requestFocus();
    Future.microtask(() {
      if (!mounted) return;
      _searchController.text += character;
      _searchController.selection = TextSelection.fromPosition(
        TextPosition(offset: _searchController.text.length),
      );
    });
    return KeyEventResult.handled;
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
    final connected =
        ref.watch(honeycombConnectionProvider).value ==
        GroveConnectionState.connected;
    final canCreateRole =
        connected &&
        (checker?.hasPermission(PermissionKey.rolesManage) ?? false);
    final isNarrow = !BearingsAppShellScope.isDesktopOf(context);

    return Focus(
      focusNode: _pageFocusNode,
      autofocus: true,
      onKeyEvent: (_, event) => _handleTypeToSearch(event),
      child: BearingsScaffold(
        title: const Text('Roles'),
        actions: [
          if (isNarrow) ...[
            const ServerConnectionButton(),
            IconButton(
              tooltip: 'Settings',
              icon: const ProfilePicture(size: 14),
              onPressed: () => context.push('/settings'),
            ),
          ],
        ],
        content: BearingsPage(
          search: BearingsSearch(
            id: 'roles-search',
            controller: _searchController,
            focusNode: _searchFocusNode,
            hintText: 'Search roles or permissions',
          ),
          primaryAction: canCreateRole
              ? BearingsAction(
                  icon: const Icon(LucideIcons.plus),
                  label: 'New Role',
                  onPressed: () => showRoleEditorModal(
                    context: context,
                    ref: ref,
                    permissions: permissions,
                    checker: checker,
                  ),
                )
              : null,
          bodyBuilder: (context, layout) => rolesAsync.when(
            loading: () => const Center(child: BearingsSpinner()),
            error: (error, _) => BearingsStatusView(
              icon: LucideIcons.circleAlert,
              iconColor: Theme.of(context).colorScheme.error,
              title: 'Roles unavailable',
              subtitle: groveLoadMessage(error, appName: 'Admin Control'),
            ),
            data: (rolesResult) {
              final roles = [...rolesResult.items]
                ..sort(
                  (a, b) =>
                      a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                );
              final users = usersAsync.value?.items ?? const <GroveUser>[];
              final memberCounts = <String, int>{};
              for (final user in users) {
                for (final ref in user.roles) {
                  memberCounts.update(ref.id, (v) => v + 1, ifAbsent: () => 1);
                }
              }

              final filtered = roles.where((role) {
                if (_searchQuery.isEmpty) return true;
                final permText = role.permissions
                    .map((key) => permissionMap[key]?.name ?? key)
                    .join(' ');
                final haystack =
                    '${role.name} ${role.id} ${role.description ?? ''} $permText'
                        .toLowerCase();
                return haystack.contains(_searchQuery);
              }).toList();

              if (filtered.isEmpty) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: layout.scrollPadding,
                  children: [
                    SizedBox(
                      height: 320,
                      child: BearingsStatusView(
                        icon: LucideIcons.shield,
                        title: 'No roles found',
                        subtitle: _searchQuery.isEmpty
                            ? 'Create a role to control team permissions.'
                            : 'Try adjusting your search.',
                      ),
                    ),
                  ],
                );
              }

              final theme = Theme.of(context);
              return BearingsCardList(
                padding: layout.scrollPadding,
                children: [
                  for (final role in filtered)
                    Card(
                      color: theme.colorScheme.surfaceContainer,
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      child: InkWell(
                        onTap: () => context.push(
                          '/roles/${Uri.encodeComponent(role.id)}',
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          role.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          role.id,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                                fontFamily: 'monospace',
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _CountBadge(
                                    icon: LucideIcons.users,
                                    label:
                                        '${memberCounts[role.id] ?? 0} ${(memberCounts[role.id] ?? 0) == 1 ? 'member' : 'members'}',
                                  ),
                                  const SizedBox(width: 8),
                                  _CountBadge(
                                    icon: LucideIcons.keyRound,
                                    label:
                                        '${role.permissions.length} ${role.permissions.length == 1 ? 'perm' : 'perms'}',
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    LucideIcons.chevronRight,
                                    size: 18,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                              if ((role.description ?? '').isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  role.description!,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(icon, size: 13, color: colorScheme.onSurfaceVariant),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
