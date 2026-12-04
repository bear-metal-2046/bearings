import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';

class GamePackTeamReports extends ConsumerWidget {
  const GamePackTeamReports({
    super.key,
    required this.event,
    required this.team,
    required this.release,
    required this.kinds,
    this.notesOnly = false,
  });

  final String event;
  final String team;
  final GamePack release;
  final Set<GamePackFormKind> kinds;
  final bool notesOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final definition = release.definition;
    final forms = {
      for (final form in definition.forms.where(
        (form) => kinds.contains(form.kind),
      ))
        form.id: form,
    };
    final scouts = ref.watch(scoutRosterProvider).value ?? const <Scout>[];
    final scoutNames = {for (final scout in scouts) scout.uuid: scout.name};
    return ref
        .watch(activeGamePackReportsProvider(event))
        .when(
          loading: () => const Center(child: BearingsSpinner()),
          error: (error, _) => BearingsStatusView(
            icon: LucideIcons.circleAlert,
            title: 'Reports unavailable',
            subtitle: '$error',
          ),
          data: (active) {
            final matching =
                active
                    .where(
                      (row) =>
                          row.team?.id == team &&
                          row.gamePack.id == release.id &&
                          forms.containsKey(row.formId),
                    )
                    .toList()
                  ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
            final cards = <Widget>[];
            for (final row in matching) {
              final form = forms[row.formId]!;
              final noteFields =
                  notesOnly &&
                      (form.kind == GamePackFormKind.match ||
                          form.kind == GamePackFormKind.pit)
                  ? form.controls
                        .where(
                          (control) =>
                              control.type == GamePackControlType.multiline,
                        )
                        .map((control) => control.field)
                        .toSet()
                  : null;
              if (noteFields != null &&
                  !noteFields.any(
                    (field) =>
                        row.answers[field] is String &&
                        (row.answers[field] as String).trim().isNotEmpty,
                  )) {
                continue;
              }
              cards.add(
                GamePackReportCard(
                  report: row,
                  release: release,
                  fields: noteFields,
                  scoutName: row.scout == null
                      ? null
                      : scoutNames[row.scout!.id],
                ),
              );
            }
            if (cards.isEmpty) {
              return const BearingsStatusView(
                icon: LucideIcons.fileText,
                title: 'No reports recorded',
              );
            }
            return BearingsCardList(children: cards);
          },
        );
  }
}

class GamePackReportCard extends StatelessWidget {
  const GamePackReportCard({
    super.key,
    required this.report,
    required this.release,
    this.fields,
    this.actions = const [],
    this.scoutName,
  });

  final GamePackReport report;
  final GamePack release;
  final Set<String>? fields;
  final List<Widget> actions;
  final String? scoutName;

  @override
  Widget build(BuildContext context) {
    final row = report;
    final definition = release.definition;
    final form = definition.formById(row.formId);
    final values = row.isRetraction
        ? const <String, GamePackValue>{}
        : definition.decodeAnswers(row.answers, formId: row.formId);
    final localTime = row.capturedAt.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final time =
        '${localizations.formatShortDate(localTime)} ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(localTime))}';
    return Card.outlined(
      child: ExpansionTile(
        key: PageStorageKey(('gamepack_report', row.id)),
        title: Text(
          [
            form.label,
            if (row.match != null) formatGamePackMatchKey(row.match!.id),
            if (row.team != null)
              'Team ${row.team!.id.replaceFirst('frc', '')}',
          ].join(' · '),
        ),
        subtitle: Text(
          [
            if (scoutName != null && scoutName!.isNotEmpty) scoutName!,
            if (row.isRetraction)
              'Retracted'
            else if (row.supersedes != null)
              'Correction',
            time,
          ].join(' · '),
        ),
        children: [
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(spacing: 8, runSpacing: 6, children: actions),
            ),
          if (row.reason case final reason?)
            ListTile(title: Text(reason), subtitle: const Text('Reason')),
          for (final control in form.controls)
            if (values.containsKey(control.field) &&
                (fields == null || fields!.contains(control.field)))
              ListTile(
                title: Text(definition.fieldById[control.field]!.label),
                subtitle: Text(formatGamePackValue(values[control.field]!)),
              ),
        ],
      ),
    );
  }
}
