import 'dart:math' as math;

import 'package:beariscope/widgets/sidebar_compass.dart';
import 'package:ui/widgets/bearings_alert_dialog.dart';
import 'package:core/core.dart'
    show
        gamePackReadPermission,
        gamePackReportReadPermission,
        gamePackSubmitPermission;
import 'package:beariscope/pages/scout_audit/gamepack_audit_provider.dart';
import 'package:beariscope/providers/appearance_provider.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:ui/widgets/bearings_navigation_motion.dart';
import 'package:beariscope/widgets/server_connection_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:motor/motor.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:grove/grove.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:services/providers/user_profile_provider.dart';
import 'package:services/widgets/profile_picture.dart';
import 'package:beariscope/pages/team_lookup/team_providers.dart';
import 'package:beariscope/providers/pits_scouting_provider.dart';
import 'package:ui/widgets/bearings_popup_menu.dart';
import 'package:ui/widgets/bearings_spinner.dart';

class _NavItem {
  final String route;
  final IconData icon;
  final String label;
  final String group;
  final bool Function(PermissionChecker? checker)? canAccessRule;

  const _NavItem({
    required this.route,
    required this.icon,
    required this.label,
    required this.group,
    this.canAccessRule,
  });

  bool canAccess(PermissionChecker? checker) =>
      canAccessRule == null ? true : canAccessRule!(checker);
}

class MainViewController extends InheritedWidget {
  final VoidCallback openDrawer;
  final bool isDesktop;

  const MainViewController({
    super.key,
    required this.openDrawer,
    required this.isDesktop,
    required super.child,
  });

  static MainViewController of(BuildContext context) {
    return maybeOf(context)!;
  }

  static MainViewController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MainViewController>();

  @override
  bool updateShouldNotify(MainViewController oldWidget) {
    return isDesktop != oldWidget.isDesktop;
  }
}

class MainView extends ConsumerStatefulWidget {
  final Widget child;

  const MainView({super.key, required this.child});

  @override
  ConsumerState<MainView> createState() => _MainViewState();
}

class _MainViewState extends ConsumerState<MainView>
    with SingleTickerProviderStateMixin {
  static const _desktopBreakpoint = 700.0;

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  late final _impact = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _impact.dispose();
    super.dispose();
  }

  static final List<_NavItem> _navItems = [
    const _NavItem(
      route: '/up_next',
      icon: LucideIcons.calendar,
      label: 'Up Next',
      group: 'General',
    ),
    const _NavItem(
      route: '/team_lookup',
      icon: LucideIcons.bot,
      label: 'Teams',
      group: 'General',
    ),
    _NavItem(
      route: '/pits_scouting',
      icon: LucideIcons.wrench,
      label: 'Pits',
      group: 'General',
      canAccessRule: (checker) =>
          checker?.hasPermission(gamePackReadPermission) == true &&
          (checker?.hasPermission(gamePackSubmitPermission) == true ||
              checker?.hasPermission(gamePackReportReadPermission) == true),
    ),
    const _NavItem(
      route: '/picklists',
      icon: LucideIcons.notebookText,
      label: 'Picklists',
      group: 'General',
    ),
    _NavItem(
      route: '/scout_audit',
      icon: LucideIcons.clipboardCheck,
      label: 'Scout Audit',
      group: 'Data',
      canAccessRule: (checker) => checker?.canReadGamePackAnalysis == true,
    ),
    _NavItem(
      route: '/gamepacks',
      icon: LucideIcons.blocks,
      label: 'GamePacks',
      group: 'Data',
      canAccessRule: (checker) =>
          checker?.hasPermission(gamePackReadPermission) == true,
    ),
    _NavItem(
      route: '/export',
      icon: LucideIcons.sheet,
      label: 'Export Data',
      group: 'Data',
      canAccessRule: (checker) => checker?.canReadGamePackAnalysis == true,
    ),
    const _NavItem(
      route: '/match_lookup',
      icon: LucideIcons.scale,
      label: 'Match Compare',
      group: 'Utilities',
    ),
    const _NavItem(
      route: '/flash_cards',
      icon: LucideIcons.layers,
      label: 'Flash Cards',
      group: 'Utilities',
    ),
  ];

  List<_NavItem> _buildNavItems(PermissionChecker? permissionChecker) =>
      _navItems.where((item) => item.canAccess(permissionChecker)).toList();

  String get _location {
    return GoRouterState.of(context).uri.toString();
  }

  int _selectedIndexFor(List<_NavItem> items) {
    return items.indexWhere((item) => _location.startsWith(item.route));
  }

  bool _isAtTopLevelFor(List<_NavItem> items) {
    return items.any((item) => item.route == _location);
  }

  void _onDestinationSelected(int index, bool isDesktop, List<_NavItem> items) {
    if (index < 0 || index >= items.length) return;

    final selectedItem = items[index];
    final isDrawerOpen = _scaffoldKey.currentState?.isDrawerOpen ?? false;

    if (_location.startsWith(selectedItem.route)) {
      if (!isDesktop && isDrawerOpen) {
        Navigator.pop(context);
      }
      return;
    }

    if (!isDesktop && isDrawerOpen) {
      Navigator.pop(context);
    }

    context.go(selectedItem.route);
  }

  @override
  Widget build(BuildContext context) {
    return SidebarCompass(
      onLand: () => _impact.forward(from: 0),
      builder: _buildLayout,
    );
  }

  Widget _buildLayout(Widget compass) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= _desktopBreakpoint;

        final permissionChecker = ref.watch(permissionCheckerProvider);

        final visibleNavItems = _buildNavItems(permissionChecker);

        final selectedIndex = _selectedIndexFor(visibleNavItems);

        final isAtTopLevel = _isAtTopLevelFor(visibleNavItems);

        final allowDrawerGesture =
            !isDesktop &&
            isAtTopLevel &&
            ModalRoute.of(context)?.isCurrent == true;

        final drawerContent = AnimatedBuilder(
          animation: _impact,
          builder: (context, child) {
            final t = _impact.value;
            return Transform.translate(
              offset: Offset(-4 * math.sin(6 * math.pi * t) * (1 - t), 0),
              child: child,
            );
          },
          child: _buildSidebar(
            compass: compass,
            visibleNavItems: visibleNavItems,
            selectedIndex: selectedIndex,
            isDesktop: isDesktop,
          ),
        );

        final childContent = isDesktop
            ? Row(
                children: [
                  drawerContent,
                  Expanded(child: widget.child),
                ],
              )
            : widget.child;

        final access = ref.watch(groveAccessProvider);
        final result = access.value;
        final hasNoPermissions =
            result?.complete == true &&
            permissionChecker?.permissions.isEmpty == true;
        final accessError = access.asError?.error;
        final accessMessage = result?.updateRequired == true
            ? 'Update Beariscope to load permissions.'
            : accessError is GroveException && accessError.code == 'forbidden'
            ? 'The server denied access. Contact a team administrator.'
            : null;
        final isSeasonOverridden = ref.watch(isSeasonOverriddenProvider);
        final activeSeason = ref.watch(currentSeasonProvider);
        final calendarYear = ref.watch(currentCalendarYearProvider);

        return Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            final location = GoRouterState.of(context).uri.toString();

            final isTeamLookup = location.startsWith('/team_lookup');
            final isPitsScouting = location.startsWith('/pits_scouting');
            if (isTeamLookup || isPitsScouting) {
              final focusNode = ref.read(
                isTeamLookup
                    ? searchFocusNodeProvider
                    : pitsSearchFocusNodeProvider,
              );
              final controller = ref.read(
                isTeamLookup
                    ? searchControllerProvider
                    : pitsSearchControllerProvider,
              );

              if (event is KeyDownEvent &&
                  event.character != null &&
                  !focusNode.hasFocus) {
                focusNode.requestFocus();

                Future.microtask(() {
                  controller.text += event.character!;
                  controller.selection = TextSelection.fromPosition(
                    TextPosition(offset: controller.text.length),
                  );
                });
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            key: _scaffoldKey,
            // Only enable drawer when at top level and on mobile
            drawer: isDesktop ? null : drawerContent,
            drawerEnableOpenDragGesture: allowDrawerGesture,
            drawerBarrierDismissible: !isDesktop,
            body: MainViewController(
              isDesktop: isDesktop,
              openDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasNoPermissions) const _NoPermissionsBanner(),
                  if (accessMessage != null)
                    _NoPermissionsBanner(message: accessMessage),
                  if (isSeasonOverridden)
                    _SeasonOverrideBanner(
                      season: activeSeason,
                      calendarYear: calendarYear,
                      onReset: () => ref
                          .read(seasonOverrideProvider.notifier)
                          .setSeasonOverride(null),
                    ),
                  Expanded(child: childContent),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSidebar({
    required Widget compass,
    required List<_NavItem> visibleNavItems,
    required int selectedIndex,
    required bool isDesktop,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: 280,
      child: Material(
        color: colorScheme.surfaceContainerLow,
        elevation: 0,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight,
                padding: const EdgeInsets.only(left: 8, right: 12),
                child: Row(
                  children: [
                    compass,
                    Expanded(
                      child: Text(
                        'Beariscope',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const ServerConnectionButton(),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  children: [
                    _buildNavDestinations(
                      visibleNavItems,
                      selectedIndex: selectedIndex,
                      isDesktop: isDesktop,
                    ),
                  ],
                ),
              ),
              const Divider(height: 2),
              _buildBottomComponents(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavDestinations(
    List<_NavItem> items, {
    required int selectedIndex,
    required bool isDesktop,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium;
    final headingHeight =
        MediaQuery.textScalerOf(context).scale(labelStyle?.fontSize ?? 12) *
            1.5 +
        12;
    const rowHeight = 46.0;
    const rowInset = 2.0;
    const shape = StadiumBorder();
    final children = <Widget>[];
    String? currentGroup;
    double top = 0;
    double selectedTop = 0;

    final currentEvent = ref.watch(currentEventProvider);
    final canReadAudit =
        ref.watch(permissionCheckerProvider)?.canReadGamePackAnalysis == true;
    final auditIssueCount = canReadAudit
        ? ref.watch(gamePackAuditIssueCountProvider(currentEvent))
        : 0;

    for (final (index, item) in items.indexed) {
      if (item.group != currentGroup) {
        if (currentGroup != null) {
          children.add(const Divider(height: 16, indent: 12, endIndent: 12));
          top += 16;
        }
        currentGroup = item.group;
        children.add(
          SizedBox(
            height: headingHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(currentGroup, style: labelStyle),
              ),
            ),
          ),
        );
        top += headingHeight;
      }

      final selected = index == selectedIndex;
      if (selected) selectedTop = top;
      final foreground = selected
          ? colors.onPrimaryContainer
          : colors.onSurfaceVariant;
      children.add(
        SizedBox(
          height: rowHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: rowInset),
            child: Semantics(
              selected: selected,
              child: InkWell(
                customBorder: shape,
                onTap: () => _onDestinationSelected(index, isDesktop, items),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(item.icon, size: 18, color: foreground),
                      Expanded(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: foreground,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (item.route == '/scout_audit' && auditIssueCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            auditIssueCount > 99 ? '99+' : '$auditIssueCount',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onErrorContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      top += rowHeight;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 5),
      child: Stack(
        children: [
          if (selectedIndex >= 0)
            SingleMotionBuilder(
              value: selectedTop + rowInset,
              motion: navigationSpring,
              active: !MediaQuery.disableAnimationsOf(context),
              builder: (_, position, child) => Positioned(
                top: position.clamp(0.0, top - rowHeight + 2 * rowInset),
                left: 0,
                right: 0,
                height: rowHeight - 2 * rowInset,
                child: child!,
              ),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.primaryContainer,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: colors.primary.withValues(alpha: .28),
                    ),
                  ),
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomComponents() {
    final userInfoAsync = ref.watch(userInfoProvider);
    final userName = userInfoAsync.value?.name ?? 'Loading...';
    final themeMode = ref.watch(themeModeProvider);

    final permissionChecker = ref.watch(permissionCheckerProvider);
    final canSelectEvent =
        permissionChecker != null && permissionChecker.permissions.isNotEmpty;
    final canProvision =
        permissionChecker?.hasPermission(PermissionKey.deviceProvision) ??
        false;
    final eventsAsync = canSelectEvent ? ref.watch(teamEventsProvider) : null;
    final currentEventKey = ref.watch(currentEventProvider);
    final selectedEvent = canSelectEvent
        ? ref.watch(currentEventOptionProvider)
        : EventOption.current(currentEventKey);
    final activeSeason = ref.watch(currentSeasonProvider);
    final isSeasonOverridden = ref.watch(isSeasonOverriddenProvider);

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final subtitleText = !canSelectEvent || currentEventKey.isEmpty
        ? 'No event selected'
        : isSeasonOverridden
        ? 'At $activeSeason ${selectedEvent.shortName}'
        : 'At ${selectedEvent.shortName}';

    return SafeArea(
      top: false,
      child: BearingsPopupMenu(
        alignmentOffset: const Offset(12, 0),
        triggerBuilder: (context, controller, focusNode) {
          final isOpen = controller.isOpen;

          return Material(
            color: isOpen
                ? colorScheme.surfaceContainerHighest
                : Colors.transparent,
            child: InkWell(
              focusNode: focusNode,
              onTap: () {
                if (isOpen) {
                  controller.close();
                } else {
                  controller.open();
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const ProfilePicture(size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            userName,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            layoutBuilder:
                                (
                                  Widget? currentChild,
                                  List<Widget> previousChildren,
                                ) {
                                  return Stack(
                                    alignment: Alignment.centerLeft,
                                    children: <Widget>[
                                      ...previousChildren,
                                      ?currentChild,
                                    ],
                                  );
                                },
                            child: Text(
                              subtitleText,
                              key: ValueKey(subtitleText),
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 11,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      isOpen
                          ? LucideIcons.chevronsDownUp
                          : LucideIcons.chevronsUpDown,
                      color: colorScheme.onSurfaceVariant,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
        menuChildren: [
          if (canSelectEvent && eventsAsync != null)
            eventsAsync.when(
              data: (events) {
                final pickerEvents = eventPickerOptions(
                  events,
                  currentEventKey,
                  resolvedCurrent: selectedEvent,
                );
                return BearingsSubmenu(
                  leadingIcon: const Icon(LucideIcons.calendarCog, size: 20),
                  menuChildren: pickerEvents
                      .map(
                        (e) => BearingsMenuItem(
                          leadingIcon: Icon(e.leadingIcon, size: 20),
                          selected: e.key == currentEventKey,
                          onPressed: () {
                            ref
                                .read(currentEventProvider.notifier)
                                .setEventKey(e.key);
                          },
                          child: Text(e.shortName),
                        ),
                      )
                      .toList(),
                  child: Text(
                    currentEventKey.isEmpty
                        ? 'Select event ($activeSeason)'
                        : 'At ${selectedEvent.shortName}',
                  ),
                );
              },
              loading: () => const BearingsMenuItem(
                onPressed: null,
                leadingIcon: SizedBox(
                  width: 20,
                  height: 20,
                  child: BearingsSpinner(strokeWidth: 2),
                ),
                child: Text('Loading events...'),
              ),
              error: (e, s) => BearingsMenuItem(
                onPressed: () => retryCompetitionEvents(
                  ProviderScope.containerOf(context, listen: false),
                  (year: activeSeason, team: 'frc2046'),
                ),
                leadingIcon: const Icon(LucideIcons.circleAlert, size: 20),
                child: const Text('Failed to load events. Retry?'),
              ),
            ),

          if (canProvision) ...[
            if (canSelectEvent && eventsAsync != null)
              const Divider(height: 16),
            BearingsMenuItem(
              leadingIcon: const Icon(LucideIcons.qrCode, size: 20),
              onPressed: () => context.push('/device_provisioning'),
              child: const Text('Provision Device'),
            ),
          ],

          if ((canSelectEvent && eventsAsync != null) || canProvision)
            const Divider(height: 16),

          BearingsMenuItem(
            leadingIcon: const Icon(LucideIcons.settings, size: 20),
            onPressed: () => context.push('/settings'),
            child: const Text('Settings'),
          ),

          BearingsSubmenu(
            leadingIcon: const Icon(LucideIcons.sunMoon, size: 20),
            menuChildren: [
              for (final mode in ThemeMode.values)
                BearingsMenuItem(
                  selected: mode == themeMode,
                  onPressed: () async {
                    await ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(mode);
                  },
                  leadingIcon: Icon(switch (mode) {
                    ThemeMode.light => LucideIcons.sun,
                    ThemeMode.dark => LucideIcons.moon,
                    ThemeMode.system => LucideIcons.eclipse,
                  }, size: 20),
                  child: Text(switch (mode) {
                    ThemeMode.light => 'Light',
                    ThemeMode.dark => 'Dark',
                    ThemeMode.system => 'System',
                  }),
                ),
            ],
            child: const Text('Theme'),
          ),

          const Divider(height: 16),

          BearingsMenuItem(
            closeOnActivate: ref.watch(isDemoModeProvider),
            destructive: true,
            leadingIcon: const Icon(LucideIcons.logOut, size: 20),
            onPressed: () async {
              if (ref.read(isDemoModeProvider)) {
                ref.read(demoModeProvider.notifier).exit();
                return;
              }
              final confirmed =
                  await BearingsAlertDialog.show<bool>(
                    context: context,
                    title: 'Sign Out',
                    message: 'Are you sure you want to sign out?',
                    actions: const [
                      BearingsAlertAction(label: 'Cancel', result: false),
                      BearingsAlertAction(
                        label: 'Sign Out',
                        result: true,
                        role: BearingsAlertActionRole.primary,
                      ),
                    ],
                  ) ??
                  false;

              if (confirmed && context.mounted) {
                final auth = await ref.read(authProvider.future);
                await auth.logout(federated: true);
              }
            },
            child: Text(
              ref.watch(isDemoModeProvider) ? 'Exit Demo Mode' : 'Sign Out',
            ),
          ),
        ],
      ),
    );
  }
}

class _NoPermissionsBanner extends StatelessWidget {
  const _NoPermissionsBanner({
    this.message =
        'No permissions assigned. Ask a team administrator for access.',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.errorContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                LucideIcons.circleAlert,
                color: colorScheme.onErrorContainer,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: colorScheme.onErrorContainer,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeasonOverrideBanner extends StatelessWidget {
  const _SeasonOverrideBanner({
    required this.season,
    required this.calendarYear,
    required this.onReset,
  });

  final int season;
  final int calendarYear;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = season < calendarYear
        ? 'Viewing the $season season'
        : 'Previewing the $season season';
    return Material(
      color: colorScheme.tertiaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Icon(
                LucideIcons.calendarRange,
                color: colorScheme.onTertiaryContainer,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: colorScheme.onTertiaryContainer,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              TextButton(
                onPressed: onReset,
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.onTertiaryContainer,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text('Return to $calendarYear'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
