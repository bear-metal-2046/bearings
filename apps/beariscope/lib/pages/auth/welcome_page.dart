import 'package:beariscope/providers/demo_sandbox_provider.dart';
import 'package:beariscope/providers/post_sign_in_flow_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:url_launcher/url_launcher.dart';

class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  bool _loadingDemo = false;

  Future<void> _signIn() async {
    final pending = ref.read(postSignInFlowPendingProvider.notifier);
    pending.setPending();
    try {
      final auth = await ref.read(authProvider.future);
      final signedIn = await auth.login([
        'openid',
        'profile',
        'email',
        'offline_access',
        'ORLhqJbHiTfgdF3Q8hqIbmdwT1wTkkP7',
      ]);
      if (!signedIn && mounted) pending.clearPending();
    } catch (e) {
      if (!mounted) return;
      pending.clearPending();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sign in failed: $e'),
          duration: const Duration(seconds: 8),
        ),
      );
    }
  }

  Future<void> _tryDemo() async {
    if (_loadingDemo) return;
    setState(() => _loadingDemo = true);
    try {
      await enterDemoSandbox(ref);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not start demo: $e'),
          duration: const Duration(seconds: 8),
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingDemo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signingIn =
        ref.watch(authStatusProvider) == AuthStatus.authenticating;
    final busy = signingIn || _loadingDemo;

    return Scaffold(
      body: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [
                SvgPicture.asset(
                  'assets/beariscope_head.svg',
                  height: 128,
                  colorFilter: ColorFilter.mode(
                    Theme.of(context).colorScheme.primary,
                    BlendMode.srcATop,
                  ),
                ),
                const Text(
                  'Welcome to Beariscope!',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                ),
                IntrinsicWidth(
                  child: Column(
                    spacing: 8,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed: busy ? null : _signIn,
                        icon: const Icon(LucideIcons.userKey),
                        label: Text(signingIn ? 'Signing in…' : 'Log In'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : _tryDemo,
                        icon: const Icon(LucideIcons.flaskConical),
                        label: Text(
                          _loadingDemo ? 'Loading demo…' : 'Try Demo',
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final uri = Uri.parse(
                            'https://bear-metal-2046.github.io/bearings/privacy-policy',
                          );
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
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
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
