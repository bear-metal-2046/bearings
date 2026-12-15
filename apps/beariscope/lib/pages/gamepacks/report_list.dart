import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';

enum _ReportSortOrder { oldestToNewest, newestToOldest }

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
  // Lets users choose which note sources to see
  GamePackFormKind? _sourceFilter;

  // Controls whether notes appear oldest or newest first
  var _sortOrder = _ReportSortOrder.newestToOldest;

  @override
  void didUpdateWidget(GamePackTeamReports oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new team or pack starts with all sources shown
    if (oldWidget.release.id != widget.release.id ||
        oldWidget.event != widget.event ||
        oldWidget.team != widget.team) {
      _sourceFilter = null;
    }
  }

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
            final matching =
                active
                    .where(
                      (row) =>
                          row.team?.id == widget.team &&
                          row.gamePack.id == widget.release.id &&
                          forms.containsKey(row.formId),
                    )
                    /* Hides note sources the user did not select. */
                    .where(
                      (row) =>
                          _sourceFilter == null ||
                          forms[row.formId]?.kind == _sourceFilter,
                    )
                    .toList()
                  ..sort((a, b) {
                    final byTime = a.capturedAt.compareTo(b.capturedAt);
                    /* Same-time notes keep a steady order. */
                    final chronological = byTime == 0
                        ? a.id.compareTo(b.id)
                        : byTime;
                    return switch (_sortOrder) {
                      _ReportSortOrder.oldestToNewest => chronological,
                      _ReportSortOrder.newestToOldest => -chronological,
                    };
                  });
            final cards = <Widget>[];
            for (final row in matching) {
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
              cards.add(
                GamePackReportCard(
                  report: row,
                  release: widget.release,
                  fields: noteFields,
                  scoutName: row.scout == null
                      ? null
                      : scoutNames[row.scout!.id],
                ),
              );
            }
            final result = cards.isEmpty
                ? BearingsStatusView(
                    icon: LucideIcons.fileText,
                    title: _sourceFilter == null
                        ? 'No reports recorded'
                        : 'No notes for this source',
                  )
                : BearingsCardList(children: cards);
            if (!widget.notesOnly) return result;

            final availableSources = forms.values
                .map((form) => form.kind)
                .toSet();
            return Column(
              children: [
                _noteControls(availableSources),
                Expanded(child: result),
              ],
            );
          },
        );
  }

  /* Shows source choices and chronological sorting. */
  Widget _noteControls(Set<GamePackFormKind> availableSources) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          SizedBox(
            width: 220,
            child: BearingsSelect<GamePackFormKind>(
              value: _sourceFilter,
              decoration: const InputDecoration(labelText: 'Source'),
              items: [
                const BearingsSelectItem<GamePackFormKind>(
                  value: null,
                  child: Text('All sources'),
                ),
                for (final source in availableSources)
                  BearingsSelectItem<GamePackFormKind>(
                    value: source,
                    child: Text(source.label),
                  ),
              ],
              onChanged: (value) => setState(() => _sourceFilter = value),
            ),
          ),
          SizedBox(
            width: 220,
            child: BearingsSelect<_ReportSortOrder>(
              value: _sortOrder,
              decoration: const InputDecoration(labelText: 'Sort'),
              items: const [
                BearingsSelectItem<_ReportSortOrder>(
                  value: _ReportSortOrder.oldestToNewest,
                  child: Text('Oldest to newest'),
                ),
                BearingsSelectItem<_ReportSortOrder>(
                  value: _ReportSortOrder.newestToOldest,
                  child: Text('Newest to oldest'),
                ),
              ],
              onChanged: (value) => setState(
                () => _sortOrder = value ?? _ReportSortOrder.newestToOldest,
              ),
            ),
          ),
        ],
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
