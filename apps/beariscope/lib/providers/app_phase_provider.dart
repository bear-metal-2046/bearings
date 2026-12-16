import 'package:beariscope/providers/app_boot_provider.dart';
import 'package:beariscope/providers/post_sign_in_flow_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/demo_mode_provider.dart';

/// Top-level navigation phase of the app.
///
/// This is the single source of truth that drives GoRouter's redirect,
/// replacing the previous chain of individual provider checks.
enum AppPhase {
  /// Startup is restoring the account or attempting the first connection.
  splashing,

  /// Boot is complete and user is not authenticated.
  /// Shows the welcome / sign-up screen.
  loginRequired,

  /// User is authenticated but still needs post-sign-in onboarding
  /// (set real name, verify email, etc.).
  onboarding,

  /// Normal operation - user is authenticated and onboarding is done.
  ready,
}

/// Computes the current [AppPhase] from the underlying auth/boot/onboarding
/// state providers.
final appPhaseProvider = Provider<AppPhase>((ref) {
  final bootReady = ref.watch(appBootProvider).isReady;
  final isDemo = ref.watch(isDemoModeProvider);
  final authStatus = ref.watch(authStatusProvider);
  final pendingOnboarding = ref.watch(postSignInFlowPendingProvider);

  if (!bootReady) return AppPhase.splashing;
  if (isDemo) return AppPhase.ready;

  return switch ((authStatus, pendingOnboarding)) {
    (AuthStatus.unauthenticated || AuthStatus.authenticating, _) =>
      AppPhase.loginRequired,
    // Authenticated with pending onboarding
    (AuthStatus.authenticated, true) => AppPhase.onboarding,
    // Authenticated, no onboarding needed
    (AuthStatus.authenticated, false) => AppPhase.ready,
  };
});
