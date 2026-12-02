import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/connectivity_provider.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/widgets/bearings_modal.dart';

extension on GroveConnectionState {
  String get label => switch (this) {
    GroveConnectionState.connected => 'Connected',
    GroveConnectionState.connecting => 'Connecting…',
    GroveConnectionState.reconnecting => 'Reconnecting…',
    GroveConnectionState.disconnected => 'Offline',
    GroveConnectionState.signInRequired => 'Sign-in required',
  };

  IconData get icon => switch (this) {
    GroveConnectionState.connected => LucideIcons.cloud,
    GroveConnectionState.connecting ||
    GroveConnectionState.reconnecting => LucideIcons.loaderCircle,
    GroveConnectionState.disconnected => LucideIcons.cloudOff,
    GroveConnectionState.signInRequired => LucideIcons.lock,
  };
}

class ServerConnectionButton extends ConsumerWidget {
  const ServerConnectionButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDemo = ref.watch(isDemoModeProvider);
    if (isDemo) {
      return IconButton(
        tooltip: 'Demo sandbox (local)',
        icon: Icon(
          LucideIcons.flaskConical,
          size: 18,
          color: Theme.of(context).colorScheme.primary,
        ),
        onPressed: () => BearingsModal.show<void>(
          context,
          builder: (_) => const _DemoConnectionModal(),
        ),
      );
    }

    final state =
        ref.watch(honeycombConnectionProvider).value ??
        GroveConnectionState.connecting;
    return IconButton(
      tooltip: state.label,
      icon: Icon(state.icon, size: 18),
      onPressed: () => BearingsModal.show<void>(
        context,
        builder: (_) => const _ServerConnectionModal(),
      ),
    );
  }
}

class _DemoConnectionModal extends ConsumerWidget {
  const _DemoConnectionModal();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(demoModeProvider).snapshot;
    return BearingsModal(
      title: 'Demo sandbox',
      actions: [
        BearingsModalAction(
          icon: LucideIcons.rotateCcw,
          label: 'Reset data',
          onPressed: () {
            ref.read(demoModeProvider.notifier).reset();
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Demo data reset to snapshot.')),
            );
          },
        ),
      ],
      primaryAction: BearingsModalPrimaryAction(
        icon: LucideIcons.logOut,
        label: 'Exit demo',
        onPressed: () {
          Navigator.of(context).pop();
          ref.read(demoModeProvider.notifier).exit();
        },
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Mode'),
            subtitle: Text('Local in-memory Grove sandbox (no server)'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bundled dataset'),
            subtitle: Text(
              snapshot == null
                  ? 'Unknown'
                  : '2026 Newton Division (${snapshot.eventKey})',
            ),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Persistence'),
            subtitle: Text(
              'All edits stay in memory and reset when you tap Reset data or close the app.',
            ),
          ),
        ],
      ),
    );
  }
}

class _ServerConnectionModal extends ConsumerWidget {
  const _ServerConnectionModal();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(honeycombConnectionProvider).value;
    final details = ref.watch(honeycombConnectionInfoProvider).value;
    final endpoint = ref.watch(honeycombEndpointPreferenceProvider).baseUrl;
    final reply = details?.lastReplyAt?.toLocal();
    final lastReply = reply == null
        ? 'No reply yet'
        : '${MaterialLocalizations.of(context).formatShortDate(reply)} · '
              '${TimeOfDay.fromDateTime(reply).format(context)}';

    return BearingsModal(
      title: 'Server connection',
      actions: const [],
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Status'),
            subtitle: Text(
              (details?.state ?? state ?? GroveConnectionState.connecting)
                  .label,
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Server URL'),
            subtitle: SelectableText(endpoint),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Last reply'),
            subtitle: Text(lastReply),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Last failure'),
            subtitle: Text(details?.lastFailure?.message ?? 'None recorded'),
          ),
        ],
      ),
    );
  }
}
