import 'package:admin_control/pages/users/user_modals.dart';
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

enum _UserFilter { all, noRoles, unverified }

class UsersListPage extends ConsumerStatefulWidget {
  const UsersListPage({super.key});

  @override
  ConsumerState<UsersListPage> createState() => _UsersListPageState();
}

class _UsersListPageState extends ConsumerState<UsersListPage> {
  final FocusNode _pageFocusNode = FocusNode();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  _UserFilter _filter = _UserFilter.all;
  String? _roleFilterId;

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
    final canManageUsers =
        connected &&
        (checker?.hasPermission(PermissionKey.usersManage) ?? false);
    final isNarrow = !BearingsAppShellScope.isDesktopOf(context);

    final allRoles = [...(rolesAsync.value?.items ?? const <GroveRole>[])]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final roleMap = {for (final r in allRoles) r.id: r};

    return Focus(
      focusNode: _pageFocusNode,
      autofocus: true,
      onKeyEvent: (_, event) => _handleTypeToSearch(event),
      child: BearingsScaffold(
        title: const Text('Users'),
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
            id: 'users-search',
            controller: _searchController,
            focusNode: _searchFocusNode,
            hintText: 'Search users by name, email, or role',
          ),
          primaryAction: canManageUsers
              ? BearingsAction(
                  icon: const Icon(LucideIcons.userPlus),
                  label: 'Create User',
                  onPressed: () => showCreateUserModal(
                    context: context,
                    ref: ref,
                    roles: allRoles,
                    checker: checker,
                  ),
                )
              : null,
          bodyBuilder: (context, layout) => usersAsync.when(
            loading: () => const Center(child: BearingsSpinner()),
            error: (error, _) => BearingsStatusView(
              icon: LucideIcons.circleAlert,
              iconColor: Theme.of(context).colorScheme.error,
              title: 'Users unavailable',
              subtitle: groveLoadMessage(error, appName: 'Admin Control'),
            ),
            data: (usersResult) {
              final allUsers = [...usersResult.items]
                ..sort(
                  (a, b) => (a.name ?? a.email ?? a.id).toLowerCase().compareTo(
                    (b.name ?? b.email ?? b.id).toLowerCase(),
                  ),
                );

              final noRoleCount = allUsers.where((u) => u.roles.isEmpty).length;
              final unverifiedCount = allUsers
                  .where((u) => u.emailVerified != true)
                  .length;

              final filtered = allUsers.where((user) {
                if (_roleFilterId != null &&
                    !user.roles.any((r) => r.id == _roleFilterId)) {
                  return false;
                }
                switch (_filter) {
                  case _UserFilter.all:
                    break;
                  case _UserFilter.noRoles:
                    if (user.roles.isNotEmpty) return false;
                  case _UserFilter.unverified:
                    if (user.emailVerified == true) return false;
                }
                if (_searchQuery.isEmpty) return true;
                final roleNames = user.roles
                    .map((r) => roleMap[r.id]?.name ?? r.id)
                    .join(' ');
                final haystack =
                    '${user.name ?? ''} ${user.email ?? ''} ${user.id} $roleNames'
                        .toLowerCase();
                return haystack.contains(_searchQuery);
              }).toList();

              final theme = Theme.of(context);

              return BearingsCardList(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: layout.scrollPadding,
                spacing: 12,
                children: [
                  // Filter bar
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        FilterChip(
                          label: Text('All (${allUsers.length})'),
                          selected:
                              _filter == _UserFilter.all &&
                              _roleFilterId == null,
                          onSelected: (_) => setState(() {
                            _filter = _UserFilter.all;
                            _roleFilterId = null;
                          }),
                        ),
                        FilterChip(
                          label: Text('No roles ($noRoleCount)'),
                          selected:
                              _filter == _UserFilter.noRoles &&
                              _roleFilterId == null,
                          onSelected: (_) => setState(() {
                            _filter = _UserFilter.noRoles;
                            _roleFilterId = null;
                          }),
                        ),
                        FilterChip(
                          label: Text('Unverified ($unverifiedCount)'),
                          selected:
                              _filter == _UserFilter.unverified &&
                              _roleFilterId == null,
                          onSelected: (_) => setState(() {
                            _filter = _UserFilter.unverified;
                            _roleFilterId = null;
                          }),
                        ),
                        for (final role in allRoles)
                          FilterChip(
                            label: Text(role.name),
                            selected: _roleFilterId == role.id,
                            onSelected: (selected) => setState(() {
                              _filter = _UserFilter.all;
                              _roleFilterId = selected ? role.id : null;
                            }),
                          ),
                      ],
                    ),
                  ),
                  if (filtered.isEmpty)
                    SizedBox(
                      height: 300,
                      child: BearingsStatusView(
                        icon: LucideIcons.users,
                        title: 'No users found',
                        subtitle:
                            _searchQuery.isEmpty &&
                                _filter == _UserFilter.all &&
                                _roleFilterId == null
                            ? 'Onboard a user to create their Auth0 account.'
                            : 'Try adjusting your search or filter.',
                      ),
                    )
                  else
                    for (final user in filtered)
                      Card(
                        color: theme.colorScheme.surfaceContainer,
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        elevation: 0,
                        child: InkWell(
                          onTap: () => context.push(
                            '/users/${Uri.encodeComponent(user.id)}',
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundImage:
                                          (user.avatarUrl ?? '').isNotEmpty
                                          ? NetworkImage(user.avatarUrl!)
                                          : null,
                                      child: (user.avatarUrl ?? '').isEmpty
                                          ? const Icon(LucideIcons.user)
                                          : null,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            spacing: 6,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  user.name?.isNotEmpty == true
                                                      ? user.name!
                                                      : (user.email ?? user.id),
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 16,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (user.emailVerified == false)
                                                Tooltip(
                                                  message: 'Email unverified',
                                                  child: Icon(
                                                    LucideIcons.mailWarning,
                                                    size: 15,
                                                    color: theme
                                                        .colorScheme
                                                        .tertiary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          if ((user.email ?? '').isNotEmpty)
                                            Text(
                                              user.email!,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      LucideIcons.chevronRight,
                                      size: 18,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (user.roles.isEmpty)
                                  Text(
                                    'No roles assigned',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  )
                                else
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      for (final roleRef in user.roles)
                                        Chip(
                                          label: Text(
                                            roleMap[roleRef.id]?.name ??
                                                roleRef.id,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                          padding: EdgeInsets.zero,
                                          labelPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: -2,
                                              ),
                                          visualDensity: VisualDensity.standard,
                                          materialTapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                    ],
                                  ),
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
