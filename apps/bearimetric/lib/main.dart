import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:bearimetric/data/local_data.dart';
import 'package:bearimetric/pages/flow/config_page.dart';
import 'package:bearimetric/pages/flow/match_select_page.dart';
import 'package:bearimetric/pages/flow/scout_page.dart';
import 'package:bearimetric/pages/flow/scouting_shell.dart';
import 'package:bearimetric/pages/flow/settings_page.dart';
import 'package:bearimetric/pages/flow/strat_shell.dart';
import 'package:bearimetric/pages/flow/resume_session_page.dart';
import 'package:bearimetric/pages/match_page.dart';
import 'package:bearimetric/pages/provisioning_page.dart';
import 'package:bearimetric/pages/splash_screen.dart';
import 'package:bearimetric/pages/strat.dart';
import 'package:bearimetric/providers/app_provider.dart';
import 'package:bearimetric/providers/resume_session_controller.dart';
import 'package:bearimetric/services/device_auth_service.dart';
import 'package:bearimetric/services/scout_upload_service.dart';
import 'package:services/providers/api_provider.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/connectivity_provider.dart';
import 'package:ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadStorage();
  runApp(
    ProviderScope(
      overrides: [
        // use client_credentials token instead of PKCE user auth.
        honeycombClientProvider.overrideWith((ref) {
          return HoneycombClient(
            ref,
            tokenOverride: () async {
              final deviceAuth = await ref.read(
                deviceAuthServiceProvider.future,
              );
              return deviceAuth.getAccessToken();
            },
          );
        }),
      ],
      child: const MyApp(),
    ),
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final authStatus = ref.watch(authStatusProvider.notifier);
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: authStatus,
    routes: [
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/provision',
        builder: (context, state) => const ProvisioningPage(),
      ),
      GoRoute(
        path: '/config',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: ConfigPage()),
        routes: [
          GoRoute(
            path: 'settings',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: SettingsPage()),
          ),
        ],
      ),
      GoRoute(
        path: '/resume-check',
        builder: (context, state) => const ResumeSessionPage(),
      ),
      GoRoute(
        path: '/scout',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: ScoutPage()),
      ),
      GoRoute(
        path: '/match-select',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: MatchSelectPage()),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return ScoutingShell(child: child);
        },
        routes: [
          GoRoute(
            path: '/match/auto',
            pageBuilder: (context, state) => NoTransitionPage<void>(
              key: state.pageKey,
              child: const MatchPage(index: 0),
            ),
          ),
          GoRoute(
            path: '/match/tele',
            pageBuilder: (context, state) => NoTransitionPage<void>(
              key: state.pageKey,
              child: const MatchPage(index: 1),
            ),
          ),
          GoRoute(
            path: '/match/end',
            pageBuilder: (context, state) => NoTransitionPage<void>(
              key: state.pageKey,
              child: const MatchPage(index: 2),
            ),
          ),
        ],
      ),
      ShellRoute(
        builder: (context, state, child) {
          return StratShell(child: child);
        },
        routes: [
          GoRoute(
            path: '/strat',
            builder: (context, state) => const StratPage(),
          ),
        ],
      ),
    ],
    redirect: (context, state) {
      final auth = ref.read(authStatusProvider);
      final location = state.matchedLocation;

      // splash while authing
      if (auth == AuthStatus.authenticating) {
        return location == '/splash' ? null : '/splash';
      }

      // go to provision page if device is not provisioned
      if (auth == AuthStatus.unauthenticated) {
        return location == '/provision' ? null : '/provision';
      }

      // if on provision/splash and authed then go to config
      if (auth == AuthStatus.authenticated) {
        if (location == '/' ||
            location == '/provision' ||
            location == '/splash') {
          return '/resume-check';
        }
      }

      return null;
    },
  );
});

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  ProviderSubscription<AsyncValue<bool>>? _connectivitySubscription;
  bool? _wasOnline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(authStatusProvider.notifier).setStatus(AuthStatus.authenticating);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final service = await ref.read(deviceAuthServiceProvider.future);
      await service.initialize();
    });
    _connectivitySubscription = ref.listenManual<AsyncValue<bool>>(
      connectivityProvider,
      (previous, next) {
        final currentOnline = next.value;
        final previousOnline = previous?.value ?? _wasOnline;
        _wasOnline = currentOnline;
        if (currentOnline == true && previousOnline != true) {
          unawaited(ref.read(scoutUploadServiceProvider).drainIfOnline());
        }
      },
      fireImmediately: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(ref.read(resumeSessionControllerProvider).saveNow());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final usePapyrusFont = ref.watch(papyrusFontProvider);
    final colorScheme = ref.watch(colorSchemeNotifierProvider);
    final brightness = ref.watch(brightnessNotifierProvider);

    return MaterialApp.router(
      title: 'Bearimetric',
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          FlutterMaterialScope(child: child ?? const SizedBox.shrink()),
      theme: ThemeData(
        fontFamily: usePapyrusFont
            ? 'Papyrus'
            : GoogleFonts.googleSansFlex().fontFamily,
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: colorScheme.seedColor,
          brightness: brightness,
        ),
      ),
    );
  }
}
