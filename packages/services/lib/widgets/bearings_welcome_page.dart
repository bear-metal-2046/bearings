import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/post_sign_in_flow_provider.dart';
import 'package:url_launcher/url_launcher.dart';

class BearingsWelcomePage extends ConsumerWidget {
  const BearingsWelcomePage({
    super.key,
    required this.logo,
    required this.title,
    this.subtitle,
    this.enablePostSignInOnboarding = true,
    this.privacyPolicyUrl =
        'https://bear-metal-2046.github.io/bearings/privacy-policy',
  });

  final Widget logo;
  final String title;
  final String? subtitle;
  final bool enablePostSignInOnboarding;
  final String? privacyPolicyUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signingIn =
        ref.watch(authStatusProvider) == AuthStatus.authenticating;

    Future<void> signIn() async {
      final pending = ref.read(postSignInFlowPendingProvider.notifier);
      if (enablePostSignInOnboarding) {
        pending.setPending();
      }
      try {
        final auth = await ref.read(authProvider.future);
        final signedIn = await auth.login([
          'openid',
          'profile',
          'email',
          'offline_access',
          auth.config.audience,
        ]);
        if (!signedIn && context.mounted && enablePostSignInOnboarding) {
          pending.clearPending();
        }
      } catch (e) {
        if (!context.mounted) return;
        if (enablePostSignInOnboarding) {
          pending.clearPending();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sign in failed: $e'),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    }

    return Scaffold(
      body: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [
                logo,
                Column(
                  spacing: 4,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                IntrinsicWidth(
                  child: Column(
                    spacing: 8,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed: signingIn ? null : signIn,
                        icon: const Icon(LucideIcons.userKey),
                        label: Text(signingIn ? 'Signing in…' : 'Log In'),
                      ),
                      if (privacyPolicyUrl != null)
                        TextButton(
                          onPressed: () async {
                            final uri = Uri.parse(privacyPolicyUrl!);
                            if (await canLaunchUrl(uri)) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                          child: Text(
                            'Privacy Policy',
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 16,
            left: 0,
            right: 0,
            child: Center(
              child: FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const SizedBox.shrink();
                  }
                  final info = snapshot.data!;
                  return Text(
                    'v${info.version} (${info.buildNumber})',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
