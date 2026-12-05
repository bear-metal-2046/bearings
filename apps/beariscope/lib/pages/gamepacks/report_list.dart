import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';

// One item in the Notes list. `row` is the saved report; `fields` says which
// answers to display. `fields` is null when we show the whole report, and a
// set of field ids when we only want the free-text answers.
typedef _Note = ({GamePackReport row, Set<String>? fields});

// The list of reports shown on a team's card for one event.
//
// This same widget is used for two tabs:
// - Notes tab (notesOnly: true): only the written answers, with the
//   source filter and date sort added for issue #85.
// - Match tab (notesOnly: false): the full match reports, no toolbar.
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
  // The forms the user has ticked in the source menu. We store form ids, not
  // labels. An empty set means "no filter", so every note is shown.
  final Set<String> _selectedSources = {};
  // Date order for the list. Newest first is what the list did before #85.
  bool _newestFirst = true;

  @override
  Widget build(BuildContext context) {
    final definition = widget.release.definition;
    // `definition.forms` is every form in this game pack. `widget.kinds` is
    // set by whoever opens the tab (Notes vs Match), so this keeps only the
    // forms allowed on this tab and keys them by form id for quick lookup.
    final forms = {
      for (final form in definition.forms.where(
        (form) => widget.kinds.contains(form.kind),
      ))
        form.id: form,
    };
    // Reports store the scout's id; we need their name for the card subtitle.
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
            // `active` is every report saved at this event, for every team.
            // Filter it down to this team + this game pack, and collect the
            // notes we want to render.
            final notes = <_Note>[];
            for (final row in active) {
              // Wrong team, wrong game-pack version, or a form that isn't
              // allowed on this tab: skip it.
              if (row.team?.id != widget.team ||
                  row.gamePack.id != widget.release.id ||
                  !forms.containsKey(row.formId)) {
                continue;
              }
              final form = forms[row.formId]!;
              // Match and pit forms also hold numbers and checkboxes. On the
              // Notes tab we only want their free-text boxes, so grab the
              // multiline controls. The dedicated "notes" form is already
              // just a text box, so it keeps everything (null = show all).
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
              // A match/pit report with all its text boxes left empty is not
              // a note, so leave it out of this tab.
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
            // Sort by the time the report was saved. `compareTo` gives oldest
            // to newest, so `-chronological` flips it to newest first. Two
            // reports saved in the same second fall back to id so the order
            // doesn't jump around between rebuilds.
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

            // The source menu is built from the forms that actually produced
            // a note for this team, and uses the form's own label from the
            // pack ("Field notes", "Pit scouting") rather than hard-coded
            // names. That way it still works if a pack renames a form.
            final sources = [
              for (final form in forms.values)
                if (notes.any((note) => note.row.formId == form.id))
                  (id: form.id, label: form.label),
            ];
            // The user may have filters left over from another team that has
            // different forms. Keep only the still-valid ids so the menu and
            // the list agree.
            final sourceIds = {for (final source in sources) source.id};
            final selectedSources = _selectedSources.intersection(sourceIds);
            // Empty selection = no filter. Otherwise drop notes whose form
            // isn't ticked.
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
                // Show the filter/sort bar only on the Notes tab, and only
                // when it can do something: 2+ sources to filter, or 2+ notes
                // to reorder. A single note needs no controls.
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
                          // Clicking a source flips it on or off. Several can
                          // be on at once, which is why we copy the set and
                          // hand the new one back.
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
