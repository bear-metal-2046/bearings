import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';

typedef _Note = ({GamePackReport row, Set<String>? fields});

// Notes tab: pull the written parts out of match/pit reports, then let the
// user filter by the form they came from and flip the date order.
class GamePackTeamReports extends ConsumerStatefulWidget {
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
  ConsumerState<GamePackTeamReports> createState() =>
      _GamePackTeamReportsState();
}

class _GamePackTeamReportsState extends ConsumerState<GamePackTeamReports> {
  // Empty means every source is shown.
  final Set<String> _selectedSources = {};
  bool _newestFirst = true;

  @override
  Widget build(BuildContext context) {
    final definition = widget.release.definition;
    final forms = {
      for (final form in definition.forms.where(
        (form) => widget.kinds.contains(form.kind),
      ))
        form.id: form,
    };
    final scouts = ref.watch(scoutRosterProvider).value ?? const <Scout>[];
    final scoutNames = {for (final scout in scouts) scout.uuid: scout.name};
    return ref
        .watch(activeGamePackReportsProvider(widget.event))
        .when(
          loading: () => const Center(child: BearingsSpinner()),
          error: (error, _) => BearingsStatusView(
            icon: LucideIcons.circleAlert,
            title: 'Reports unavailable',
            subtitle: '$error',
          ),
          data: (active) {
            // Build the list first so the source menu only shows forms that
            // actually have notes.
            final notes = <_Note>[];
            for (final row in active) {
              if (row.team?.id != widget.team ||
                  row.gamePack.id != widget.release.id ||
                  !forms.containsKey(row.formId)) {
                continue;
              }
              final form = forms[row.formId]!;
              final noteFields =
                  widget.notesOnly &&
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
              notes.add((row: row, fields: noteFields));
            }
            // Keep newest first by default, but let the toolbar reverse it.
            notes.sort((a, b) {
              final chronological = a.row.capturedAt.compareTo(
                b.row.capturedAt,
              );
              if (chronological != 0) {
                return _newestFirst ? -chronological : chronological;
              }
              return _newestFirst
                  ? b.row.id.compareTo(a.row.id)
                  : a.row.id.compareTo(b.row.id);
            });
            if (notes.isEmpty) {
              return const BearingsStatusView(
                icon: LucideIcons.fileText,
                title: 'No reports recorded',
              );
            }

            // Use the form labels from the pack instead of hard-coding
            // "Match", "Pit", etc.
            final sources = [
              for (final form in forms.values)
                if (notes.any((note) => note.row.formId == form.id))
                  (id: form.id, label: form.label),
            ];
            final sourceIds = {for (final source in sources) source.id};
            final selectedSources = _selectedSources.intersection(sourceIds);
            final visible = selectedSources.isEmpty
                ? notes
                : notes
                      .where(
                        (note) => selectedSources.contains(note.row.formId),
                      )
                      .toList();
            final cards = [
              for (final note in visible)
                GamePackReportCard(
                  report: note.row,
                  release: widget.release,
                  fields: note.fields,
                  scoutName: note.row.scout == null
                      ? null
                      : scoutNames[note.row.scout!.id],
                ),
            ];

            return Column(
              children: [
                // Don't show controls when there is nothing to filter or sort.
                if (widget.notesOnly &&
                    (notes.length > 1 || sources.length > 1))
                  _NotesToolbar(
                    sources: sources,
                    selected: selectedSources,
                    onSourcesChanged: (next) => setState(() {
                      _selectedSources
                        ..clear()
                        ..addAll(next);
                    }),
                    newestFirst: _newestFirst,
                    onNewestFirstChanged: (value) =>
                        setState(() => _newestFirst = value),
                  ),
                Expanded(
                  child: cards.isEmpty
                      ? BearingsStatusView(
                          icon: LucideIcons.listFilter,
                          title: 'No notes match these filters',
                          action: TextButton(
                            onPressed: () =>
                                setState(() => _selectedSources.clear()),
                            child: const Text('Clear filters'),
                          ),
                        )
                      : BearingsCardList(children: cards),
                ),
              ],
            );
          },
        );
  }
}

class _NotesToolbar extends StatelessWidget {
  const _NotesToolbar({
    required this.sources,
    required this.selected,
    required this.onSourcesChanged,
    required this.newestFirst,
    required this.onNewestFirstChanged,
  });

  final List<({String id, String label})> sources;
  final Set<String> selected;
  final ValueChanged<Set<String>> onSourcesChanged;
  final bool newestFirst;
  final ValueChanged<bool> onNewestFirstChanged;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            spacing: 8,
            children: [
              if (sources.length > 1)
                BearingsPopupMenu.button(
                  label: selected.isEmpty
                      ? 'All sources'
                      : 'Sources (${selected.length})',
                  tooltip: 'Filter notes by source',
                  icon: selected.isEmpty
                      ? LucideIcons.listFilter
                      : LucideIcons.listFilterPlus,
                  menuChildren: [
                    for (final source in sources)
                      BearingsMenuItem(
                        selected: selected.contains(source.id),
                        onPressed: () {
                          // Toggle this source in or out of the filter.
                          final next = {...selected};
                          if (!next.remove(source.id)) next.add(source.id);
                          onSourcesChanged(next);
                        },
                        child: Text(source.label),
                      ),
                    if (selected.isNotEmpty)
                      BearingsMenuItem(
                        onPressed: () => onSourcesChanged({}),
                        child: const Text('Clear filters'),
                      ),
                  ],
                ),
              const Spacer(),
              BearingsPopupMenu.button(
                label: newestFirst ? 'Newest first' : 'Oldest first',
                tooltip: 'Sort notes by date',
                icon: newestFirst
                    ? LucideIcons.arrowDownWideNarrow
                    : LucideIcons.arrowUpNarrowWide,
                menuChildren: [
                  BearingsMenuItem(
                    selected: newestFirst,
                    onPressed: () => onNewestFirstChanged(true),
                    child: const Text('Newest first'),
                  ),
                  BearingsMenuItem(
                    selected: !newestFirst,
                    onPressed: () => onNewestFirstChanged(false),
                    child: const Text('Oldest first'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
