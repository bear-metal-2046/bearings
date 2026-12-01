import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:bearimetric/data/scouting_store.dart';
import 'package:bearimetric/providers/app_provider.dart';
import 'package:bearimetric/providers/scouting_providers.dart';
import 'package:bearimetric/services/device_auth_service.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/gamepack_provider.dart';
import 'package:services/providers/permissions_provider.dart';

const String _signOutPassword = 'johnscout2046';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brightness = ref.watch(brightnessNotifierProvider);
    final colorScheme = ref.watch(colorSchemeNotifierProvider);
    final isDarkMode = brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          icon: const Icon(LucideIcons.x),
          onPressed: () {
            context.pop();
          },
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24.0),
        children: [
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outline,
                width: 2,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        isDarkMode ? LucideIcons.moon : LucideIcons.sun,
                        size: 32,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Theme',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isDarkMode
                                  ? 'Dark theme is currently active'
                                  : 'Light theme is currently active',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Switch(
                        value: isDarkMode,
                        onChanged: (value) {
                          ref
                              .read(brightnessNotifierProvider.notifier)
                              .changeBrightness(value);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Color Scheme',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AppColorScheme>(
                    initialValue: colorScheme,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: AppColorScheme.values
                        .map(
                          (scheme) => DropdownMenuItem<AppColorScheme>(
                            value: scheme,
                            child: Row(
                              children: [
                                Container(
                                  width: 16,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    color: scheme.seedColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(scheme.label),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (scheme) {
                      if (scheme == null) return;
                      ref
                          .read(colorSchemeNotifierProvider.notifier)
                          .changeColorScheme(scheme);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          ListTile(
            leading: const Icon(LucideIcons.link2Off),
            title: const Text('Deprovision Device'),
            subtitle: const Text('Remove stored credentials from this device'),
            onTap: () => _showPasswordDialog(
              context,
              ref,
              () => _showDeprovisionDialog(context, ref),
            ),
          ),

          ListTile(
            leading: const Icon(LucideIcons.trash2),
            title: const Text('Clear Downloaded Data'),
            subtitle: const Text(
              'Removes downloaded schedules, rosters, and GamePacks',
            ),
            onTap: () => _showPasswordDialog(
              context,
              ref,
              () => _showDeleteCacheDialog(context, ref),
            ),
          ),
          ListTile(
            leading: const Icon(LucideIcons.checkCheck),
            title: const Text('Clear Synced & Practice Records'),
            subtitle: const Text(
              'Removes already-uploaded match reports and practice records from device storage',
            ),
            onTap: () => _showClearSyncedDialog(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _showPasswordDialog(
    BuildContext context,
    WidgetRef ref,
    Function redirect,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => const _PasswordDialog(),
    );

    if (result == true && context.mounted) {
      redirect();
    }
  }

  Future<void> _showDeleteCacheDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Downloaded Data'),
        content: const Text(
          'Downloaded schedules, rosters, and GamePacks will need to be downloaded again. Local scouting answers and pending uploads are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (shouldDelete == true && context.mounted) {
      try {
        await ref.read(bearingsGroveProvider).cache.clearQuerySnapshots();
        ref
          ..invalidate(eventsProvider)
          ..invalidate(practiceScheduleProvider)
          ..invalidate(eventGamePackBindingProvider)
          ..invalidate(gamePackProvider)
          ..invalidate(competitionMatchesProvider)
          ..invalidate(groveAccessProvider);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Downloaded data cleared')),
          );
        }
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not clear downloaded data: $error')),
          );
        }
      }
    }
  }

  Future<void> _showClearSyncedDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Synced & Practice Records'),
        content: const Text(
          'Drafts, queued uploads, and records needing attention will be kept on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;
    try {
      final removed = await ref
          .read(scoutingStoreProvider)
          .clearSyncedAndPractice();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              removed == 0
                  ? 'No synced or practice records to clear.'
                  : 'Removed $removed record${removed == 1 ? '' : 's'} from device.',
            ),
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not clear records: $error')),
        );
      }
    }
  }

  Future<void> _showDeprovisionDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final shouldDeprovision = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deprovision Device'),
        content: const Text(
          'This will remove all stored credentials from this device. You will need to scan a new QR code from Beariscope to use Bearimetric again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Deprovision',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (shouldDeprovision ?? false) {
      final auth = await ref.read(deviceAuthServiceProvider.future);
      await auth.deprovision();
      if (context.mounted) {
        context.go('/provision');
      }
    }
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  void _verify() {
    if (_formKey.currentState?.validate() ?? false) {
      if (_passwordController.text == _signOutPassword) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _errorMessage = 'Incorrect password';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Verify Password'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                errorText: _errorMessage,
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Password is required';
                }
                return null;
              },
              onChanged: (_) {
                if (_errorMessage != null) {
                  setState(() {
                    _errorMessage = null;
                  });
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _verify, child: const Text('Verify')),
      ],
    );
  }
}
