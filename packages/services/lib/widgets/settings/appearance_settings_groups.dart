import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/appearance_provider.dart';
import 'package:ui/widgets/bearings_modal.dart';
import 'package:ui/widgets/bearings_setting_group.dart';

const bearingsAccentColors = <Color>[
  Colors.pink,
  Colors.red,
  Colors.orange,
  Colors.amber,
  Colors.lightGreenAccent,
  Colors.green,
  Colors.teal,
  Colors.cyanAccent,
  Colors.lightBlue,
  Colors.purpleAccent,
  Colors.deepPurple,
];

class ThemeModeSettingTile extends ConsumerWidget {
  const ThemeModeSettingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return ListTile(
      leading: const Icon(LucideIcons.sunMoon),
      title: const Text('Theme Mode'),
      contentPadding: const EdgeInsets.all(16),
      trailing: DropdownMenu<ThemeMode>(
        requestFocusOnTap: false,
        initialSelection: themeMode,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        onSelected: (ThemeMode? newMode) {
          if (newMode != null) {
            ref.read(themeModeProvider.notifier).setThemeMode(newMode);
          }
        },
        dropdownMenuEntries: const [
          DropdownMenuEntry(value: ThemeMode.system, label: 'System'),
          DropdownMenuEntry(value: ThemeMode.light, label: 'Light'),
          DropdownMenuEntry(value: ThemeMode.dark, label: 'Dark'),
        ],
      ),
    );
  }
}

class ThemeColorsSettingsGroup extends ConsumerWidget {
  const ThemeColorsSettingsGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedColor = ref.watch(accentColorProvider);
    final useMaterialColors = ref.watch(useMaterialColorsProvider);
    final supportsSystemColors = ref.watch(supportsSystemColorsProvider);
    final useSystemColors =
        supportsSystemColors &&
        ref.watch(themeColorSourceProvider) == ThemeColorSource.system;
    final systemColors = supportsSystemColors && useSystemColors
        ? ref.watch(systemColorSchemesProvider)
        : null;

    return BearingsSettingGroup(
      title: 'Colors',
      children: [
        SwitchListTile(
          title: const Text('Tint surfaces'),
          subtitle: const Text(
            'Add subtle shades of your accent color to backgrounds.',
          ),
          value: useMaterialColors,
          onChanged: (enabled) => ref
              .read(useMaterialColorsProvider.notifier)
              .setEnabled(enabled),
        ),
        if (supportsSystemColors)
          SwitchListTile(
            title: const Text('Use system colors'),
            subtitle: Text(
              systemColors != null &&
                      !systemColors.isLoading &&
                      systemColors.value == null
                  ? 'System colors unavailable. Using your custom accent.'
                  : 'Follow your device’s accent color.',
            ),
            value: useSystemColors,
            onChanged: (enabled) => ref
                .read(themeColorSourceProvider.notifier)
                .setSource(
                  enabled ? ThemeColorSource.system : ThemeColorSource.custom,
                ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: bearingsAccentColors.length + 1,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 48,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemBuilder: (context, index) {
              if (index == bearingsAccentColors.length) {
                return GestureDetector(
                  onTap: () async {
                    final newColor = await BearingsModal.show<Color>(
                      context,
                      useRootNavigator: true,
                      builder: (_) =>
                          _CustomColorModal(initialColor: selectedColor),
                    );
                    if (newColor != null) {
                      ref
                          .read(accentColorProvider.notifier)
                          .setColor(newColor);
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outline,
                        width: 2,
                      ),
                    ),
                    child: const Icon(LucideIcons.plus, size: 24),
                  ),
                );
              }

              final color = bearingsAccentColors[index];
              final isSelected =
                  !useSystemColors &&
                  color.toARGB32() == selectedColor.toARGB32();

              return GestureDetector(
                onTap: () {
                  ref.read(accentColorProvider.notifier).setColor(color);
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: isSelected
                        ? Border.all(
                            color: Theme.of(context).colorScheme.onSurface,
                            width: 2,
                          )
                        : null,
                  ),
                  child: isSelected
                      ? Icon(
                          LucideIcons.check,
                          color: Theme.of(context).colorScheme.onSurface,
                          size: 20,
                        )
                      : null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class BearingsAppearanceSettingsPage extends StatelessWidget {
  const BearingsAppearanceSettingsPage({
    super.key,
    this.extraInterfaceTiles = const [],
    this.extraGroups = const [],
  });

  final List<Widget> extraInterfaceTiles;
  final List<Widget> extraGroups;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          BearingsSettingGroup(
            title: 'Interface',
            children: [
              const ThemeModeSettingTile(),
              ...extraInterfaceTiles,
            ],
          ),
          const SizedBox(height: 16),
          const ThemeColorsSettingsGroup(),
          for (final group in extraGroups) ...[
            const SizedBox(height: 16),
            group,
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _CustomColorModal extends StatefulWidget {
  const _CustomColorModal({required this.initialColor});
  final Color initialColor;

  @override
  State<_CustomColorModal> createState() => _CustomColorModalState();
}

class _CustomColorModalState extends State<_CustomColorModal> {
  late Color _color = widget.initialColor;

  @override
  Widget build(BuildContext context) => BearingsModal(
    title: 'Custom Color',
    actions: const [],
    primaryAction: BearingsModalPrimaryAction(
      label: 'Select',
      icon: LucideIcons.check,
      onPressed: () => BearingsModal.complete(context, _color),
    ),
    content: ColorPicker(
      color: _color,
      onColorChanged: (color) => setState(() => _color = color),
      width: 44,
      height: 44,
      spacing: 3,
      runSpacing: 3,
      borderRadius: 22,
      wheelDiameter: 169,
      enableOpacity: false,
      showColorCode: false,
      pickersEnabled: const <ColorPickerType, bool>{
        ColorPickerType.both: false,
        ColorPickerType.primary: false,
        ColorPickerType.accent: false,
        ColorPickerType.bw: false,
        ColorPickerType.custom: false,
        ColorPickerType.wheel: true,
      },
    ),
  );
}
