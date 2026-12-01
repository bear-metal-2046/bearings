import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:ui/ui.dart';

import 'report_list.dart';
import 'report_page.dart';

class GamePackMatchNotesPage extends ConsumerWidget {
  const GamePackMatchNotesPage({
    super.key,
    required this.match,
    required this.release,
  });

  final CompetitionMatch match;
  final GamePack release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = release.definition.formFor(GamePackFormKind.notes);
    if (form == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Match notes')),
        body: const BearingsStatusView(
          icon: LucideIcons.fileText,
          title: 'Notes unavailable',
          subtitle: 'This GamePack does not include a field notes form.',
        ),
      );
    }
    final canRead =
        ref.watch(permissionCheckerProvider)?.canReadGamePackAnalysis == true;
    final history = canRead
        ? ref.watch(activeGamePackReportsProvider(match.event.id))
        : const AsyncData(<GamePackReport>[]);
    final recorded = (history.value ?? const <GamePackReport>[])
        .where(
          (row) =>
              row.gamePack.id == release.id &&
              row.match?.id == match.id &&
              row.formId == form.id,
        )
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Match notes')),
      body: BearingsCardList(
        children: [
          for (final (label, alliance) in [
            ('Red alliance', match.red),
            ('Blue alliance', match.blue),
          ])
            if (alliance != null && alliance.teams.isNotEmpty) ...[
              Text(label, style: Theme.of(context).textTheme.titleMedium),
              for (final team in alliance.teams)
                BearingsCard(
                  title: 'Team ${team.id.replaceFirst('frc', '')}',
                  trailing: const Icon(LucideIcons.messageSquarePlus),
                  onTap: () async {
                    final saved = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => GamePackReportPage(
                          title: 'Notes · ${team.id.replaceFirst('frc', '')}',
                          event: match.event.id,
                          release: release,
                          kind: form.kind,
                          match: match.id,
                          team: team.id,
                        ),
                      ),
                    );
                    if (saved == true && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Note saved')),
                      );
                    }
                  },
                ),
            ],
          if (recorded.isNotEmpty) ...[
            Text(
              'Recorded notes',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final row in recorded)
              GamePackReportCard(report: row, release: release),
          ],
        ],
      ),
    );
  }
}
