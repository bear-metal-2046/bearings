import 'dart:async';
import 'dart:convert';

import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

part 'audit_detail_page.dart';
part 'audit_sentences.dart';

String auditHistoryLocation(String type, String id) => Uri(
  path: '/audit',
  queryParameters: {'type': type, 'entityId': id},
).toString();

const _actions = {
  'create': 'Created',
  'update': 'Updated',
  'delete': 'Deleted',
  'block': 'Blocked account',
  'unblock': 'Unblocked account',
  'password_reset_sent': 'Sent password reset',
  'password_setup_sent': 'Sent setup email',
  'device_revoked': 'Unlinked device',
  'all_devices_revoked': 'Unlinked all devices',
};

String _entityType(String value) => switch (value) {
  'identity.user' => 'User',
  'authorization.role' => 'Role',
  'strategy.picklist' => 'Picklist',
  'scouting.scout' => 'Scout',
  'gamepack' => 'GamePack',
  'gamepack.assignment' => 'GamePack assignment',
  'gamepack.fixture' => 'GamePack fixture',
  'gamepack.report' => 'Scouting report',
  _ => _humanize(value),
};

typedef _Filters = ({
  String? actor,
  String? type,
  String? entityId,
  String? action,
  DateTimeRange? dates,
  bool system,
});

const _noFilters = (
  actor: null,
  type: null,
  entityId: null,
  action: null,
  dates: null,
  system: false,
);

class AuditPage extends ConsumerStatefulWidget {
  const AuditPage({super.key, this.entityType, this.entityId});

  final String? entityType;
  final String? entityId;

  @override
  ConsumerState<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends ConsumerState<AuditPage> {
  late _Filters _filters;
  final _entries = <Json>[];
  final _scrollController = ScrollController();
  Timer? _refreshTimer;
  List<String> _types = [];
  String? _next;
  Object? _error;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _filters = (
      actor: null,
      type: widget.entityType,
      entityId: widget.entityId,
      action: null,
      dates: null,
      system: false,
    );
    _scrollController.addListener(_loadWhenNearEnd);
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_loading &&
          _error == null &&
          _scrollController.hasClients &&
          _scrollController.position.pixels < 40) {
        _load(refresh: true);
      }
    });
    Future.microtask(() {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _loadWhenNearEnd() {
    if (_loading ||
        _next == null ||
        _error != null ||
        !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.extentAfter < 500) _load(more: true);
  }

  Future<void> _load({bool more = false, bool refresh = false}) async {
    if (refresh && _loading) return;
    if (more && (_loading || _next == null)) return;
    final request = ++_request;
    final filters = _filters;
    final dates = filters.dates;
    final cursor = more ? _next : null;
    if (!refresh) {
      setState(() {
        _loading = true;
        _error = null;
        if (!more) {
          _entries.clear();
          _next = null;
        }
      });
    }
    try {
      final response = await ref.read(honeycombActionsProvider).audit({
        'actor': ?filters.actor,
        'type': ?filters.type,
        'entityId': ?filters.entityId,
        'action': ?filters.action,
        if (filters.system) 'includeSystem': true,
        if (dates != null) 'from': dates.start.toUtc().toIso8601String(),
        if (dates != null)
          'until': DateTime(
            dates.end.year,
            dates.end.month,
            dates.end.day + 1,
          ).toUtc().toIso8601String(),
        'before': ?cursor,
      });
      if (!mounted || request != _request) return;
      setState(() {
        _types = (response['entityTypes'] as List).cast<String>();
        final incoming = (response['entries'] as List).cast<Json>();
        if (refresh && _entries.isNotEmpty) {
          final existing = _entries.map((entry) => entry['key']).toSet();
          _entries.insertAll(
            0,
            incoming.where((entry) => !existing.contains(entry['key'])),
          );
        } else {
          _entries.addAll(incoming);
          _next = response['next'] as String?;
        }
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadWhenNearEnd();
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      if (refresh && (error is! GroveException || error.code != 'forbidden')) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
        if (error is GroveException && error.code == 'forbidden') {
          _entries.clear();
          _next = null;
        }
      });
    }
  }

  void _apply(_Filters filters) {
    _filters = filters;
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(permissionCheckerProvider, (previous, next) {
      final old = previous?.permissions;
      final current = next?.permissions;
      if (old != null &&
          current != null &&
          (old.length != current.length || !old.containsAll(current))) {
        _types = [];
        _load();
      }
    });
    final checker = ref.watch(permissionCheckerProvider);
    final users = checker?.hasPermission(PermissionKey.usersRead) == true
        ? ref
              .watch(
                groveQueryProvider(
                  ref.watch(bearingsGroveProvider).query<GroveUser>(),
                ),
              )
              .value
              ?.items
        : null;
    final roles = checker?.hasPermission(PermissionKey.rolesRead) == true
        ? ref
              .watch(
                groveQueryProvider(
                  ref.watch(bearingsGroveProvider).query<GroveRole>(),
                ),
              )
              .value
              ?.items
        : null;
    final actors = <String, String>{
      for (final entry in _entries)
        for (final id in _actorIds(entry))
          id: _isSystemActor(id) ? 'The system' : id,
      for (final user in users ?? const <GroveUser>[])
        user.id: user.name ?? user.id,
    };
    final roleNames = {
      for (final role in roles ?? const <GroveRole>[]) role.id: role.name,
    };
    final isNarrow = !BearingsAppShellScope.isDesktopOf(context);
    final dateFormat = DateFormat.yMMMd().add_jm();
    final chips = <String>[
      if (_filters.actor case final actor?) actors[actor] ?? actor,
      if (_filters.type case final type?) _entityType(type),
      ?_filters.entityId,
      if (_filters.dates case final dates?) _dateRange(dates),
    ];

    return BearingsScaffold(
      title: const Text('Audit'),
      actions: [
        if (isNarrow) ...[
          const ServerConnectionButton(),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push('/settings'),
            icon: const ProfilePicture(size: 14),
          ),
        ],
      ],
      content: BearingsPage(
        bodyBuilder: (context, layout) {
          if (_entries.isEmpty && _loading) {
            return const Center(child: BearingsSpinner());
          }
          if (_entries.isEmpty && _error != null) {
            return BearingsStatusView(
              icon: LucideIcons.circleAlert,
              title: 'Audit history unavailable',
              subtitle: groveLoadMessage(_error!, appName: 'Admin Control'),
              action: TextButton(
                onPressed: () => _load(),
                child: const Text('Retry'),
              ),
            );
          }
          return ListView.builder(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: layout.scrollPadding,
            itemCount: _entries.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _QuickFilters(
                        filters: _filters,
                        people: {
                          for (final entry in actors.entries)
                            if (!_isSystemActor(entry.key))
                              entry.key: entry.value,
                        },
                        types: _types,
                        actorName: (id) => actors[id] ?? id,
                        onChanged: _apply,
                      ),
                    ),
                  ),
                );
              }
              if (index == _entries.length + 1) {
                if (_loading) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: BearingsSpinner()),
                  );
                }
                if (_error != null) {
                  return Center(
                    child: TextButton(
                      onPressed: () => _load(more: true),
                      child: const Text('Could not load more. Retry'),
                    ),
                  );
                }
                if (_entries.isEmpty) {
                  return SizedBox(
                    height: 300,
                    child: BearingsStatusView(
                      icon: LucideIcons.history,
                      title: chips.isEmpty
                          ? 'No audit entries'
                          : 'No matching changes',
                    ),
                  );
                }
                return const SizedBox.shrink();
              }
              final entry = _entries[index - 1];
              final day = DateTime.parse(entry['timestamp'] as String)
                  .toLocal();
              final previousDay = index > 1
                  ? DateTime.parse(_entries[index - 2]['timestamp'] as String)
                        .toLocal()
                  : null;
              final startsDay =
                  previousDay == null ||
                  day.year != previousDay.year ||
                  day.month != previousDay.month ||
                  day.day != previousDay.day;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (startsDay)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
                            child: Row(
                              spacing: 12,
                              children: [
                                Text(
                                  DateUtils.isSameDay(day, DateTime.now())
                                      ? 'Today'
                                      : DateUtils.isSameDay(
                                          day,
                                          DateTime.now().subtract(
                                            const Duration(days: 1),
                                          ),
                                        )
                                      ? 'Yesterday'
                                      : DateFormat.yMMMMd().format(day),
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                                const Expanded(child: Divider()),
                              ],
                            ),
                          ),
                        _AuditEntry(
                          key: ValueKey(entry['key']),
                          entry: entry,
                          actorNames: actors,
                          dateFormat: dateFormat,
                          roleNames: roleNames,
                          entityLabel: switch (entry['type']) {
                            'identity.user' => actors[entry['entityId']],
                            'authorization.role' =>
                              roleNames[entry['entityId']],
                            _ => null,
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

String _dateRange(DateTimeRange dates) =>
    '${DateFormat.yMMMd().format(dates.start)} – ${DateFormat.yMMMd().format(dates.end)}';

class _DateRangeModal extends StatefulWidget {
  const _DateRangeModal({this.initial});

  final DateTimeRange? initial;

  @override
  State<_DateRangeModal> createState() => _DateRangeModalState();
}

class _DateRangeModalState extends State<_DateRangeModal> {
  late DateTime? _start = widget.initial?.start;
  late DateTime? _end = widget.initial?.end;
  bool _choosingEnd = false;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return BearingsModal(
      title: 'Date range',
      size: BearingsModalSize.tall,
      actions: const [],
      primaryAction: BearingsModalPrimaryAction(
        label: 'Use date range',
        icon: LucideIcons.check,
        enabled: _start != null && _end != null,
        onPressed: () => BearingsModal.complete<DateTimeRange>(
          context,
          DateTimeRange(start: _start!, end: _end!),
        ),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(
                  _start == null
                      ? 'Start date'
                      : 'From ${DateFormat.yMMMd().format(_start!)}',
                ),
                selected: !_choosingEnd,
                onSelected: (_) => setState(() => _choosingEnd = false),
              ),
              ChoiceChip(
                label: Text(
                  _end == null
                      ? 'End date'
                      : 'To ${DateFormat.yMMMd().format(_end!)}',
                ),
                selected: _choosingEnd,
                onSelected: (_) => setState(() => _choosingEnd = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _RangeCalendar(
            start: _start,
            end: _end,
            choosingEnd: _choosingEnd,
            firstDate: DateTime(2020),
            lastDate: now,
            onDateChanged: (date) => setState(() {
              if (_choosingEnd) {
                _end = date;
              } else {
                _start = date;
                if (_end != null && _end!.isBefore(date)) _end = null;
                _choosingEnd = true;
              }
            }),
          ),
        ],
      ),
    );
  }
}

/// Month/year calendar using Lucide icons so it never relies on MaterialIcons.
class _RangeCalendar extends StatefulWidget {
  const _RangeCalendar({
    required this.start,
    required this.end,
    required this.choosingEnd,
    required this.firstDate,
    required this.lastDate,
    required this.onDateChanged,
  });

  final DateTime? start;
  final DateTime? end;
  final bool choosingEnd;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onDateChanged;

  @override
  State<_RangeCalendar> createState() => _RangeCalendarState();
}

class _RangeCalendarState extends State<_RangeCalendar> {
  late DateTime _month = _monthOf(
    widget.choosingEnd
        ? (widget.end ?? widget.start ?? widget.lastDate)
        : (widget.start ?? widget.lastDate),
  );
  bool _pickingYear = false;

  static DateTime _monthOf(DateTime date) => DateTime(date.year, date.month);

  bool _canStep(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    final first = _monthOf(widget.firstDate);
    final last = _monthOf(widget.lastDate);
    return !next.isBefore(first) && !next.isAfter(last);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = DateUtils.dateOnly(DateTime.now());
    final minSelectable = widget.choosingEnd && widget.start != null
        ? DateUtils.dateOnly(widget.start!)
        : DateUtils.dateOnly(widget.firstDate);
    final maxSelectable = DateUtils.dateOnly(widget.lastDate);
    final startDay = widget.start == null
        ? null
        : DateUtils.dateOnly(widget.start!);
    final endDay = widget.end == null ? null : DateUtils.dateOnly(widget.end!);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            TextButton.icon(
              onPressed: () => setState(() => _pickingYear = !_pickingYear),
              icon: Icon(
                _pickingYear ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: 16,
              ),
              iconAlignment: IconAlignment.end,
              label: Text(DateFormat.yMMMM().format(_month)),
            ),
            const Spacer(),
            if (!_pickingYear) ...[
              IconButton(
                tooltip: 'Previous month',
                onPressed: _canStep(-1)
                    ? () => setState(
                        () => _month = DateTime(_month.year, _month.month - 1),
                      )
                    : null,
                icon: const Icon(LucideIcons.chevronLeft, size: 18),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: _canStep(1)
                    ? () => setState(
                        () => _month = DateTime(_month.year, _month.month + 1),
                      )
                    : null,
                icon: const Icon(LucideIcons.chevronRight, size: 18),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (_pickingYear)
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 3,
            childAspectRatio: 2.2,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: [
              for (
                var year = widget.lastDate.year;
                year >= widget.firstDate.year;
                year--
              )
                ChoiceChip(
                  label: Center(child: Text('$year')),
                  selected: year == _month.year,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    final clamped = DateTime(year, _month.month);
                    final first = _monthOf(widget.firstDate);
                    final last = _monthOf(widget.lastDate);
                    _month = clamped.isBefore(first)
                        ? first
                        : (clamped.isAfter(last) ? last : clamped);
                    _pickingYear = false;
                  }),
                ),
            ],
          )
        else ...[
          Row(
            children: [
              for (final label in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          ..._buildWeeks(
            theme,
            colors,
            today,
            minSelectable,
            maxSelectable,
            startDay,
            endDay,
          ),
        ],
      ],
    );
  }

  List<Widget> _buildWeeks(
    ThemeData theme,
    ColorScheme colors,
    DateTime today,
    DateTime minSelectable,
    DateTime maxSelectable,
    DateTime? startDay,
    DateTime? endDay,
  ) {
    final daysInMonth = DateUtils.getDaysInMonth(_month.year, _month.month);
    final leadingEmpty = DateTime(_month.year, _month.month, 1).weekday % 7;
    final totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;
    final weeks = <Widget>[];

    for (var offset = 0; offset < totalCells; offset += 7) {
      weeks.add(
        Row(
          children: [
            for (var col = 0; col < 7; col++)
              Expanded(
                child: _dayCell(
                  theme,
                  colors,
                  offset + col - leadingEmpty + 1,
                  daysInMonth,
                  today,
                  minSelectable,
                  maxSelectable,
                  startDay,
                  endDay,
                ),
              ),
          ],
        ),
      );
    }
    return weeks;
  }

  Widget _dayCell(
    ThemeData theme,
    ColorScheme colors,
    int day,
    int daysInMonth,
    DateTime today,
    DateTime minSelectable,
    DateTime maxSelectable,
    DateTime? startDay,
    DateTime? endDay,
  ) {
    if (day < 1 || day > daysInMonth) return const SizedBox(height: 40);
    final date = DateTime(_month.year, _month.month, day);
    final enabled =
        !date.isBefore(minSelectable) && !date.isAfter(maxSelectable);
    final isStart = startDay != null && date == startDay;
    final isEnd = endDay != null && date == endDay;
    final selected = isStart || isEnd;
    final inRange =
        startDay != null &&
        endDay != null &&
        date.isAfter(startDay) &&
        date.isBefore(endDay);
    final isToday = date == today;

    final isSingleDayRange =
        startDay != null && endDay != null && startDay == endDay;
    final hasRange = startDay != null && endDay != null && !isSingleDayRange;

    return SizedBox(
      height: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (inRange)
            Container(height: 34, color: colors.primary.withValues(alpha: 0.16))
          else if (hasRange && isStart)
            Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                child: Container(
                  height: 34,
                  color: colors.primary.withValues(alpha: 0.16),
                ),
              ),
            )
          else if (hasRange && isEnd)
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                child: Container(
                  height: 34,
                  color: colors.primary.withValues(alpha: 0.16),
                ),
              ),
            ),
          InkWell(
            onTap: enabled ? () => widget.onDateChanged(date) : null,
            customBorder: const CircleBorder(),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.primary : null,
                border: isToday && !selected
                    ? Border.all(color: colors.primary)
                    : null,
              ),
              child: Text(
                '$day',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontWeight: selected ? FontWeight.w600 : null,
                  color: selected
                      ? colors.onPrimary
                      : enabled
                      ? colors.onSurface
                      : colors.onSurface.withValues(alpha: 0.35),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AuditEntry extends StatelessWidget {
  const _AuditEntry({
    super.key,
    required this.entry,
    required this.actorNames,
    required this.dateFormat,
    required this.roleNames,
    required this.entityLabel,
  });

  final Json entry;
  final Map<String, String> actorNames;
  final DateFormat dateFormat;
  final Map<String, String> roleNames;
  final String? entityLabel;

  @override
  Widget build(BuildContext context) {
    final group = entry['group'] as Json?;
    final actor = _who(entry, actorNames);
    final timestamp = DateTime.parse(entry['timestamp'] as String).toLocal();
    final theme = Theme.of(context);
    final actionKey = entry['action'] as String;
    final headline = _sentence(entry, actor, entityLabel: entityLabel);
    final summary = _whatChanged(entry, roleNames);
    final started = group == null
        ? null
        : DateTime.parse(group['from'] as String).toLocal();
    return Card(
      color: theme.colorScheme.surfaceContainer,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      child: InkWell(
        onTap: () => Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute(
            builder: (_) => AuditDetailPage(
              entry: entry,
              actorNames: actorNames,
              roleNames: roleNames,
              entityLabel: entityLabel,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ActionAvatar(action: actionKey, grouped: group != null),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(headline, style: theme.textTheme.titleSmall),
                    if (summary != null) ...[
                      const SizedBox(height: 4),
                      Text(summary, style: theme.textTheme.bodyMedium),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      [
                        started == null
                            ? DateFormat.jm().format(timestamp)
                            : '${DateFormat.jm().format(started)} – '
                                  '${DateFormat.jm().format(timestamp)}',
                        if (group != null)
                          '${group['count']} ${_actionNoun(actionKey)}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One-tap filters for the questions people actually ask: who, what, when.
class _QuickFilters extends StatelessWidget {
  const _QuickFilters({
    required this.filters,
    required this.people,
    required this.types,
    required this.actorName,
    required this.onChanged,
  });

  final _Filters filters;
  final Map<String, String> people;
  final List<String> types;
  final String Function(String id) actorName;
  final ValueChanged<_Filters> onChanged;

  _Filters _with({
    Object? actor = _keep,
    Object? type = _keep,
    Object? dates = _keep,
    bool? system,
  }) => (
    actor: identical(actor, _keep) ? filters.actor : actor as String?,
    type: identical(type, _keep) ? filters.type : type as String?,
    entityId: filters.entityId,
    action: filters.action,
    dates: identical(dates, _keep) ? filters.dates : dates as DateTimeRange?,
    system: system ?? filters.system,
  );

  static const _keep = Object();

  String _when(DateTimeRange? range) {
    if (range == null) return 'Any time';
    final today = DateUtils.dateOnly(DateTime.now());
    if (range.start == today && range.end == today) return 'Today';
    if (range.end == today && today.difference(range.start).inDays == 6) {
      return 'This week';
    }
    return _dateRange(range);
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final active =
        filters.actor != null ||
        filters.type != null ||
        filters.entityId != null ||
        filters.action != null ||
        filters.dates != null ||
        filters.system;
    final sortedPeople = people.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final sortedTypes = [...types]
      ..sort(
        (a, b) =>
            _entityType(a)
                .toLowerCase()
                .compareTo(_entityType(b).toLowerCase()),
      );
    final colors = Theme.of(context).colorScheme;
    final whenLabel = _when(filters.dates);
    final isToday = whenLabel == 'Today';
    final isWeek = whenLabel == 'This week';
    final isCustomDate = filters.dates != null && !isToday && !isWeek;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          BearingsPopupMenu.button(
            icon: LucideIcons.user,
            label: filters.actor == null ? 'Anyone' : actorName(filters.actor!),
            menuChildren: [
              BearingsMenuItem(
                selected: filters.actor == null,
                onPressed: () => onChanged(_with(actor: null)),
                child: const Text('Anyone'),
              ),
              for (final entry in sortedPeople)
                BearingsMenuItem(
                  selected: filters.actor == entry.key,
                  onPressed: () => onChanged(_with(actor: entry.key)),
                  child: Text(entry.value),
                ),
            ],
          ),
          BearingsPopupMenu.button(
            icon: LucideIcons.layers,
            label: filters.type == null
                ? 'Everything'
                : _entityType(filters.type!),
            menuChildren: [
              BearingsMenuItem(
                selected: filters.type == null,
                onPressed: () => onChanged(_with(type: null)),
                child: const Text('Everything'),
              ),
              for (final type in sortedTypes)
                BearingsMenuItem(
                  selected: filters.type == type,
                  onPressed: () => onChanged(_with(type: type)),
                  child: Text(_entityType(type)),
                ),
            ],
          ),
          BearingsPopupMenu.button(
            icon: LucideIcons.calendar,
            label: whenLabel,
            menuChildren: [
              BearingsMenuItem(
                selected: filters.dates == null,
                onPressed: () => onChanged(_with(dates: null)),
                child: const Text('Any time'),
              ),
              BearingsMenuItem(
                selected: isToday,
                onPressed: () => onChanged(
                  _with(
                    dates: DateTimeRange(start: today, end: today),
                  ),
                ),
                child: const Text('Today'),
              ),
              BearingsMenuItem(
                selected: isWeek,
                onPressed: () => onChanged(
                  _with(
                    dates: DateTimeRange(
                      start: today.subtract(const Duration(days: 6)),
                      end: today,
                    ),
                  ),
                ),
                child: const Text('This week'),
              ),
              BearingsMenuItem(
                selected: isCustomDate,
                onPressed: () async {
                  final range = await BearingsModal.show<DateTimeRange>(
                    context,
                    builder: (_) => _DateRangeModal(initial: filters.dates),
                  );
                  if (range != null) onChanged(_with(dates: range));
                },
                child: const Text('Choose dates…'),
              ),
            ],
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              foregroundColor: filters.system
                  ? colors.onPrimaryContainer
                  : colors.onSurface,
              backgroundColor: filters.system
                  ? colors.primaryContainer
                  : colors.surfaceContainerHigh,
            ),
            onPressed: () => onChanged(_with(system: !filters.system)),
            icon: const Icon(LucideIcons.bot, size: 17),
            label: const Text('System'),
          ),
          if (filters.entityId != null)
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                foregroundColor: colors.onPrimaryContainer,
                backgroundColor: colors.primaryContainer,
              ),
              onPressed: () => onChanged((
                actor: filters.actor,
                type: filters.type,
                entityId: null,
                action: filters.action,
                dates: filters.dates,
                system: filters.system,
              )),
              icon: const Icon(LucideIcons.x, size: 16),
              label: const Text('One record'),
            ),
          if (active)
            TextButton(
              onPressed: () => onChanged(_noFilters),
              child: const Text('Clear'),
            ),
        ],
      ),
    );
  }
}
