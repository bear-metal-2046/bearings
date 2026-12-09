import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

class AdminSettingsPage extends StatelessWidget {
  const AdminSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          BearingsSettingGroup(
            title: 'General',
            children: [
              ListTile(
                leading: const Icon(LucideIcons.circleUser),
                title: const Text('Account'),
                subtitle: const Text('Your Profile, Picture, Details'),
                onTap: () => context.push('/settings/account'),
              ),
              ListTile(
                leading: const Icon(LucideIcons.palette),
                title: const Text('Appearance'),
                subtitle: const Text('Theme, Accent Color'),
                onTap: () => context.push('/settings/appearance'),
              ),
              ListTile(
                leading: const Icon(LucideIcons.wrench),
                title: const Text('Advanced'),
                subtitle: const Text('Server Connection, Local Cache'),
                onTap: () => context.push('/settings/advanced'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BearingsSettingGroup(
            title: 'About',
            children: [
              ListTile(
                leading: const Icon(LucideIcons.info),
                title: const Text('About'),
                subtitle: const Text('Version, Source Code'),
                onTap: () => context.push('/settings/about'),
              ),
              ListTile(
                leading: const Icon(LucideIcons.scroll),
                title: const Text('Licenses'),
                subtitle: const Text('Licenses, Open Source'),
                onTap: () => context.push('/settings/licenses'),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class AdminAdvancedSettingsPage extends StatelessWidget {
  const AdminAdvancedSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Advanced')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: const [
          ServerConnectionSettingsGroup(),
          SizedBox(height: 16),
          GroveLocalDataSettingsGroup(),
          SizedBox(height: 16),
        ],
      ),
    );
  }
}

class AdminAboutSettingsPage extends StatelessWidget {
  const AdminAboutSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: const [
          AppAboutSettingsGroup(appName: 'Admin Control'),
          SizedBox(height: 16),
        ],
      ),
    );
  }
}
