import 'dart:async';

import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/providers/tba_preferences_provider.dart';
import 'package:core/core.dart' show firstMirroredTbaSeason, tbaSeason;
import 'package:ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:services/providers/connectivity_provider.dart';
import 'package:services/providers/grove_provider.dart';

class AdvancedSettingsPage extends ConsumerStatefulWidget {
  const AdvancedSettingsPage({super.key});

  @override
  ConsumerState<AdvancedSettingsPage> createState() =>
      _AdvancedSettingsPageState();
}

class _AdvancedSettingsPageState extends ConsumerState<AdvancedSettingsPage> {
  final TextEditingController _customHoneycombUrlController =
      TextEditingController();
  final TextEditingController _customEventKeyController =
      TextEditingController();
  bool _clearingGroveCache = false;

  @override
  void dispose() {
    _customHoneycombUrlController.dispose();
    _customEventKeyController.dispose();
    super.dispose();
  }

  String? _customUrlError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'Enter a custom endpoint URL.';
    }
    if (!isValidCustomHoneycombUrl(trimmed)) {
      return 'Enter a valid http/https origin, like https://example.com.';
    }
    return null;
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Event key set to $value')));
  }

  void _syncCustomUrlController(HoneycombEndpointSelection selection) {
    final desiredText = selection.customUrl ?? '';
    if (_customHoneycombUrlController.text == desiredText) return;

    _customHoneycombUrlController.value = TextEditingValue(
      text: desiredText,
      selection: TextSelection.collapsed(offset: desiredText.length),
    );
  }

  void _syncCustomEventKeyController(String eventKey) {
    if (_customEventKeyController.text == eventKey) return;

    _customEventKeyController.value = TextEditingValue(
      text: eventKey,
      selection: TextSelection.collapsed(offset: eventKey.length),
    );
  }

  Future<void> _clearGroveCache() async {
    setState(() => _clearingGroveCache = true);
    var message = 'Grove cache cleared.';
    try {
      await ref.read(bearingsGroveProvider).cache.clearQuerySnapshots();
    } catch (error) {
      debugPrint('Could not clear the Grove cache: $error');
      message = 'Could not clear the Grove cache.';
    }
    if (!mounted) return;
    setState(() => _clearingGroveCache = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final useBetaTbaWebsite = ref.watch(useBetaTbaWebsiteProvider);
    final endpointSelection = ref.watch(honeycombEndpointPreferenceProvider);
    final currentEventKey = ref.watch(currentEventProvider);
    final calendarYear = ref.watch(currentCalendarYearProvider);
    final seasonOverride = ref.watch(seasonOverrideProvider);
    final seasons = availableSeasons(calendarYear);
    _syncCustomUrlController(endpointSelection);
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
          BearingsSettingGroup(
            title: 'Server Connection',
            children: [
              RadioListTile<HoneycombEndpointMode>(
                value: HoneycombEndpointMode.azure,
                groupValue: endpointSelection.mode,
                title: const Text('Azure'),
                subtitle: const Text('Use the main Azure server'),
                onChanged: (_) => unawaited(
                  ref
                      .read(honeycombEndpointPreferenceProvider.notifier)
                      .setAzure(),
                ),
              ),
              RadioListTile<HoneycombEndpointMode>(
                value: HoneycombEndpointMode.custom,
                groupValue: endpointSelection.mode,
                title: const Text('Custom URL'),
                subtitle: const Text('Use a custom server'),
                onChanged: (_) => unawaited(
                  ref
                      .read(honeycombEndpointPreferenceProvider.notifier)
                      .setCustomUrl(_customHoneycombUrlController.text),
                ),
              ),
              if (endpointSelection.mode == HoneycombEndpointMode.custom)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: TextField(
                    controller: _customHoneycombUrlController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: 'Custom URL',
                      helperText: 'Enter the endpoint origin, such as https://example.com',
                      errorText: _customUrlError(
                        _customHoneycombUrlController.text,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (value) {
                      if (endpointSelection.mode !=
                          HoneycombEndpointMode.custom) {
                        return;
                      }
                      unawaited(
                        ref
                            .read(honeycombEndpointPreferenceProvider.notifier)
                            .setCustomUrl(value),
                      );
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          BearingsSettingGroup(
            title: 'Local Data',
            children: [
              ListTile(
                leading: const Icon(LucideIcons.trash2),
                title: const Text('Clear Grove cache'),
                subtitle: const Text(
                  'Remove downloaded data from this device. Drafts and pending edits are kept.',
                ),
                onTap: _clearingGroveCache ? null : _clearGroveCache,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
