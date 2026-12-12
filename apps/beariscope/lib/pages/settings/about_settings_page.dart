import 'package:beariscope/providers/tba_preferences_provider.dart';
import 'package:ui/bearings_icons.dart';
import 'package:ui/widgets/bearings_setting_group.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:services/release/release_info.dart';
import 'package:url_launcher/url_launcher.dart';

class AboutSettingsPage extends ConsumerWidget {
  const AboutSettingsPage({super.key});

  Future<void> _launchUrl(BuildContext context, Uri uri, String label) async {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not open $label')));
      }
    }
  }

  Future<void> _copyVersion(BuildContext context) async {
    try {
      final info = await PackageInfo.fromPlatform();
      await Clipboard.setData(ClipboardData(text: info.version));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Version copied')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not copy version')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          BearingsSettingGroup(
            title: 'App',
            children: [
              ListTile(
                title: const Text('Version'),
                trailing: FutureBuilder<(PackageInfo, String)>(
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
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Text('Loading');
                    } else if (snapshot.hasError) {
                      return const Text('Error');
                    } else {
                      final (info, codename) = snapshot.data!;
                      final version = info.version;
                      if (codename.isEmpty || codename == 'Unknown') {
                        return Text(version);
                      }
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [Text('$version $codename')],
                      );
                    }
                  },
                ),
                onTap: () => _copyVersion(context),
              ),
              ListTile(
                title: const Text('Beariscope GitHub'),
                subtitle: const Text('Source code & other downloads'),
                trailing: const Icon(LucideIcons.externalLink),
                onTap: () => _launchUrl(
                  context,
                  Uri.parse('https://github.com/bear-metal-2046/bearings'),
                  'Beariscope GitHub',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BearingsSettingGroup(
            title: 'Data Sources',
            children: [
              ListTile(
                title: const Text('The Blue Alliance'),
                subtitle: const Text('Match schedule & team data'),
                trailing: const Icon(BearingsIcons.tbaArrowUpRight),
                onTap: () {
                  _launchUrl(
                    context,
                    ref.tbaWebsiteUri('/'),
                    'The Blue Alliance',
                  );
                },
              ),
              ListTile(
                title: const Text('FRC Nexus'),
                subtitle: const Text('Event pit & queue information'),
                trailing: const Icon(BearingsIcons.nexusArrowUpRight),
                onTap: () => _launchUrl(
                  context,
                  Uri.parse('https://frc.nexus'),
                  'FRC Nexus',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BearingsSettingGroup(
            title: 'Legal',
            children: [
              ListTile(
                title: const Text('Privacy Policy'),
                trailing: const Icon(LucideIcons.externalLink),
                onTap: () => _launchUrl(
                  context,
                  Uri.parse(
                    'https://bear-metal-2046.github.io/bearings/privacy-policy',
                  ),
                  'Privacy Policy',
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          BearingsSettingGroup(
            children: [
              const ListTile(title: Text('Made with ❤️ by Bear Metal')),
            ],
          ),
        ],
      ),
    );
  }
}
