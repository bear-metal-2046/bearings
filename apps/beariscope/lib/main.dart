import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:services/providers/grove_provider.dart';
import 'package:beariscope/pages/auth/post_sign_in_onboarding_page.dart';
import 'package:beariscope/pages/auth/sign_up_flow_page.dart';
import 'package:beariscope/pages/auth/splash_screen.dart';
import 'package:beariscope/pages/auth/welcome_page.dart';
import 'package:beariscope/pages/device_provisioning/device_provisioning_page.dart';
import 'package:beariscope/pages/export/export_page.dart';
import 'package:beariscope/pages/main_view.dart';
import 'package:beariscope/pages/gamepacks/builder/workspace_page.dart';
import 'package:beariscope/pages/gamepacks/gamepacks_page.dart';
import 'package:core/core.dart'
    show
        gamePackManagePermission,
        gamePackReadPermission,
        gamePackReportReadPermission,
        gamePackSubmitPermission;
import 'package:beariscope/pages/match_lookup/match_lookup_page.dart';
import 'package:beariscope/pages/picklists/picklist_editor_page.dart';
import 'package:beariscope/pages/picklists/picklists_create_page.dart';
import 'package:beariscope/pages/picklists/picklists_page.dart';
import 'package:beariscope/pages/pits_scouting/pits_scouting_home_page.dart';
import 'package:beariscope/pages/scout_audit/scout_audit_page.dart';
import 'package:beariscope/pages/settings/about_settings_page.dart';
import 'package:beariscope/pages/settings/account_settings_page.dart';
import 'package:beariscope/pages/settings/advanced_settings_page.dart';
import 'package:beariscope/pages/settings/appearance_settings_page.dart';
import 'package:beariscope/pages/settings/practice_settings_page.dart';
import 'package:beariscope/pages/settings/scout_selection_page.dart';
import 'package:beariscope/pages/settings/settings_page.dart';
import 'package:beariscope/pages/settings/team_role_settings_page.dart';
import 'package:beariscope/pages/team_lookup/team_lookup_page.dart';
import 'package:beariscope/pages/schedule/match_preview_page.dart';
import 'package:beariscope/pages/schedule/schedule_page.dart';
import 'package:beariscope/pages/flash_cards/flash_cards_page.dart';
import 'package:beariscope/pages/flash_cards/sharing/flash_card_deep_link.dart';
import 'package:beariscope/pages/flash_cards/study/flash_card_study_page.dart';
import 'package:beariscope/pages/flash_cards/decks/flash_card_deck_editor_page.dart';
import 'package:beariscope/pages/flash_cards/sharing/flash_card_deck_import_page.dart';
import 'package:beariscope/pages/flash_cards/decks/flash_card_deck_model.dart';
import 'package:beariscope/pages/flash_cards/sharing/flash_card_deck_share_page.dart';
import 'package:beariscope/providers/app_boot_provider.dart';
import 'package:beariscope/providers/app_phase_provider.dart';
import 'package:beariscope/providers/appearance_provider.dart';
import 'package:beariscope/providers/shared_preferences_provider.dart';
import 'package:beariscope/utils/platform_utils_stub.dart'
    if (dart.library.io) 'package:beariscope/utils/platform_utils.dart';
import 'package:beariscope/utils/hive_storage.dart';
import 'package:beariscope/utils/window_size_stub.dart'
    if (dart.library.io) 'package:window_size/window_size.dart';
import 'package:core/providers/device_info_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/connectivity_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:services/release/release_info.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sharedPreferences = await SharedPreferences.getInstance();
  setUrlStrategy(PathUrlStrategy());

  await initializeHiveStorage();
  await initializeGroveStorage();

  if (PlatformUtils.isDesktop()) {
    setWindowMinSize(const Size(400, 600));
    setWindowMaxSize(Size.infinite);
    setWindowTitle('Beariscope');
  }

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPreferences),
        auth0ConfigProvider.overrideWith((ref) {
          return const Auth0Config(
            domain: 'bearmetal2046.us.auth0.com',
            clientId: 'ORLhqJbHiTfgdF3Q8hqIbmdwT1wTkkP7',
            audience: 'ORLhqJbHiTfgdF3Q8hqIbmdwT1wTkkP7',
            redirectUris: {
              DeviceOS.ios: 'org.tahomarobotics.beariscope://callback',
              DeviceOS.macos: 'org.tahomarobotics.beariscope://callback',
              DeviceOS.android: 'org.tahomarobotics.beariscope://callback',
              DeviceOS.web: 'https://scout.bearmet.al/auth.html',
              DeviceOS.windows: 'http://localhost:4000/auth',
              DeviceOS.linux: 'http://localhost:4000/auth',
            },
            storageKeyPrefix: 'beariscope_',
          );
        }),
      ],
      child: const Beariscope(),
    ),
  );
}

class RouterRefreshNotifier extends ChangeNotifier {
  RouterRefreshNotifier(this.ref) {
    ref.listen(appPhaseProvider, (_, _) => notifyListeners());
    ref.listen(permissionCheckerProvider, (_, _) => notifyListeners());
  }

  final Ref ref;
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = RouterRefreshNotifier(ref);
  final deckLink = FlashCardDeepLink();

  final rootNavigatorKey = GlobalKey<NavigatorState>();

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (_, _) => const WelcomePage(),
        routes: [
          GoRoute(path: 'sign_up', builder: (_, _) => const SignUpFlowPage()),
        ],
      ),
      GoRoute(
        path: '/post_sign_in_onboarding',
        builder: (_, _) => const PostSignInOnboardingPage(),
      ),
      ShellRoute(
        builder: (_, _, child) => MainView(child: child),
        routes: [
          GoRoute(
            path: '/gamepacks',
            redirect: (_, state) =>
                ref
                        .read(permissionCheckerProvider)
                        ?.hasPermission(gamePackReadPermission) ==
                    true
                ? null
                : '/schedule',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: GamePacksPage()),
            routes: [
              GoRoute(
                path: ':packId',
                parentNavigatorKey: rootNavigatorKey,
                redirect: (_, state) =>
                    ref
                            .read(permissionCheckerProvider)
                            ?.hasPermission(gamePackManagePermission) ==
                        true
                    ? null
                    : '/gamepacks',
                builder: (_, state) => GamePackWorkspacePage(
                  gamePackId: state.pathParameters['packId']!,
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/schedule',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: SchedulePage()),
            routes: [
              GoRoute(
                path: ':matchKey',
                builder: (context, state) {
                  final matchKey = state.pathParameters['matchKey'] ?? '1';
                  return MatchPreviewPage(matchKey: matchKey);
                },
              ),
            ],
          ),
          GoRoute(
            path: '/team_lookup',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: TeamLookupPage()),
          ),
          GoRoute(
            path: '/match_lookup',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: MatchLookupPage()),
          ),
          GoRoute(
            path: '/export',
            redirect: (_, _) =>
                ref.read(permissionCheckerProvider)?.canReadGamePackAnalysis ==
                    true
                ? null
                : '/schedule',
            pageBuilder: (_, _) => const NoTransitionPage(child: ExportPage()),
          ),
          GoRoute(
            path: '/picklists',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: PicklistsPage()),
            routes: [
              GoRoute(
                path: 'create',
                builder: (_, _) => const PicklistsCreatePage(),
              ),
              GoRoute(
                path: ':picklistId',
                builder: (_, state) => PicklistEditorPage(
                  picklistId: state.pathParameters['picklistId'] ?? '',
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/scout_audit',
            redirect: (_, _) =>
                ref.read(permissionCheckerProvider)?.canReadGamePackAnalysis ==
                    true
                ? null
                : '/schedule',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: ScoutAuditPage()),
          ),
          GoRoute(
            path: '/pits_scouting',
            redirect: (_, _) {
              final permissions = ref.read(permissionCheckerProvider);
              final canOpen =
                  permissions?.hasPermission(gamePackReadPermission) == true &&
                  (permissions?.hasPermission(gamePackSubmitPermission) ==
                          true ||
                      permissions?.hasPermission(
                            gamePackReportReadPermission,
                          ) ==
                          true);
              return canOpen ? null : '/schedule';
            },
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: PitsScoutingHomePage()),
          ),
          GoRoute(
            path: '/flash_cards',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: FlashCardsPage()),
            routes: [
              GoRoute(
                path: 'current',
                builder: (_, _) => const FlashCardStudyPage(),
              ),
              GoRoute(
                path: 'create',
                builder: (_, _) => const FlashCardDeckEditorPage(),
              ),
              GoRoute(
                path: 'import',
                pageBuilder: (context, state) => CustomTransitionPage<void>(
                  key: state.pageKey,
                  opaque: false,
                  child: _FlashCardDeckImportLink(
                    key: ValueKey(state.uri.queryParameters['code']),
                    initialCode: state.uri.queryParameters['code'],
                  ),
                  transitionsBuilder: (_, _, _, child) => child,
                ),
              ),
              GoRoute(
                path: 'edit/:deckId',
                builder: (_, state) => FlashCardDeckEditorPage(
                  deckId: state.pathParameters['deckId'],
                ),
              ),
              GoRoute(
                path: 'share/:deckId',
                builder: (_, state) => FlashCardDeckSharePage(
                  deckId: state.pathParameters['deckId']!,
                ),
              ),
              GoRoute(
                path: ':deckId',
                builder: (_, state) =>
                    FlashCardStudyPage(deckId: state.pathParameters['deckId']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/device_provisioning',
        builder: (_, _) => const DeviceProvisioningPage(),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => const SettingsPage(),
        routes: [
          GoRoute(
            path: 'account',
            builder: (_, _) => const AccountSettingsPage(),
          ),
          GoRoute(
            path: 'appearance',
            builder: (_, _) => const AppearanceSettingsPage(),
          ),
          GoRoute(
            path: 'advanced',
            builder: (_, _) => const AdvancedSettingsPage(),
          ),
          GoRoute(
            path: 'user_selection',
            builder: (_, _) => const ScoutSelectionPage(),
          ),
          GoRoute(
            path: 'roles',
            builder: (_, _) => const TeamRoleSettingsPage(),
          ),
          GoRoute(
            path: 'practice',
            builder: (_, _) => const PracticeSettingsPage(),
          ),
          GoRoute(path: 'gamepacks', redirect: (_, _) => '/gamepacks'),
          GoRoute(path: 'about', builder: (_, _) => const AboutSettingsPage()),
          GoRoute(
            path: 'licenses',
            builder: (_, _) {
              return FutureBuilder<(PackageInfo, String)>(
                future:
                    Future.wait([
                      PackageInfo.fromPlatform(),
                      loadReleaseCodename(),
                    ]).then(
                      (results) => (
                        results[0] as PackageInfo,
                        (results[1] as String).trim(),
                      ),
                    ),
                builder: (context, snapshot) {
                  final version = snapshot.data?.$1.version ?? '...';
                  final codename = snapshot.data?.$2 ?? '';
                  final displayVersion =
                      codename.isNotEmpty && codename != 'Unknown'
                      ? '$version \u2014 $codename'
                      : version;
                  return LicensePage(
                    applicationName: 'Beariscope',
                    applicationVersion: displayVersion,
                  );
                },
              );
            },
          ),
        ],
      ),
    ],
    redirect: (_, state) {
      final location = state.matchedLocation;
      final phase = ref.read(appPhaseProvider);
      final deckRedirect = deckLink.redirect(
        state.uri,
        ready: phase == AppPhase.ready,
      );

      // 1. Route based on app phase
      final phaseRedirect = switch (phase) {
        AppPhase.splashing => location == '/splash' ? null : '/splash',
        AppPhase.loginRequired =>
          location == '/welcome' || location.startsWith('/welcome/')
              ? null
              : '/welcome',
        AppPhase.onboarding =>
          location == '/post_sign_in_onboarding'
              ? null
              : '/post_sign_in_onboarding',
        AppPhase.ready => null,
      };

      if (phaseRedirect != null) return phaseRedirect;
      if (deckRedirect != null) return deckRedirect;

      // 2. AppPhase.ready — permission guards for protected routes
      final isRoleManagementRoute = location == '/settings/roles';
      final isScoutManagementRoute = location == '/settings/user_selection';
      final isDeviceProvisioningRoute = location == '/device_provisioning';
      final needsPermissions =
          isRoleManagementRoute ||
          isScoutManagementRoute ||
          isDeviceProvisioningRoute;

      if (needsPermissions) {
        final access = ref.read(groveAccessProvider);

        if (access.asData?.value?.complete != true) {
          return null;
        }

        final checker = ref.read(permissionCheckerProvider);

        if (isRoleManagementRoute) {
          if (checker?.canOpenUsersAndRoles != true) return '/settings';
        }

        if (isScoutManagementRoute) {
          final canViewScouts =
              checker?.hasAnyPermission([
                PermissionKey.scoutsRead,
                PermissionKey.scoutsManage,
              ]) ??
              false;
          if (!canViewScouts) return '/settings';
        }

        if (isDeviceProvisioningRoute) {
          final canProvision =
              checker?.hasPermission(PermissionKey.deviceProvision) ?? false;
          if (!canProvision) return '/schedule';
        }
      }

      // 3. If ready and still on a phase-based route, go to main
      if (phase == AppPhase.ready &&
          (location == '/splash' ||
              location == '/welcome' ||
              location == '/post_sign_in_onboarding')) {
        return '/schedule';
      }

      return null;
    },
  );
  ref.onDispose(() {
    refreshNotifier.dispose();
    router.dispose();
  });
  return router;
});

class _FlashCardDeckImportLink extends StatefulWidget {
  const _FlashCardDeckImportLink({super.key, this.initialCode});

  final String? initialCode;

  @override
  State<_FlashCardDeckImportLink> createState() =>
      _FlashCardDeckImportLinkState();
}

class _FlashCardDeckImportLinkState extends State<_FlashCardDeckImportLink> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showImport());
  }

  Future<void> _showImport() async {
    if (!mounted) return;
    final deck = await BearingsModal.show<FlashCardDeckDefinition>(
      context,
      builder: (_) => FlashCardDeckImportPage(
        asSheet: true,
        initialCode: widget.initialCode,
      ),
    );
    if (!mounted) return;
    context.go(deck == null ? '/flash_cards' : '/flash_cards/${deck.id}');
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class Beariscope extends ConsumerStatefulWidget {
  const Beariscope({super.key});

  @override
  ConsumerState<Beariscope> createState() => _BeariscopeState();
}

class _BeariscopeState extends ConsumerState<Beariscope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(honeycombEndpointPreferenceProvider.notifier).initialize();
      if (!mounted) return;
      await ref.read(appBootProvider.notifier).start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshSystemColors();
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state == ViewFocusState.focused) _refreshSystemColors();
  }

  void _refreshSystemColors() {
    if (ref.read(supportsSystemColorsProvider) &&
        ref.read(themeColorSourceProvider) == ThemeColorSource.system) {
      ref.invalidate(systemColorSchemesProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(honeycombSessionProvider);
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final colorSchemes = ref.watch(appColorSchemesProvider);
    final deviceInfo = ref.read(deviceInfoProvider);

    final app = MaterialApp.router(
      routerConfig: router,
      theme: _createTheme(colorSchemes.light),
      darkTheme: _createTheme(colorSchemes.dark),
      themeMode: themeMode,
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          FlutterMaterialScope(child: child ?? const SizedBox.shrink()),
    );

    if (deviceInfo.deviceOS == DeviceOS.macos) {
      return PlatformMenuBar(menus: _buildMacMenus(router), child: app);
    }

    return app;
  }
}

ThemeData _createTheme(ColorScheme colorScheme) {
  final brightness = colorScheme.brightness;

  final baseTheme = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: colorScheme,
    splashFactory: NoSplash.splashFactory,
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.chevronLeft),
      closeButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.x),
      drawerButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.menu),
      endDrawerButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.ellipsisVertical),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(iconSize: 20),
    ),
    iconTheme: IconThemeData(
      weight: 600,
      size: 22,
      color: colorScheme.onSurface,
    ),
    textTheme: _outfitTextTheme(
      ThemeData(brightness: brightness, colorScheme: colorScheme).textTheme,
    ),
  );

  return baseTheme.copyWith(
    appBarTheme: baseTheme.appBarTheme.copyWith(
      centerTitle: false,
      actionsPadding: EdgeInsets.symmetric(horizontal: 8),
      scrolledUnderElevation: 1,
      //   titleTextStyle: baseTheme.textTheme.titleLarge!.copyWith(
      //     fontFamily: 'Xolonium',
      //     fontSize: 20,
      //   ),
      // ),
      // dialogTheme: baseTheme.dialogTheme.copyWith(
      //   titleTextStyle: baseTheme.textTheme.headlineSmall!.copyWith(
      //     fontFamily: 'Xolonium',
      //     fontSize: 20,
      //   ),
    ),
  );
}

// TEMP STUFF UNTIL GOOGLE_FONTS UPDATES TO BE COMPATIBLE WITH MATERIAL_UI
TextTheme _outfitTextTheme(TextTheme textTheme) {
  return TextTheme(
    displayLarge: GoogleFonts.outfit(textStyle: textTheme.displayLarge),
    displayMedium: GoogleFonts.outfit(textStyle: textTheme.displayMedium),
    displaySmall: GoogleFonts.outfit(textStyle: textTheme.displaySmall),
    headlineLarge: GoogleFonts.outfit(textStyle: textTheme.headlineLarge),
    headlineMedium: GoogleFonts.outfit(textStyle: textTheme.headlineMedium),
    headlineSmall: GoogleFonts.outfit(textStyle: textTheme.headlineSmall),
    titleLarge: GoogleFonts.outfit(textStyle: textTheme.titleLarge),
    titleMedium: GoogleFonts.outfit(textStyle: textTheme.titleMedium),
    titleSmall: GoogleFonts.outfit(textStyle: textTheme.titleSmall),
    bodyLarge: GoogleFonts.outfit(textStyle: textTheme.bodyLarge),
    bodyMedium: GoogleFonts.outfit(textStyle: textTheme.bodyMedium),
    bodySmall: GoogleFonts.outfit(textStyle: textTheme.bodySmall),
    labelLarge: GoogleFonts.outfit(textStyle: textTheme.labelLarge),
    labelMedium: GoogleFonts.outfit(textStyle: textTheme.labelMedium),
    labelSmall: GoogleFonts.outfit(textStyle: textTheme.labelSmall),
  );
}

List<PlatformMenu> _buildMacMenus(GoRouter router) {
  return [
    PlatformMenu(
      label: 'Beariscope',
      menus: [
        PlatformMenuItem(
          label: 'About Beariscope',
          onSelected: () => router.push('/settings/about'),
        ),
        PlatformMenuItem(
          label: 'Settings',
          shortcut: const SingleActivator(LogicalKeyboardKey.comma, meta: true),
          onSelected: () => router.push('/settings'),
        ),
        PlatformMenuItemGroup(
          members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.servicesSubmenu,
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hideOtherApplications,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.showAllApplications,
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
          ],
        ),
      ],
    ),
    PlatformMenu(
      label: 'View',
      menus: [
        PlatformProvidedMenuItem(
          type: PlatformProvidedMenuItemType.toggleFullScreen,
        ),
      ],
    ),
    PlatformMenu(
      label: 'Window',
      menus: [
        PlatformMenuItemGroup(
          members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.minimizeWindow,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.zoomWindow,
            ),
          ],
        ),
        PlatformProvidedMenuItem(
          type: PlatformProvidedMenuItemType.arrangeWindowsInFront,
        ),
      ],
    ),
  ];
}
