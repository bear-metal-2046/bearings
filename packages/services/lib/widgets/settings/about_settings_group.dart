import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:services/release/release_info.dart';
import 'package:ui/widgets/bearings_setting_group.dart';
import 'package:url_launcher/url_launcher.dart';

class AppAboutSettingsGroup extends StatelessWidget {
  const AppAboutSettingsGroup({
    super.key,
    required this.appName,
    this.repoUrl = 'https://github.com/bear-metal-2046/bearings',
    this.repoTitle,
  });

  final String appName;
  final String? repoUrl;
  final String? repoTitle;

  Future<void> _launchUrl(BuildContext context, Uri uri, String label) async {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open $label')));
    }
  }

  Future<void> _copyVersion(BuildContext context) async {
    try {
      final info = await PackageInfo.fromPlatform();
      await Clipboard.setData(ClipboardData(text: info.version));
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Version copied')));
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
  Widget build(BuildContext context) {
    final effectiveRepoTitle = repoTitle ?? '$appName GitHub';
    return BearingsSettingGroup(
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
        if (repoUrl != null)
          ListTile(
            title: Text(effectiveRepoTitle),
            subtitle: const Text('Source code & other downloads'),
            trailing: const Icon(LucideIcons.externalLink),
            onTap: () => _launchUrl(
              context,
              Uri.parse(repoUrl!),
              effectiveRepoTitle,
            ),
          ),
      ],
    );
  }
}
