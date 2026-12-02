import 'package:ui/widgets/bearings_card.dart';
import 'package:ui/widgets/bearings_status_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:services/providers/device_credentials_provider.dart';
import 'package:ui/widgets/bearings_spinner.dart';
import 'package:ui/widgets/text_divider.dart';

class DeviceProvisioningPage extends ConsumerWidget {
  const DeviceProvisioningPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isDemoModeProvider)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Provision Device')),
        body: BearingsStatusView(
          icon: LucideIcons.flaskConical,
          title: 'Unavailable in demo mode',
          subtitle:
              'Sign in with a team account to generate Bearimetric device provisioning codes.',
        ),
      );
    }

    final credentialsAsync = ref.watch(deviceCredentialsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Provision Device')),
      body: credentialsAsync.when(
        loading: () => const Center(child: BearingsSpinner()),
        error: (error, _) => BearingsStatusView(
          icon: LucideIcons.circleAlert,
          iconColor: Theme.of(context).colorScheme.error,
          title: 'Could not load device credentials',
          subtitle: error.toString(),
          action: FilledButton.icon(
            onPressed: () => ref.invalidate(deviceCredentialsProvider),
            icon: const Icon(LucideIcons.rotateCw),
            label: const Text('Retry'),
          ),
        ),
        data: (credentials) {
          final qrPayload = credentials.toQrPayload();
          final colorScheme = Theme.of(context).colorScheme;

          return BearingsCardList(
            children: [
              Column(
                children: [
                  Text(
                    'Scan this QR code with a Bearimetric device to provision it.',
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'All devices share the same credentials. Keep this screen private.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
              const SizedBox(height: 0),
              Center(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: colorScheme.shadow.withAlpha(40),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: QrImageView(
                    data: qrPayload,
                    version: QrVersions.auto,
                    size: 280,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
              ),
              const TextDivider(),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: qrPayload));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied to clipboard')),
                    );
                  }
                },
                icon: const Icon(LucideIcons.copy),
                label: Text('Copy Provisioning Code'),
              ),
            ],
          );
        },
      ),
    );
  }
}
