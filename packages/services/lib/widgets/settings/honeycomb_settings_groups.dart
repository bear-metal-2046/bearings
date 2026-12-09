import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/connectivity_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/widgets/bearings_setting_group.dart';

class ServerConnectionSettingsGroup extends ConsumerStatefulWidget {
  const ServerConnectionSettingsGroup({super.key});

  @override
  ConsumerState<ServerConnectionSettingsGroup> createState() =>
      _ServerConnectionSettingsGroupState();
}

class _ServerConnectionSettingsGroupState
    extends ConsumerState<ServerConnectionSettingsGroup> {
  final TextEditingController _customHoneycombUrlController =
      TextEditingController();

  @override
  void dispose() {
    _customHoneycombUrlController.dispose();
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

  void _syncCustomUrlController(HoneycombEndpointSelection selection) {
    final desiredText = selection.customUrl ?? '';
    if (_customHoneycombUrlController.text == desiredText) return;

    _customHoneycombUrlController.value = TextEditingValue(
      text: desiredText,
      selection: TextSelection.collapsed(offset: desiredText.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final endpointSelection = ref.watch(honeycombEndpointPreferenceProvider);
    _syncCustomUrlController(endpointSelection);

    return BearingsSettingGroup(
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
                helperText:
                    'Enter the endpoint origin, such as https://example.com',
                errorText: _customUrlError(_customHoneycombUrlController.text),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) {
                if (endpointSelection.mode != HoneycombEndpointMode.custom) {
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
    );
  }
}

class GroveLocalDataSettingsGroup extends ConsumerStatefulWidget {
  const GroveLocalDataSettingsGroup({super.key});

  @override
  ConsumerState<GroveLocalDataSettingsGroup> createState() =>
      _GroveLocalDataSettingsGroupState();
}

class _GroveLocalDataSettingsGroupState
    extends ConsumerState<GroveLocalDataSettingsGroup> {
  bool _clearingGroveCache = false;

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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return BearingsSettingGroup(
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
    );
  }
}
