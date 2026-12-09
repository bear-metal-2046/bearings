import 'package:beariscope/providers/match_preview_layout_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ui/widgets/bearings_setting_group.dart';

final appIconProvider = NotifierProvider<AppIconNotifier, AppIcon>(
  AppIconNotifier.new,
);

enum AppIcon {
  appIcon(
    displayName: 'Default',
    iconName: null,
    assetPath: 'assets/icon/ios_previews/default',
  ),
  jester(
    displayName: 'Jester',
    iconName: 'Jester',
    assetPath: 'assets/icon/ios_previews/jester',
  ),
  throwback(
    displayName: 'Throwback',
    iconName: 'Throwback',
    assetPath: 'assets/icon/ios_previews/throwback',
  ),
  icon2046(
    displayName: '2046',
    iconName: '2046',
    assetPath: 'assets/icon/ios_previews/2046',
  );

  const AppIcon({
    required this.displayName,
    required this.iconName,
    required this.assetPath,
  });

  final String displayName;
  final String? iconName;
  final String assetPath;
}

class AppIconNotifier extends Notifier<AppIcon> {
  static const platform = MethodChannel('org.tahomarobotics.beariscope/icon');

  @override
  AppIcon build() {
    _loadAppIcon();
    return AppIcon.appIcon;
  }

  Future<void> _loadAppIcon() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIcon = prefs.getString('appIcon');

    if (savedIcon != null) {
      state = AppIcon.values.firstWhere(
        (icon) => icon.displayName == savedIcon,
        orElse: () => AppIcon.appIcon,
      );
    }
  }

  Future<void> setAppIcon(AppIcon icon) async {
    state = icon;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appIcon', icon.displayName);

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final targetIconName = icon.iconName ?? 'default';
        await platform.invokeMethod('changeIcon', {'iconName': targetIconName});
      } on PlatformException catch (e) {
        debugPrint("Failed to change icon: '${e.message}'.");
      }
    }
  }
}

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedAppIcon = ref.watch(appIconProvider);
    final matchPreviewLayout = ref.watch(matchPreviewLayoutProvider);

    return BearingsAppearanceSettingsPage(
      extraInterfaceTiles: [
        ListTile(
          leading: const Icon(LucideIcons.galleryHorizontal),
          title: const Text('Match Preview Scroll'),
          contentPadding: const EdgeInsets.all(16),
          trailing: DropdownMenu<MatchPreviewLayout>(
            requestFocusOnTap: false,
            initialSelection: matchPreviewLayout,
            inputDecorationTheme: const InputDecorationTheme(
              border: OutlineInputBorder(),
            ),
            onSelected: (layout) {
              if (layout != null) {
                ref
                    .read(matchPreviewLayoutProvider.notifier)
                    .setLayout(layout);
              }
            },
            dropdownMenuEntries: MatchPreviewLayout.values
                .map(
                  (layout) =>
                      DropdownMenuEntry(value: layout, label: layout.label),
                )
                .toList(),
          ),
        ),
      ],
      extraGroups: [
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
          BearingsSettingGroup(
            title: 'App Icon',
            children: AppIcon.values.map((icon) {
              return RadioListTile<AppIcon>(
                value: icon,
                groupValue: selectedAppIcon,
                contentPadding: const EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 6,
                  bottom: 6,
                ),
                onChanged: (AppIcon? newIcon) {
                  if (newIcon != null) {
                    ref.read(appIconProvider.notifier).setAppIcon(newIcon);
                  }
                },
                title: Row(
                  children: [
                    Text(icon.displayName),
                    const Spacer(),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      switchInCurve: Curves.easeInOut,
                      switchOutCurve: Curves.easeInOut,
                      transitionBuilder: (child, animation) {
                        return FadeTransition(opacity: animation, child: child);
                      },
                      child: Image.asset(
                        '${icon.assetPath}_${Theme.of(context).brightness == Brightness.dark ? 'dark' : 'light'}.png',
                        key: ValueKey(Theme.of(context).brightness),
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 64,
                              height: 64,
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHighest,
                              child: const Icon(
                                LucideIcons.fileQuestionMark,
                                size: 24,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    );
  }
}
