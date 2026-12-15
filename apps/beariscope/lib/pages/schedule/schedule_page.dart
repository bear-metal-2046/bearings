import 'package:beariscope/models/schedule_match.dart';
import 'package:beariscope/pages/main_view.dart';
import 'package:beariscope/pages/schedule/schedule_provider.dart';
import 'package:beariscope/pages/schedule/schedule_widget.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/providers/nexus_event_key_provider.dart';
import 'package:beariscope/providers/tba_preferences_provider.dart';
import 'package:ui/widgets/bearings_card.dart';
import 'package:ui/widgets/bearings_popup_menu.dart';
import 'package:ui/widgets/bearings_status_view.dart';
import 'package:core/core.dart' show EventStatusSnapshot;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:services/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ui/widgets/bearings_spinner.dart';

enum _MatchFilter { all, bearMetal }

enum _MatchSort { soonest, latest }

Object _rootError(Object error) =>
    error is ProviderException ? _rootError(error.exception) : error;

enum _EventAction { openTba, openStatbotics, openNexus, openFrcEvents }

class SchedulePage extends ConsumerStatefulWidget {
  const SchedulePage({super.key});

  @override
  ConsumerState<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends ConsumerState<SchedulePage> {
  _MatchFilter _filter = _MatchFilter.bearMetal;
  _MatchSort _sort = _MatchSort.soonest;

  @override
  Widget build(BuildContext context) {
    final controller = MainViewController.of(context);
    final schedule = ref.watch(scheduleProvider);
    final currentEventKey = ref.watch(currentEventProvider);
    final canSort =
        schedule.value?.matches.any((match) => match.displayTime != null) ??
        false;
    final latestFirst = canSort && _sort == _MatchSort.latest;

    Future<void> refreshSchedule() async {
      final container = ProviderScope.containerOf(context, listen: false);
      retryCompetitionMatches(container, currentEventKey);
      try {
        await refreshNexusStatus(container, currentEventKey);
      } catch (error) {
        debugPrint('Schedule: refresh failed for $currentEventKey: $error');
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scheduled Matches'),
        leading: controller.isDesktop
            ? null
            : IconButton(
                icon: const Icon(LucideIcons.menu),
                onPressed: controller.openDrawer,
              ),
        actions: [
          if (canSort)
            BearingsPopupMenu.icon(
              icon: const Icon(LucideIcons.clock),
              tooltip: 'Sort matches',
              menuChildren: [
                BearingsMenuItem(
                  selected: _sort == _MatchSort.soonest,
                  onPressed: () => setState(() => _sort = _MatchSort.soonest),
                  child: const Text('Soonest First'),
                ),
                BearingsMenuItem(
                  selected: _sort == _MatchSort.latest,
                  onPressed: () => setState(() => _sort = _MatchSort.latest),
                  child: const Text('Furthest First'),
                ),
              ],
            ),
          BearingsPopupMenu.icon(
            icon: Icon(
              _filter == _MatchFilter.bearMetal
                  ? LucideIcons.funnel
                  : LucideIcons.funnelX,
              color: _filter == _MatchFilter.bearMetal
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            tooltip: 'Filter matches',
            menuChildren: [
              BearingsMenuItem(
                selected: _filter == _MatchFilter.all,
                onPressed: () => setState(() => _filter = _MatchFilter.all),
                child: const Text('All Matches'),
              ),
              BearingsMenuItem(
                selected: _filter == _MatchFilter.bearMetal,
                onPressed: () =>
                    setState(() => _filter = _MatchFilter.bearMetal),
                child: const Text('Just 2046'),
              ),
            ],
          ),
          BearingsPopupMenu.overflow(
            tooltip: 'More options',
            menuChildren: [
              BearingsMenuItem(
                leadingIcon: const Icon(LucideIcons.externalLink),
                onPressed: () =>
                    _handleAction(_EventAction.openTba, currentEventKey, ref),
                child: const Text('View Event in TBA'),
              ),
              BearingsMenuItem(
                leadingIcon: const Icon(LucideIcons.externalLink),
                onPressed: () => _handleAction(
                  _EventAction.openStatbotics,
                  currentEventKey,
                  ref,
                ),
                child: const Text('View Event in Statbotics'),
              ),
              BearingsMenuItem(
                leadingIcon: const Icon(LucideIcons.externalLink),
                onPressed: () => _handleAction(
                  _EventAction.openFrcEvents,
                  currentEventKey,
                  ref,
                ),
                child: const Text('View Event in FIRST Events'),
              ),
              BearingsMenuItem(
                leadingIcon: const Icon(LucideIcons.externalLink),
                onPressed: () =>
                    _handleAction(_EventAction.openNexus, currentEventKey, ref),
                child: const Text('Open Schedule in Nexus'),
              ),
            ],
          ),
        ],
      ),
      body: schedule.when(
        loading: () => const Center(child: BearingsSpinner()),
        error: (err, stack) => BearingsStatusView(
          icon: LucideIcons.triangleAlert,
          title: 'Error fetching schedule',
          subtitle: '${_rootError(err)}',
          action: FilledButton(
            onPressed: refreshSchedule,
            child: const Text('Retry'),
          ),
        ),
        data: (value) {
          if (value.eventOver) {
            return _ScheduleList(
              matches: _filter == _MatchFilter.all
                  ? value.matches
                  : value.matches.where((match) => match.includes2046).toList(),
                        .where((match) => match.includes2046)
                        .toList(),
              latestFirst: latestFirst,
              onRefresh: refreshSchedule,
            );
          }
          return _MatchList(
            matches: value.matches,
            bearMetalOnly: _filter == _MatchFilter.bearMetal,
            latestFirst: latestFirst,
            source: upNext.source,
            nexusProblem: upNext.nexusProblem,
            eventContext: upNext.eventContext,
            onRefresh: refreshSchedule,
          );
        },
      ),
    );
  }

  Future<void> _handleAction(
    _EventAction action,
    String eventKey,
    WidgetRef ref,
  ) async {
    switch (action) {
      case _EventAction.openTba:
        launchUrl(
          ref.tbaWebsiteUri('/event/$eventKey'),
          mode: LaunchMode.externalApplication,
        );
      case _EventAction.openStatbotics:
        launchUrl(
          Uri.parse('https://www.statbotics.io/event/$eventKey'),
          mode: LaunchMode.externalApplication,
        );
      case _EventAction.openNexus:
        final nexusEventKey =
            await waitForValue(
              ProviderScope.containerOf(context, listen: false),
              nexusEventKeyProvider,
            ) ??
            eventKey;
        launchUrl(
          Uri.parse(
            'https://frc.nexus/en/event/$nexusEventKey/team/2046/matches',
          ),
          mode: LaunchMode.externalApplication,
        );
      case _EventAction.openFrcEvents:
        final year = eventKey.length >= 4 ? eventKey.substring(0, 4) : '';
        final code = eventKey.length > 4 ? eventKey.substring(4) : '';
        if (year.isNotEmpty && code.isNotEmpty) {
          launchUrl(
            Uri.parse('https://frc-events.firstinspires.org/$year/$code'),
            mode: LaunchMode.externalApplication,
          );
        }
    }
  }
}

class _MatchList extends StatelessWidget {
  const _MatchList({
    required this.matches,
    required this.bearMetalOnly,
    required this.latestFirst,
    required this.source,
    required this.nexusProblem,
    required this.eventContext,
    required this.onRefresh,
  });

  final List<ScheduleMatch> matches;
  final bool bearMetalOnly;
  final bool latestFirst;
  final UpNextSource source;
  final String? nexusProblem;
  final EventStatusSnapshot? eventContext;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final onFieldKey = matches
        .where((match) => match.queueStatus == 'On field')
        .firstOrNull
        ?.key;
    var expandNext = true;

    final items = <Widget>[];
    for (final match in matches) {
      if (!bearMetalOnly ||
          match.includes2046 ||
          match.possibleOutcome != null) {
        final onFieldNow = match.key == onFieldKey;
        items.add(
          ScheduleMatchCard(
            key: ValueKey(match.key),
            match: match,
            now: now,
            onFieldNow: onFieldNow,
            initiallyExpanded: !onFieldNow && expandNext,
          ),
        );
        if (!onFieldNow) expandNext = false;
      }

      final breakAfter = match.nexus?.breakAfter;
      if (breakAfter != null) {
        items.add(
          ScheduleBreakRow(
            key: ValueKey('break_${match.key}'),
            name: breakAfter,
            after: match.title,
          ),
        );
      }
    }

    final children = <Widget>[
      if (eventContext case final snapshot?
          when snapshot.nowQueuing != null || snapshot.announcements.isNotEmpty)
        _EventContextHeader(eventContext: snapshot),
      _SourceLine(source: source, nexusProblem: nexusProblem),
      if (items.isEmpty)
        const SizedBox(
          height: 320,
          child: BearingsStatusView(
            icon: LucideIcons.calendar,
            title: 'No matches found',
            subtitle: 'Is the schedule released?',
          ),
        )
      else
        ...latestFirst ? items.reversed : items,
    ];

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: BearingsCardList(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        spacing: 8,
        physics: const AlwaysScrollableScrollPhysics(),
        children: children,
      ),
    );
  }
}

class _ScheduleList extends StatelessWidget {
  const _ScheduleList({
    required this.matches,
    required this.latestFirst,
    required this.onRefresh,
  });

  final List<UpNextMatch> matches;
  final bool latestFirst;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: BearingsCardList(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        spacing: 8,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (matches.isEmpty)
            const SizedBox(
              height: 320,
              child: BearingsStatusView(
                icon: LucideIcons.calendar,
                title: 'No matches found',
                subtitle: 'Is the schedule released?',
              ),
            )
          else
            for (final match in latestFirst ? matches.reversed : matches)
              UpNextScheduleCard(key: ValueKey(match.key), match: match),
        ],
      ),
    );
  }
}

class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.source, required this.nexusProblem});

  final ScheduleSource source;
  final String? nexusProblem;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant);
    final isNexus = source == ScheduleSource.nexus;

    final line = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        spacing: 6,
        children: [
          Icon(
            isNexus ? LucideIcons.radio : LucideIcons.calendar,
            size: 14,
            color: colorScheme.onSurfaceVariant,
          ),
          Expanded(
            child: Text(
              isNexus
                  ? 'Live from FRC Nexus'
                  : 'Schedule; Nexus unavailable: $nexusProblem',
              style: style,
            ),
          ),
        ],
      ),
    );

    if (!isNexus) return line;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => launchUrl(
        Uri.parse('https://frc.nexus'),
        mode: LaunchMode.externalApplication,
      ),
      child: line,
    );
  }
}

class _EventContextHeader extends StatelessWidget {
  const _EventContextHeader({required this.eventContext});

  final EventStatusSnapshot eventContext;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (eventContext.nowQueuing != null)
          BearingsCard(
            title: 'Now queuing: ${eventContext.nowQueuing}',
            color: colorScheme.primaryContainer,
            leading: Icon(
              LucideIcons.radio,
              color: colorScheme.onPrimaryContainer,
            ),
            titleStyle: TextStyle(
              color: colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        if (eventContext.announcements.isNotEmpty)
          BearingsCard(
            title: 'Announcements',
            subtitle: eventContext.announcements
                .map((announcement) => announcement.text)
                .join('\n'),
            leading: const Icon(LucideIcons.megaphone, size: 18),
          ),
      ],
    );
  }
}
