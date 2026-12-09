import 'dart:async';

import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/providers/tba_preferences_provider.dart';
import 'package:core/core.dart' show firstMirroredTbaSeason, tbaSeason;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

class AdvancedSettingsPage extends ConsumerStatefulWidget {
  const AdvancedSettingsPage({super.key});

  @override
  ConsumerState<AdvancedSettingsPage> createState() =>
      _AdvancedSettingsPageState();
}

class _AdvancedSettingsPageState extends ConsumerState<AdvancedSettingsPage> {
  final TextEditingController _customEventKeyController =
      TextEditingController();

  @override
  void dispose() {
    _customEventKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveCustomEventKey() async {
    final value = _customEventKeyController.text.trim();
    if (value.isEmpty) return;
    final calendarYear = ref.read(currentCalendarYearProvider);
    final eventSeason = tbaSeason(value);
    if (eventSeason != null &&
        eventSeason >= firstMirroredTbaSeason &&
        eventSeason <= calendarYear + 1) {
      await ref
          .read(seasonOverrideProvider.notifier)
          .setSeasonOverride(eventSeason == calendarYear ? null : eventSeason);
    }
    await ref.read(currentEventProvider.notifier).setEventKey(value);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Event key set to $value')));
  }

  void _syncCustomEventKeyController(String eventKey) {
    if (_customEventKeyController.text == eventKey) return;

    _customEventKeyController.value = TextEditingValue(
      text: eventKey,
      selection: TextSelection.collapsed(offset: eventKey.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final useBetaTbaWebsite = ref.watch(useBetaTbaWebsiteProvider);
    final currentEventKey = ref.watch(currentEventProvider);
    final calendarYear = ref.watch(currentCalendarYearProvider);
    final seasonOverride = ref.watch(seasonOverrideProvider);
    final seasons = availableSeasons(calendarYear);
    _syncCustomEventKeyController(currentEventKey);

    return Scaffold(
      appBar: AppBar(title: const Text('Advanced')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          BearingsSettingGroup(
            title: 'External Links',
            children: [
              SwitchListTile(
                secondary: const Icon(LucideIcons.flaskConical),
                title: const Text('Use beta TBA website'),
                subtitle: const Text(
                  'Use The Blue Alliance\'s beta redesign for in-app links',
                ),
                value: useBetaTbaWebsite,
                onChanged: (value) => ref
                    .read(useBetaTbaWebsiteProvider.notifier)
                    .setUseBetaTbaWebsite(value),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BearingsSettingGroup(
            title: 'Season & Event',
            children: [
              BearingsPopupMenu(
                menuChildren: [
                  BearingsMenuItem(
                    selected: seasonOverride == null,
                    onPressed: () => unawaited(
                      ref
                          .read(seasonOverrideProvider.notifier)
                          .setSeasonOverride(null),
                    ),
                    child: Text('Auto ($calendarYear)'),
                  ),
                  for (final year in seasons)
                    BearingsMenuItem(
                      selected: seasonOverride == year,
                      onPressed: () => unawaited(
                        ref
                            .read(seasonOverrideProvider.notifier)
                            .setSeasonOverride(year),
                      ),
                      child: Text('$year'),
                    ),
                ],
                triggerBuilder: (context, controller, focusNode) {
                  final theme = Theme.of(context);
                  final label = seasonOverride == null
                      ? 'Auto ($calendarYear)'
                      : '$seasonOverride';
                  return ListTile(
                    focusNode: focusNode,
                    leading: const Icon(LucideIcons.calendarRange),
                    title: const Text('Active season'),
                    subtitle: const Text(
                      'View past seasons (2026+) or prep next season',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Icon(
                          LucideIcons.chevronsUpDown,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                    onTap: () => controller.isOpen
                        ? controller.close()
                        : controller.open(),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customEventKeyController,
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.done,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          icon: Icon(LucideIcons.calendar),
                          labelText: 'Custom event key',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => unawaited(_saveCustomEventKey()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.tonal(
                      onPressed: () => unawaited(_saveCustomEventKey()),
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const ServerConnectionSettingsGroup(),
          const SizedBox(height: 16),
          const GroveLocalDataSettingsGroup(),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
