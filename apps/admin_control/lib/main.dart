import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:admin_control/pages/admin_shell.dart';
import 'package:admin_control/pages/audit/audit_page.dart';
import 'package:admin_control/pages/roles/role_detail_page.dart';
import 'package:admin_control/pages/roles/roles_list_page.dart';
import 'package:admin_control/pages/settings/admin_settings_page.dart';
import 'package:admin_control/pages/users/user_detail_page.dart';
import 'package:admin_control/pages/users/users_list_page.dart';
import 'package:core/providers/device_info_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sharedPreferences = await SharedPreferences.getInstance();
  setUrlStrategy(PathUrlStrategy());

  await initializeHiveStorage();
  await initializeGroveStorage();

  if (PlatformUtils.isDesktop()) {
    setWindowMinSize(const Size(480, 600));
    setWindowMaxSize(Size.infinite);
    setWindowTitle('Admin Control');
  }

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPreferences),
        auth0ConfigProvider.overrideWith((ref) {
          return const Auth0Config(
            domain: 'bearmetal2046.us.auth0.com',
            clientId: '5o4nwQDVSX3wr4Iij1WEPrOmKxzhc83S',
            audience: 'ORLhqJbHiTfgdF3Q8hqIbmdwT1wTkkP7',
            redirectUris: {
              DeviceOS.ios: 'org.tahomarobotics.admincontrol://callback',
              DeviceOS.macos: 'org.tahomarobotics.admincontrol://callback',
              DeviceOS.android: 'org.tahomarobotics.admincontrol://callback',
              DeviceOS.web: 'https://admin.bearmet.al/auth.html',
              DeviceOS.windows: 'http://localhost:4000/auth',
              DeviceOS.linux: 'http://localhost:4000/auth',
            },
            storageKeyPrefix: 'admin_control_',
          );
        }),
      ],
      child: const AdminControlApp(),
    ),
  );
}

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(this.ref) {
    ref.listen(appPhaseProvider, (_, _) => notifyListeners());
    ref.listen(permissionCheckerProvider, (_, _) => notifyListeners());
  }

  final Ref ref;
}

String? _pendingAuditRoute(Uri uri) {
  final requested = uri.path == '/audit'
      ? uri
      : Uri.tryParse(uri.queryParameters['from'] ?? '');
  if (requested == null ||
      requested.hasAuthority ||
      requested.hasScheme ||
      requested.path != '/audit') {
    return null;
  }
  return requested.toString();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);

  final router = GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, _) =>
            const BearingsSplashScreen(logo: _AdminControlLogo()),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, _) => const BearingsWelcomePage(
          logo: _AdminControlLogo(),
          title: 'Bearings Admin Control',
          subtitle: 'Manage Auth0 users, roles, and permissions',
        ),
      ),
      GoRoute(
        path: '/post_sign_in_onboarding',
        builder: (_, state) => PostSignInOnboardingPage(
          completeRoute: _pendingAuditRoute(state.uri) ?? '/roles',
        ),
      ),
      ShellRoute(
        builder: (_, _, child) => AdminShell(child: child),
        routes: [
          GoRoute(
            path: '/audit',
            pageBuilder: (_, state) => NoTransitionPage(
              child: AuditPage(
                key: ValueKey(state.uri),
                entityType: state.uri.queryParameters['type'],
                entityId: state.uri.queryParameters['entityId'],
              ),
            ),
          ),
          GoRoute(
            path: '/roles',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: RolesListPage()),
            routes: [
              GoRoute(
                path: ':roleId',
                builder: (_, state) => RoleDetailPage(
                  roleId: Uri.decodeComponent(state.pathParameters['roleId']!),
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/users',
            pageBuilder: (_, _) =>
                const NoTransitionPage(child: UsersListPage()),
            routes: [
              GoRoute(
                path: ':userId',
                builder: (_, state) => UserDetailPage(
                  userId: Uri.decodeComponent(state.pathParameters['userId']!),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => const AdminSettingsPage(),
        routes: [
          GoRoute(
            path: 'account',
            builder: (_, _) => const AccountSettingsPage(),
          ),
          GoRoute(
            path: 'appearance',
            builder: (_, _) => const BearingsAppearanceSettingsPage(),
          ),
          GoRoute(
            path: 'advanced',
            builder: (_, _) => const AdminAdvancedSettingsPage(),
          ),
          GoRoute(
            path: 'about',
            builder: (_, _) => const AdminAboutSettingsPage(),
          ),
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
                    applicationName: 'Admin Control',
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

      final phaseRedirect = switch (phase) {
        AppPhase.splashing => location == '/splash' ? null : '/splash',
        AppPhase.loginRequired => location == '/welcome' ? null : '/welcome',
        AppPhase.onboarding =>
          location == '/post_sign_in_onboarding'
              ? null
              : '/post_sign_in_onboarding',
        AppPhase.ready => null,
      };
      final pendingAudit = _pendingAuditRoute(state.uri);
      if (phaseRedirect != null) {
        return Uri(
          path: phaseRedirect,
          queryParameters: {'from': ?pendingAudit},
        ).toString();
      }

      final checker = ref.read(permissionCheckerProvider);
      final auditOnly =
          checker?.hasPermission(PermissionKey.auditRead) == true &&
          checker?.canOpenUsersAndRoles != true;
      if (auditOnly &&
          (location.startsWith('/roles') || location.startsWith('/users'))) {
        return '/audit';
      }

      if (phase == AppPhase.ready &&
          (location == '/' ||
              location == '/splash' ||
              location == '/welcome' ||
              location == '/post_sign_in_onboarding')) {
        return pendingAudit ?? (auditOnly ? '/audit' : '/roles');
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

class AdminControlApp extends ConsumerStatefulWidget {
  const AdminControlApp({super.key});

  @override
  ConsumerState<AdminControlApp> createState() => _AdminControlAppState();
}

class _AdminControlAppState extends ConsumerState<AdminControlApp>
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
      theme: createBearingsTheme(colorSchemes.light),
      darkTheme: createBearingsTheme(colorSchemes.dark),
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

class _AdminControlLogo extends StatelessWidget {
  const _AdminControlLogo();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Icon(
        LucideIcons.shieldCheck,
        size: 48,
        color: colorScheme.onPrimaryContainer,
      ),
    );
  }
}

List<PlatformMenu> _buildMacMenus(GoRouter router) {
  return [
    PlatformMenu(
      label: 'Admin Control',
      menus: [
        PlatformMenuItem(
          label: 'About Admin Control',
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
