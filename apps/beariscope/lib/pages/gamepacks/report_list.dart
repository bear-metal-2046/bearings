import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';

enum ReportSortOrder {
  oldestToNewest('Oldest to newest'),
  newestToOldest('Newest to oldest');

  const ReportSortOrder(this.label);

  final String label;
}

// What the notes filter menu is currently showing.
class NoteFilterState {
  const NoteFilterState({
    this.sources = const <GamePackFormKind>{},
    this.sortOrder = ReportSortOrder.newestToOldest,
  });

  final Set<GamePackFormKind> sources;
  final ReportSortOrder sortOrder;

  bool get isActive =>
      sources.isNotEmpty || sortOrder != ReportSortOrder.newestToOldest;
}

class GamePackTeamReports extends ConsumerWidget {
  const GamePackTeamReports({
    super.key,
    required this.event,
    required this.team,
    required this.release,
    required this.kinds,
    this.notesOnly = false,
    this.sourceFilter = const <GamePackFormKind>{},
    this.sortOrder = ReportSortOrder.newestToOldest,
  });

  final String event;
  final String team;
  final GamePack release;
  final Set<GamePackFormKind> kinds;
  final bool notesOnly;
  final Set<GamePackFormKind> sourceFilter;
  final ReportSortOrder sortOrder;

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
                    // Hides note sources the user did not select.
                    .where(
                      (row) =>
                          sourceFilter.isEmpty ||
                          sourceFilter.contains(forms[row.formId]?.kind),
                    )
                    .toList()
                  ..sort((a, b) {
                    final byTime = a.capturedAt.compareTo(b.capturedAt);
                    // Same-time notes keep a steady order.
                    final chronological = byTime == 0
                        ? a.id.compareTo(b.id)
                        : byTime;
                    return switch (sortOrder) {
                      ReportSortOrder.oldestToNewest => chronological,
                      ReportSortOrder.newestToOldest => -chronological,
                    };
                  });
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
            return cards.isEmpty
                ? BearingsStatusView(
                    icon: LucideIcons.fileText,
                    title: sourceFilter.isEmpty
                        ? 'No reports recorded'
                        : 'No notes for this source',
                  )
                : BearingsCardList(children: cards);
          },
        );
  }
}

//Source and date choices for the notes list, shown as one small icon.
class NoteFilterMenu extends StatelessWidget {
  const NoteFilterMenu({
    super.key,
    required this.availableSources,
    required this.filter,
    required this.onChanged,
  });

  final Set<GamePackFormKind> availableSources;
  final NoteFilterState filter;
  final ValueChanged<NoteFilterState> onChanged;

  @override
  Widget build(BuildContext context) {
    final sources = availableSources.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return BearingsPopupMenu.icon(
      icon: Icon(
        filter.isActive ? LucideIcons.listFilterPlus : LucideIcons.listFilter,
      ),
      tooltip: 'Filter notes',
      menuChildren: [
        const BearingsMenuItem(onPressed: null, child: Text('Source')),
        BearingsMenuItem(
          selected: filter.sources.isEmpty,
          onPressed: () =>
              onChanged(NoteFilterState(sortOrder: filter.sortOrder)),
          child: const Text('All sources'),
        ),
        for (final source in sources)
          BearingsMenuItem(
            selected: filter.sources.contains(source),
            onPressed: () {
              final next = {...filter.sources};
              if (!next.remove(source)) next.add(source);
              // Picking every source is the same as all sources.
              if (next.length == sources.length) next.clear();
              onChanged(
                NoteFilterState(
                  sources: Set.unmodifiable(next),
                  sortOrder: filter.sortOrder,
                ),
              );
            },
            child: Text(source.label),
          ),
        const Divider(height: 16),
        const BearingsMenuItem(onPressed: null, child: Text('Sort')),
        for (final order in ReportSortOrder.values)
          BearingsMenuItem(
            selected: filter.sortOrder == order,
            onPressed: () => onChanged(
              NoteFilterState(sources: filter.sources, sortOrder: order),
            ),
            child: Text(order.label),
          ),
      ],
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
