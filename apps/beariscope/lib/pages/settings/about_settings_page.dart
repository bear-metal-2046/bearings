import 'package:beariscope/providers/tba_preferences_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:ui/widgets/bearings_setting_group.dart';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          const AppAboutSettingsGroup(appName: 'Beariscope'),
          const SizedBox(height: 16),
          BearingsSettingGroup(
            title: 'Data Sources',
            children: [
              ListTile(
                title: const Text('The Blue Alliance'),
                subtitle: const Text('Match schedule & team data'),
                trailing: const Icon(LucideIcons.externalLink),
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
                trailing: const Icon(LucideIcons.externalLink),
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
