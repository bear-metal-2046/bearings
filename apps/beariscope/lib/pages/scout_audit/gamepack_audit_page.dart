import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:beariscope/pages/gamepacks/report_list.dart';
import 'package:beariscope/pages/gamepacks/report_page.dart';
import 'package:beariscope/pages/main_view.dart';
import 'package:beariscope/pages/scout_audit/gamepack_audit_logic.dart';
import 'package:beariscope/pages/scout_audit/gamepack_audit_provider.dart';
import 'package:beariscope/pages/scout_audit/scout_audit_preferences_provider.dart';
import 'package:beariscope/utils/match_video_opener.dart';
import 'package:beariscope/widgets/grove_load_message.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:ui/ui.dart';
import 'package:uuid/uuid.dart';

class GamePackAuditPage extends ConsumerStatefulWidget {
  const GamePackAuditPage({
    super.key,
    required this.event,
    required this.release,
  });

  final String event;
  final GamePack release;

  @override
  ConsumerState<GamePackAuditPage> createState() => _GamePackAuditPageState();
}

class _GamePackAuditPageState extends ConsumerState<GamePackAuditPage> {
  final _search = TextEditingController();
  late final _query = ref
      .read(bearingsGroveProvider)
      .query<GamePackReport>()
      .where(GamePackReportFields.event.equals(EntityRef(widget.event)));
  String? _retracting;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<bool> _retractReport(
    GamePackReport row, {
    String initialReason = '',
    bool promptForReason = true,
  }) async {
    String reason = initialReason;
    if (promptForReason) {
      final confirmed = await BearingsModal.show<bool>(
        context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => BearingsModal(
            title: 'Retract report?',
            actions: const [],
            primaryAction: BearingsModalPrimaryAction(
              label: 'Retract',
              icon: LucideIcons.undo2,
              enabled: reason.isNotEmpty,
              onPressed: () => BearingsModal.complete(context, true),
            ),
            content: TextField(
              autofocus: true,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Retraction reason'),
              onChanged: (value) => setDialogState(() => reason = value.trim()),
            ),
          ),
        ),
      );
      if (confirmed != true || !mounted) return false;
    }
    if (_retracting != null) return false;
    setState(() => _retracting = row.id);
    try {
      await ref
          .read(bearingsGroveProvider)
          .create(
            GamePackReport(
              id: const Uuid().v4(),
              event: row.event,
              gamePack: row.gamePack,
              team: row.team,
              match: row.match,
              station: row.station,
              scout: row.scout,
              form: row.formId,
              capturedAt: DateTime.now().toUtc(),
              answers: const {},
              supersedes: EntityRef(row.id),
              retracted: true,
              reason: reason,
            ),
            allowOffline: false,
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Report retracted')));
      }
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Retraction failed. $error')));
      }
      return false;
    } finally {
      if (mounted) setState(() => _retracting = null);
    }
  }

  Future<void> _openCorrection(
    GamePackReport row, {
    List<String> roster = const [],
  }) async {
    final form = widget.release.definition.formById(row.formId);
    final label = row.team != null
        ? 'Team ${row.team!.id.replaceFirst('frc', '')}'
        : formatGamePackMatchKey(row.match?.id ?? widget.event);
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => GamePackReportPage(
          title: 'Correct · $label',
          event: widget.event,
          release: widget.release,
          kind: form.kind,
          team: row.team?.id,
          match: row.match?.id,
          station: row.station,
          roster: roster,
          previous: row,
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Correction saved')));
    }
  }

  Future<void> _showThresholdDialog(double currentThreshold) async {
    var draft = currentThreshold;
    final confirmed = await BearingsModal.show<bool>(
      context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => BearingsModal(
          title: 'TBA deviation threshold',
          actions: const [],
          primaryAction: BearingsModalPrimaryAction(
            label: 'Apply',
            icon: LucideIcons.check,
            onPressed: () => BearingsModal.complete(context, true),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Flag alliances where scouted totals differ from TBA by more than ${(draft * 100).round()}%.',
              ),
              const SizedBox(height: 12),
              Slider(
                value: draft,
                min: kMinIncorrectDataThreshold,
                max: kMaxIncorrectDataThreshold,
                divisions: 9,
                label: '${(draft * 100).round()}%',
                onChanged: (value) => setModalState(() => draft = value),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${(kMinIncorrectDataThreshold * 100).round()}%'),
                  Text(
                    '${(draft * 100).round()}%',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text('${(kMaxIncorrectDataThreshold * 100).round()}%'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await ref
          .read(scoutAuditIncorrectThresholdProvider.notifier)
          .setThreshold(draft);
    }
  }

  @override
  Widget build(BuildContext context) {
    final main = MainViewController.of(context);
    final permissions = ref.watch(permissionCheckerProvider);
    final canSubmit =
        permissions?.hasPermission(gamePackSubmitPermission) == true;
    final canCorrect =
        permissions?.hasPermission(gamePackCorrectPermission) == true;
    final threshold = ref.watch(scoutAuditIncorrectThresholdProvider);
    final snapshotAsync = ref.watch(
      gamePackAuditSnapshotProvider(widget.event),
    );
    final history = ref.watch(groveQueryProvider(_query));
    final schedule = ref.watch(competitionMatchesProvider(widget.event));
    final matchRosterById = {
      for (final m in schedule.value?.items ?? const <CompetitionMatch>[])
        m.id: m,
    };
    final scouts = ref.watch(scoutRosterProvider).value ?? const <Scout>[];
    final scoutNames = {for (final s in scouts) s.uuid: s.name};

    return BearingsScaffold(
      title: const Text('Audit'),
      leading: main.isDesktop
          ? null
          : IconButton(
              icon: const Icon(LucideIcons.menu),
              onPressed: main.openDrawer,
            ),
      actions: [
        if (canSubmit &&
            widget.release.definition.forms.any(
              (f) =>
                  f.kind == GamePackFormKind.match ||
                  f.kind == GamePackFormKind.strategy,
            ))
          IconButton(
            tooltip: 'Manual Scout',
            icon: const Icon(LucideIcons.plus),
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(
                builder: (_) => _ManualGamePackScout(
                  event: widget.event,
                  release: widget.release,
                ),
              ),
            ),
          ),
        IconButton(
          tooltip: 'Adjust Threshold',
          icon: const Icon(LucideIcons.slidersHorizontal),
          onPressed: () => _showThresholdDialog(threshold),
        ),
      ],
      content: BearingsTabs(
        tabs: [
          BearingsTab(
            id: 'audit',
            label: const Text('Audit'),
            page: BearingsPage(
              bodyBuilder: (context, layout) => RefreshIndicator(
                onRefresh: () async {
                  final container = ProviderScope.containerOf(
                    context,
                    listen: false,
                  );
                  retryCompetitionMatches(container, widget.event);
                  ref.invalidate(gamePackReportHistoryProvider(widget.event));
                  ref.invalidate(gamePackEventAnalysisProvider(widget.event));
                },
                child: snapshotAsync.when(
                  loading: () => const Center(child: BearingsSpinner()),
                  error: (error, _) => ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: layout.scrollPadding,
                    children: [
                      SizedBox(
                        height: 360,
                        child: BearingsStatusView(
                          icon: LucideIcons.circleAlert,
                          iconColor: Theme.of(context).colorScheme.error,
                          title: 'Audit unavailable',
                          subtitle: groveLoadMessage(error),
                        ),
                      ),
                    ],
                  ),
                  data: (snapshot) {
                    if (snapshot == null) {
                      return const BearingsStatusView(
                        icon: LucideIcons.clipboardList,
                        title: 'Audit unavailable',
                      );
                    }
                    if (snapshot.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: layout.scrollPadding,
                        children: const [
                          SizedBox(
                            height: 360,
                            child: BearingsStatusView(
                              icon: LucideIcons.circleCheck,
                              title: 'All scouted data looks clean!',
                              subtitle: 'No missing slots, duplicates, unscheduled reports, or TBA mismatches.',
                            ),
                          ),
                        ],
                      );
                    }
                    return _AuditOverviewList(
                      event: widget.event,
                      release: widget.release,
                      snapshot: snapshot,
                      threshold: threshold,
                      canSubmit: canSubmit,
                      canCorrect: canCorrect,
                      padding: layout.scrollPadding,
                      onCorrect: _openCorrection,
                      onRetract: (row, {reason = '', prompt = true}) =>
                          _retractReport(
                            row,
                            initialReason: reason,
                            promptForReason: prompt,
                          ),
                    );
                  },
                ),
              ),
            ),
          ),
          BearingsTab(
            id: 'reports',
            label: const Text('Reports'),
            page: BearingsPage(
              search: BearingsSearch(
                controller: _search,
                hintText: 'Filter by team, match, or scout',
              ),
              bodyBuilder: (context, layout) => ValueListenableBuilder(
                valueListenable: _search,
                builder: (context, value, _) {
                  final filter = value.text.trim().toLowerCase();
                  return history.when(
                    loading: () => const Center(child: BearingsSpinner()),
                    error: (error, _) => BearingsStatusView(
                      icon: LucideIcons.circleAlert,
                      title: 'Reports unavailable',
                      subtitle: '$error',
                    ),
                    data: (snapshot) {
                      final all = snapshot.requireAvailable().items;
                      final active = activeGamePackReports(all)
                          .map((row) => row.id)
                          .toSet();
                      final items =
                          all.where((row) {
                            if (row.gamePack.id != widget.release.id) {
                              return false;
                            }
                            if (filter.isEmpty) return true;
                            final scout = row.scout == null
                                ? ''
                                : (scoutNames[row.scout!.id] ?? '')
                                      .toLowerCase();
                            final matchLabel = row.match == null
                                ? ''
                                : formatGamePackMatchKey(row.match!.id)
                                      .toLowerCase();
                            return [
                              row.team?.id ?? '',
                              row.match?.id ?? '',
                              matchLabel,
                              scout,
                              row.formId,
                              row.reason ?? '',
                            ].any(
                              (field) => field.toLowerCase().contains(filter),
                            );
                          }).toList()..sort((a, b) {
                            final activeOrder =
                                (active.contains(b.id) ? 1 : 0) -
                                (active.contains(a.id) ? 1 : 0);
                            if (activeOrder != 0) return activeOrder;
                            return b.capturedAt.compareTo(a.capturedAt);
                          });
                      if (items.isEmpty) {
                        return const BearingsStatusView(
                          icon: LucideIcons.fileText,
                          title: 'No reports',
                        );
                      }
                      return BearingsCardList(
                        padding: layout.scrollPadding,
                        children: [
                          for (final row in items)
                            GamePackReportCard(
                              report: row,
                              release: widget.release,
                              scoutName: row.scout == null
                                  ? null
                                  : scoutNames[row.scout!.id],
                              actions: [
                                if (canCorrect &&
                                    active.contains(row.id) &&
                                    !row.isRetraction) ...[
                                  OutlinedButton.icon(
                                    icon: const Icon(LucideIcons.pencil),
                                    label: const Text('Correct'),
                                    onPressed: () {
                                      final m = matchRosterById[row.match?.id];
                                      final alliance = allianceForStation(
                                        row.station,
                                      );
                                      _openCorrection(
                                        row,
                                        roster: allianceRoster(m, alliance),
                                      );
                                    },
                                  ),
                                  OutlinedButton.icon(
                                    icon: const Icon(LucideIcons.undo2),
                                    label: const Text('Retract'),
                                    onPressed: _retracting == null
                                        ? () => _retractReport(row)
                                        : null,
                                  ),
                                ],
                              ],
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AuditOverviewList extends StatelessWidget {
  const _AuditOverviewList({
    required this.event,
    required this.release,
    required this.snapshot,
    required this.threshold,
    required this.canSubmit,
    required this.canCorrect,
    required this.padding,
    required this.onCorrect,
    required this.onRetract,
  });

  final String event;
  final GamePack release;
  final GamePackAuditSnapshot snapshot;
  final double threshold;
  final bool canSubmit;
  final bool canCorrect;
  final EdgeInsetsGeometry? padding;
  final Future<void> Function(GamePackReport row, {List<String> roster})
  onCorrect;
  final Future<bool> Function(GamePackReport row, {String reason, bool prompt})
  onRetract;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return BearingsCardList(
      padding: padding,
      children: [
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(
                  '${snapshot.totalCount} audit ${snapshot.totalCount == 1 ? 'issue' : 'issues'} found',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _CountChip(
                      label: 'Incomplete: ${snapshot.incompleteMatches.length}',
                      color: colors.tertiary,
                    ),
                    _CountChip(
                      label: 'Not in TBA: ${snapshot.notInTba.length}',
                      color: colors.secondary,
                    ),
                    _CountChip(
                      label: 'Duplicate: ${snapshot.duplicates.length}',
                      color: colors.primary,
                    ),
                    _CountChip(
                      label:
                          'Incorrect (>${(threshold * 100).round()}%): ${snapshot.incorrectData.length}',
                      color: colors.error,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (snapshot.incompleteMatches.isNotEmpty) ...[
          _SectionHeader(
            title: 'Incomplete Matches (${snapshot.incompleteMatches.length})',
          ),
          for (final issue in snapshot.incompleteMatches)
            BearingsCard(
              title: issue.kind == GamePackFormKind.strategy
                  ? '${issue.matchLabel} (Strategy)'
                  : issue.matchLabel,
              subtitle: issue.kind == GamePackFormKind.strategy
                  ? '${issue.scoutedCount}/${issue.expectedCount} alliances scouted'
                  : '${issue.scoutedCount}/${issue.expectedCount} teams scouted',
              trailing: Text(
                '${issue.missingSlots.length} missing',
                style: TextStyle(
                  color: colors.tertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => _IncompleteMatchDetailPage(
                    event: event,
                    release: release,
                    issue: issue,
                    match: snapshot.matchById[issue.matchId],
                    canSubmit: canSubmit,
                  ),
                ),
              ),
            ),
        ],
        if (snapshot.notInTba.isNotEmpty) ...[
          _SectionHeader(title: 'Not in TBA (${snapshot.notInTba.length})'),
          for (final issue in snapshot.notInTba)
            BearingsCard(
              title: '${issue.matchLabel} · ${issue.positionLabel}',
              subtitle: [
                if (issue.teamLabel != null) 'Team ${issue.teamLabel}',
                if (issue.scoutName != null) 'by ${issue.scoutName}',
              ].join(' · '),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => _NotInTbaDetailPage(
                    release: release,
                    issue: issue,
                    canCorrect: canCorrect,
                    onRetract: () => onRetract(issue.report),
                  ),
                ),
              ),
            ),
        ],
        if (snapshot.duplicates.isNotEmpty) ...[
          _SectionHeader(
            title: 'Duplicate Reports (${snapshot.duplicates.length})',
          ),
          for (final issue in snapshot.duplicates)
            BearingsCard(
              title: '${issue.matchLabel} · ${issue.positionLabel}',
              subtitle: [
                if (issue.teamKey != null)
                  'Team ${issue.teamKey!.replaceFirst('frc', '')}',
                '${issue.entries.length} reports',
                if (issue.identical)
                  'Identical'
                else
                  '${issue.diffByField.length} differing fields',
              ].join(' · '),
              trailing: Icon(
                issue.identical ? LucideIcons.copy : LucideIcons.triangleAlert,
                color: issue.identical ? colors.primary : colors.error,
              ),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => _DuplicateDetailPage(
                    release: release,
                    issue: issue,
                    canCorrect: canCorrect,
                    onRetract: (row, reason) =>
                        onRetract(row, reason: reason, prompt: false),
                  ),
                ),
              ),
            ),
        ],
        if (snapshot.incorrectData.isNotEmpty) ...[
          _SectionHeader(
            title: 'Incorrect Data (${snapshot.incorrectData.length})',
          ),
          for (final issue in snapshot.incorrectData)
            BearingsCard(
              title:
                  '${issue.matchLabel} · ${issue.alliance == 'red' ? 'Red' : 'Blue'} Alliance',
              subtitle:
                  '${issue.metricLabel}: Scouted ${issue.scouted} vs TBA ${issue.official} (${issue.deviationPercent.toStringAsFixed(0)}% diff)',
              trailing: Text(
                '${issue.deviationPercent.toStringAsFixed(0)}%',
                style: TextStyle(
                  color: colors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => _IncorrectDataDetailPage(
                    release: release,
                    issue: issue,
                    match: snapshot.matchById[issue.matchId],
                    scoutNames: snapshot.scoutNames,
                    canCorrect: canCorrect,
                    onCorrect: (row) => onCorrect(row, roster: issue.roster),
                    onRetract: (row) => onRetract(row),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 2),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
    ),
  );
}

class _IncompleteMatchDetailPage extends StatelessWidget {
  const _IncompleteMatchDetailPage({
    required this.event,
    required this.release,
    required this.issue,
    required this.match,
    required this.canSubmit,
  });

  final String event;
  final GamePack release;
  final GamePackIncompleteMatchIssue issue;
  final CompetitionMatch? match;
  final bool canSubmit;

  @override
  Widget build(BuildContext context) {
    final hasVideos = matchVideosForMatch(match).isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text('${issue.matchLabel} · Missing'),
        actions: [
          if (hasVideos)
            IconButton(
              tooltip: 'Watch match video',
              icon: const Icon(LucideIcons.squarePlay),
              onPressed: () => openMatchVideo(
                context,
                match: match,
                matchTitle: issue.matchLabel,
              ),
            ),
        ],
      ),
      body: BearingsCardList(
        children: [
          for (final slot in issue.missingSlots)
            BearingsCard(
              title: slot.position.displayName,
              subtitle: slot.teamKey != null
                  ? 'Team ${slot.teamKey!.replaceFirst('frc', '')}'
                  : 'Alliance strategy (${slot.roster.map((t) => t.replaceFirst('frc', '')).join(', ')})',
              trailing: canSubmit ? const Icon(LucideIcons.plus) : null,
              onTap: !canSubmit
                  ? null
                  : () async {
                      final saved = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => GamePackReportPage(
                            title: slot.teamKey != null
                                ? '${issue.matchLabel} · Team ${slot.teamKey!.replaceFirst('frc', '')}'
                                : '${issue.matchLabel} · ${slot.position.displayName}',
                            event: event,
                            release: release,
                            kind: slot.kind,
                            match: issue.matchId,
                            station: slot.position.posIndex,
                            team: slot.teamKey,
                            roster: slot.roster,
                          ),
                        ),
                      );
                      if (saved == true && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
            ),
        ],
      ),
    );
  }
}

class _NotInTbaDetailPage extends StatelessWidget {
  const _NotInTbaDetailPage({
    required this.release,
    required this.issue,
    required this.canCorrect,
    required this.onRetract,
  });

  final GamePack release;
  final GamePackNotInTbaIssue issue;
  final bool canCorrect;
  final Future<bool> Function() onRetract;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${issue.matchLabel} · Not in TBA')),
      body: BearingsCardList(
        children: [
          GamePackReportCard(
            report: issue.report,
            release: release,
            scoutName: issue.scoutName,
            actions: [
              if (canCorrect)
                FilledButton.tonalIcon(
                  icon: const Icon(LucideIcons.undo2),
                  label: const Text('Retract report'),
                  onPressed: () async {
                    if (await onRetract() && context.mounted) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DuplicateDetailPage extends StatelessWidget {
  const _DuplicateDetailPage({
    required this.release,
    required this.issue,
    required this.canCorrect,
    required this.onRetract,
  });

  final GamePack release;
  final GamePackDuplicateIssue issue;
  final bool canCorrect;
  final Future<bool> Function(GamePackReport report, String reason) onRetract;

  Future<void> _keep(BuildContext context, GamePackReport keeper) async {
    final confirmed =
        await BearingsAlertDialog.show<bool>(
          context: context,
          title: 'Keep this report?',
          message:
              'All ${issue.entries.length - 1} other duplicate report(s) for ${issue.matchLabel} · ${issue.positionLabel} will be retracted.',
          actions: const [
            BearingsAlertAction(label: 'Cancel', result: false),
            BearingsAlertAction(
              label: 'Keep report',
              result: true,
              role: BearingsAlertActionRole.primary,
            ),
          ],
        ) ??
        false;
    if (!confirmed || !context.mounted) return;
    for (final entry in issue.entries) {
      if (entry.id == keeper.id) continue;
      final ok = await onRetract(entry, 'Duplicate removed in Scout Audit');
      if (!ok) return;
    }
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${issue.matchLabel} · ${issue.positionLabel}'),
      ),
      body: BearingsCardList(
        children: [
          if (issue.diffByField.isNotEmpty) ...[
            Text(
              'Differences between submissions',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final entry in issue.diffByField.entries)
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(
                        entry.key,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      for (final (idx, item) in entry.value.indexed)
                        Text(
                          'Report ${idx + 1}${item.scoutName == null ? '' : ' (${item.scoutName})'}: ${item.value}',
                        ),
                    ],
                  ),
                ),
              ),
          ],
          Text(
            'Submissions (${issue.entries.length})',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          for (final (idx, entry) in issue.entries.indexed)
            GamePackReportCard(
              report: entry,
              release: release,
              scoutName: 'Submission ${idx + 1}',
              actions: [
                if (canCorrect)
                  FilledButton.icon(
                    icon: const Icon(LucideIcons.check),
                    label: const Text('Keep this report'),
                    onPressed: () => _keep(context, entry),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _IncorrectDataDetailPage extends StatelessWidget {
  const _IncorrectDataDetailPage({
    required this.release,
    required this.issue,
    required this.match,
    required this.scoutNames,
    required this.canCorrect,
    required this.onCorrect,
    required this.onRetract,
  });

  final GamePack release;
  final GamePackIncorrectDataIssue issue;
  final CompetitionMatch? match;
  final Map<String, String> scoutNames;
  final bool canCorrect;
  final Future<void> Function(GamePackReport row) onCorrect;
  final Future<bool> Function(GamePackReport row) onRetract;

  @override
  Widget build(BuildContext context) {
    final hasVideos = matchVideosForMatch(match).isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${issue.matchLabel} · ${issue.alliance == 'red' ? 'Red' : 'Blue'}',
        ),
        actions: [
          if (hasVideos)
            IconButton(
              tooltip: 'Watch match video',
              icon: const Icon(LucideIcons.squarePlay),
              onPressed: () => openMatchVideo(
                context,
                match: match,
                matchTitle: issue.matchLabel,
              ),
            ),
        ],
      ),
      body: BearingsCardList(
        children: [
          Card.outlined(
            child: ListTile(
              title: Text(issue.metricLabel),
              subtitle: Text(
                'Scouted total: ${issue.scouted} · TBA official: ${issue.official} (${issue.deviationPercent.toStringAsFixed(1)}% difference)',
              ),
            ),
          ),
          for (final row in issue.reports)
            GamePackReportCard(
              report: row,
              release: release,
              scoutName: row.scout == null ? null : scoutNames[row.scout!.id],
              actions: [
                if (canCorrect) ...[
                  FilledButton.tonalIcon(
                    icon: const Icon(LucideIcons.pencil),
                    label: const Text('Correct'),
                    onPressed: () => onCorrect(row),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.undo2),
                    label: const Text('Retract'),
                    onPressed: () async {
                      await onRetract(row);
                    },
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _ManualGamePackScout extends ConsumerStatefulWidget {
  const _ManualGamePackScout({required this.event, required this.release});

  final String event;
  final GamePack release;

  @override
  ConsumerState<_ManualGamePackScout> createState() =>
      _ManualGamePackScoutState();
}

class _ManualGamePackScoutState extends ConsumerState<_ManualGamePackScout> {
  CompetitionMatch? _match;
  ScoutPosition? _position;

  @override
  Widget build(BuildContext context) {
    final hasMatchForm =
        widget.release.definition.formFor(GamePackFormKind.match) != null;
    final hasStrategyForm =
        widget.release.definition.formFor(GamePackFormKind.strategy) != null;
    final matches = ref
        .watch(competitionMatchesProvider(widget.event))
        .whenData(
          (result) =>
              result
                  .requireAvailable()
                  .items
                  .where((match) => !match.practice)
                  .toList()
                ..sort((a, b) => compareMatchKeys(a.id, b.id)),
        );
    final match = _match;
    List<EntityRef<CompetitionTeam>> teams(ScoutPosition position) =>
        (position.isRed ? match?.red : match?.blue)?.teams ?? [];
    final positions = ScoutPosition.values.where((position) {
      if (position.isStrategy) {
        return hasStrategyForm && teams(position).isNotEmpty;
      }
      return hasMatchForm && position.allianceIndex < teams(position).length;
    }).toList();
    final position = _position;

    String stationLabel(ScoutPosition p) {
      if (p.isStrategy) return '${p.displayName} (Strategy)';
      final team = teams(p)[p.allianceIndex].id.replaceFirst('frc', '');
      return '${p.displayName} · Team $team';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Manual Scout')),
      body: matches.when(
        loading: () => const Center(child: BearingsSpinner()),
        error: (error, _) => BearingsStatusView(
          icon: LucideIcons.circleAlert,
          title: 'Schedule unavailable',
          subtitle: '$error',
        ),
        data: (schedule) => BearingsCardList(
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: match?.id,
              decoration: const InputDecoration(labelText: 'Match'),
              items: [
                for (final m in schedule)
                  DropdownMenuItem(
                    value: m.id,
                    child: Text(formatGamePackMatchKey(m.id)),
                  ),
              ],
              onChanged: (id) => setState(() {
                _match = schedule.where((m) => m.id == id).firstOrNull;
                _position = null;
              }),
            ),
            DropdownButtonFormField<ScoutPosition>(
              key: ValueKey(match?.id),
              decoration: const InputDecoration(labelText: 'Station'),
              items: [
                for (final pos in positions)
                  DropdownMenuItem(value: pos, child: Text(stationLabel(pos))),
              ],
              onChanged: match == null
                  ? null
                  : (choice) => setState(() => _position = choice),
            ),
            FilledButton(
              onPressed: match == null || position == null
                  ? null
                  : () async {
                      final roster = teams(position).map((t) => t.id).toList();
                      final team = position.isStrategy
                          ? null
                          : teams(position)[position.allianceIndex].id;
                      final kind = position.isStrategy
                          ? GamePackFormKind.strategy
                          : GamePackFormKind.match;
                      final saved = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => GamePackReportPage(
                            title: team != null
                                ? '${formatGamePackMatchKey(match.id)} · Team ${team.replaceFirst('frc', '')}'
                                : '${formatGamePackMatchKey(match.id)} · ${position.displayName}',
                            event: widget.event,
                            release: widget.release,
                            kind: kind,
                            match: match.id,
                            station: position.posIndex,
                            team: team,
                            roster: roster,
                          ),
                        ),
                      );
                      if (saved == true && context.mounted) {
                        Navigator.pop(context);
                      }
                    },
              child: const Text('Open scouting form'),
            ),
          ],
        ),
      ),
    );
  }
}
