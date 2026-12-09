part of 'audit_page.dart';

String _humanize(String field) {
  final spaced = field
      .replaceAllMapped(
        RegExp('([a-z0-9])([A-Z])'),
        (match) => '${match[1]} ${match[2]!.toLowerCase()}',
      )
      .replaceAll(RegExp('[._]'), ' ');
  return spaced.isEmpty
      ? field
      : '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}

String _teamLabel(String key) =>
    key.startsWith('frc') && key.length > 3 ? 'Team ${key.substring(3)}' : key;

/// Tints used by every diff widget so additions and removals read the same.
class _DiffColors {
  const _DiffColors._(this.added, this.removed, this.moved, this.brightness);

  factory _DiffColors.of(BuildContext context) => _DiffColors._(
    Colors.green,
    Colors.red,
    Colors.orange,
    Theme.of(context).brightness,
  );

  final Color added;
  final Color removed;
  final Color moved;
  final Brightness brightness;

  Color fill(Color color) => color.withValues(alpha: 0.14);

  Color text(Color color) => brightness == Brightness.dark
      ? Color.lerp(color, Colors.white, 0.45)!
      : Color.lerp(color, Colors.black, 0.35)!;
}

/// Full-page view of one audit entry or one grouped editing session.
class AuditDetailPage extends StatefulWidget {
  const AuditDetailPage({
    super.key,
    required this.entry,
    required this.actorNames,
    required this.roleNames,
    required this.entityLabel,
  });

  final Json entry;
  final Map<String, String> actorNames;
  final Map<String, String> roleNames;
  final String? entityLabel;

  @override
  State<AuditDetailPage> createState() => _AuditDetailPageState();
}

class _AuditDetailPageState extends State<AuditDetailPage> {
  Json get _entry => widget.entry;

  @override
  Widget build(BuildContext context) {
    final typeKey = _entry['type'] as String;
    final id = _entry['entityId'] as String;
    final actionKey = _entry['action'] as String;
    final group = _entry['group'] as Json?;
    final multi = group != null && (group['entities'] as int? ?? 1) > 1;
    final actor = _who(_entry, widget.actorNames);
    final changes = (_entry['changes'] as List? ?? const []).cast<Json>();
    final picklist = _entry['picklist'] as Json?;
    final edits = (_entry['edits'] as List? ?? const []).cast<Json>();
    final format = DateFormat.yMMMd().add_jm();
    final when = DateTime.parse(_entry['timestamp'] as String).toLocal();
    final from = group == null
        ? null
        : DateTime.parse(group['from'] as String).toLocal();
    final title = switch (actionKey) {
      _ when group != null => 'Changes to ${_entityType(typeKey)}',
      _ => '${_actions[actionKey] ?? actionKey} ${_noun(typeKey)}',
    };
    final fieldChanges = _meaningful(
      changes.where((change) => change['field'] != 'teams' || picklist == null),
    );
    final what = _whatChanged(_entry, widget.roleNames);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    _Header(
                      action: actionKey,
                      grouped: group != null,
                      headline: _sentence(
                        _entry,
                        actor,
                        entityLabel: widget.entityLabel,
                      ),
                      summary: what,
                      subtitle: from == null
                          ? format.format(when)
                          : '${group!['count']} ${_actionNoun(actionKey)} · '
                                '${format.format(from)} – '
                                '${DateFormat.jm().format(when)}',
                      onHistory: () {
                        final router = GoRouter.maybeOf(context);
                        Navigator.of(context).pop();
                        router?.go(
                          multi
                              ? Uri(
                                  path: '/audit',
                                  queryParameters: {'type': typeKey},
                                ).toString()
                              : auditHistoryLocation(typeKey, id),
                        );
                      },
                    ),
                    if (picklist != null) _PicklistDiff(picklist: picklist),
                    if (fieldChanges.isNotEmpty)
                      _FieldChanges(
                        changes: fieldChanges,
                        roleNames: widget.roleNames,
                        created: actionKey == 'create',
                        deleted: actionKey == 'delete',
                      ),
                    if (edits.length > 1)
                      _EditTimeline(
                        edits: edits,
                        actorNames: widget.actorNames,
                        showEntity: multi,
                        noun: _noun(typeKey),
                        total: group?['count'] as int? ?? edits.length,
                      ),
                    _TechnicalDetails(
                      entry: _entry,
                      actorNames: widget.actorNames,
                      showEntityId: !multi,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _actionNoun(String action) => switch (action) {
  'create' => 'creations',
  'delete' => 'deletions',
  _ => 'edits',
};

/// Tinted circular icon matching the action type.
class _ActionAvatar extends StatelessWidget {
  const _ActionAvatar({
    required this.action,
    required this.grouped,
    this.radius = 20,
  });

  final String action;
  final bool grouped;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final (Color bg, Color fg) = switch (action) {
      'create' || 'unblock' => (
        Colors.green.withValues(alpha: dark ? 0.22 : 0.14),
        dark
            ? Color.lerp(Colors.green, Colors.white, 0.45)!
            : Color.lerp(Colors.green, Colors.black, 0.35)!,
      ),
      'delete' ||
      'block' ||
      'device_revoked' ||
      'all_devices_revoked' => (colors.errorContainer, colors.onErrorContainer),
      'password_reset_sent' || 'password_setup_sent' => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      _ => (colors.primaryContainer, colors.onPrimaryContainer),
    };
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Icon(_actionIcon(action, grouped), size: radius * 0.95, color: fg),
    );
  }
}

IconData _actionIcon(String action, bool grouped) => switch (action) {
  'update' when grouped => LucideIcons.listOrdered,
  'create' => LucideIcons.plus,
  'delete' => LucideIcons.trash2,
  'block' => LucideIcons.ban,
  'unblock' => LucideIcons.circleCheck,
  'password_reset_sent' || 'password_setup_sent' => LucideIcons.mail,
  'device_revoked' || 'all_devices_revoked' => LucideIcons.logOut,
  _ => LucideIcons.pencil,
};

/// Identifiers and raw data, kept out of sight unless someone goes looking.
class _TechnicalDetails extends StatefulWidget {
  const _TechnicalDetails({
    required this.entry,
    required this.actorNames,
    required this.showEntityId,
  });

  final Json entry;
  final Map<String, String> actorNames;
  final bool showEntityId;

  @override
  State<_TechnicalDetails> createState() => _TechnicalDetailsState();
}

class _TechnicalDetailsState extends State<_TechnicalDetails> {
  bool _open = false;
  bool _raw = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = widget.entry;
    return Card(
      color: theme.colorScheme.surfaceContainer,
      margin: EdgeInsets.zero,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Technical details',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Icon(
                    _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.showEntityId)
                    _MetaRow('Record ID', entry['entityId'] as String),
                  for (final actorId in _actorIds(entry))
                    _MetaRow('Actor ID', actorId),
                  _MetaRow('Entry', entry['key'] as String),
                  _MetaRow('Type', entry['type'] as String),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => setState(() => _raw = !_raw),
                        icon: Icon(
                          _raw ? LucideIcons.eyeOff : LucideIcons.braces,
                          size: 16,
                        ),
                        label: Text(_raw ? 'Hide raw JSON' : 'Show raw JSON'),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(
                              text: const JsonEncoder.withIndent('  ')
                                  .convert(entry),
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied JSON')),
                          );
                        },
                        icon: const Icon(LucideIcons.copy, size: 16),
                        label: const Text('Copy JSON'),
                      ),
                    ],
                  ),
                  if (_raw)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        const JsonEncoder.withIndent('  ').convert(entry),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.action,
    required this.grouped,
    required this.headline,
    required this.summary,
    required this.subtitle,
    required this.onHistory,
  });

  final String action;
  final bool grouped;
  final String headline;
  final String? summary;
  final String subtitle;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainer,
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            _ActionAvatar(action: action, grouped: grouped, radius: 22),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(headline, style: theme.textTheme.titleMedium),
                  if (summary != null)
                    Text(summary!, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: onHistory,
                        icon: const Icon(LucideIcons.history, size: 15),
                        label: const Text('See related history'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainer,
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                ?trailing,
              ],
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow(this.name, this.value);

  final String name;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              name,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

/// A pill describing one value that was added, removed, moved or unchanged.
class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.color, this.strike = false, this.icon});

  final String text;
  final Color? color;
  final bool strike;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = _DiffColors.of(context);
    final theme = Theme.of(context);
    final foreground = color == null
        ? theme.colorScheme.onSurface
        : colors.text(color!);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color == null
            ? theme.colorScheme.surfaceContainerHighest
            : colors.fill(color!),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (icon != null) Icon(icon, size: 14, color: foreground),
          Flexible(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foreground,
                decoration: strike ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PicklistDiff extends StatefulWidget {
  const _PicklistDiff({required this.picklist});

  final Json picklist;

  @override
  State<_PicklistDiff> createState() => _PicklistDiffState();
}

class _PicklistDiffState extends State<_PicklistDiff> {
  bool _showAll = false;

  static const _collapseAbove = 12;

  @override
  Widget build(BuildContext context) {
    final colors = _DiffColors.of(context);
    final theme = Theme.of(context);
    final before = (widget.picklist['before'] as List).cast<String>();
    final after = (widget.picklist['after'] as List).cast<String>();
    final added = (widget.picklist['added'] as List).cast<String>().toSet();
    final removed = (widget.picklist['removed'] as List).cast<String>().toSet();
    final moved = {
      for (final item in (widget.picklist['moved'] as List).cast<Json>())
        item['team'] as String: item,
    };
    final collapsible =
        before.length > _collapseAbove || after.length > _collapseAbove;
    final collapsed = collapsible && !_showAll;

    Widget column(String title, List<String> teams, bool isBefore) {
      final rows = <Widget>[];
      for (final (index, team) in teams.indexed) {
        final status = isBefore
            ? (removed.contains(team)
                  ? colors.removed
                  : (moved.containsKey(team) ? colors.moved : null))
            : (added.contains(team)
                  ? colors.added
                  : (moved.containsKey(team) ? colors.moved : null));
        if (collapsed && status == null) continue;
        final move = moved[team];
        rows.add(
          _TeamRow(
            rank: index + 1,
            label: _teamLabel(team),
            color: status,
            strike: isBefore && removed.contains(team),
            trailing: move == null
                ? null
                : (isBefore ? '→ #${move['to']}' : 'from #${move['from']}'),
            icon: status == null
                ? null
                : (isBefore
                      ? (removed.contains(team)
                            ? LucideIcons.minus
                            : LucideIcons.arrowUpDown)
                      : (added.contains(team)
                            ? LucideIcons.plus
                            : LucideIcons.arrowUpDown)),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (rows.isEmpty)
            Text('Empty', style: theme.textTheme.bodyMedium)
          else
            ...rows,
        ],
      );
    }

    return _Section(
      title: 'Picklist changes (${before.length} → ${after.length} teams)',
      trailing: collapsible
          ? TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(_showAll ? 'Show changes only' : 'Show all teams'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final team in added)
                _Pill(
                  'Added ${_teamLabel(team)} at #${after.indexOf(team) + 1}',
                  color: colors.added,
                  icon: LucideIcons.plus,
                ),
              for (final team in removed)
                _Pill(
                  'Removed ${_teamLabel(team)} (was #${before.indexOf(team) + 1})',
                  color: colors.removed,
                  icon: LucideIcons.minus,
                ),
              for (final move in moved.values)
                _Pill(
                  'Moved ${_teamLabel(move['team'] as String)} '
                  'from #${move['from']} to #${move['to']}',
                  color: colors.moved,
                  icon: LucideIcons.arrowUpDown,
                ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final left = column('Before', before, true);
              final right = column('After', after, false);
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [left, right],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 24,
                children: [
                  Expanded(child: left),
                  Expanded(child: right),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TeamRow extends StatelessWidget {
  const _TeamRow({
    required this.rank,
    required this.label,
    this.color,
    this.strike = false,
    this.trailing,
    this.icon,
  });

  final int rank;
  final String label;
  final Color? color;
  final bool strike;
  final String? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = _DiffColors.of(context);
    final theme = Theme.of(context);
    final foreground = color == null
        ? theme.colorScheme.onSurface
        : colors.text(color!);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color == null ? null : colors.fill(color!),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        spacing: 10,
        children: [
          SizedBox(
            width: 32,
            child: Text(
              '#$rank',
              style: theme.textTheme.bodySmall?.copyWith(
                color: foreground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foreground,
                decoration: strike ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          if (icon != null) Icon(icon, size: 14, color: foreground),
        ],
      ),
    );
  }
}

class _EditTimeline extends StatefulWidget {
  const _EditTimeline({
    required this.edits,
    required this.actorNames,
    required this.showEntity,
    required this.noun,
    required this.total,
  });

  final List<Json> edits;
  final Map<String, String> actorNames;
  final bool showEntity;
  final String noun;
  final int total;

  @override
  State<_EditTimeline> createState() => _EditTimelineState();
}

class _EditTimelineState extends State<_EditTimeline> {
  static const _page = 20;
  int _visible = _page;

  List<Json> get edits => widget.edits;
  Map<String, String> get actorNames => widget.actorNames;
  bool get showEntity => widget.showEntity;
  String get noun => widget.noun;

  String _summary(Json edit) {
    final picklist = edit['picklist'] as Json?;
    final parts = <String>[];
    if (picklist != null) {
      final added = (picklist['added'] as List).cast<String>();
      final removed = (picklist['removed'] as List).cast<String>();
      final moved = (picklist['moved'] as List).cast<Json>();
      for (final team in added) {
        parts.add('Added ${_teamLabel(team)}');
      }
      for (final team in removed) {
        parts.add('Removed ${_teamLabel(team)}');
      }
      for (final move in moved) {
        parts.add(
          'Moved ${_teamLabel(move['team'] as String)} '
          '#${move['from']} → #${move['to']}',
        );
      }
    }
    final fields = [
      for (final field in (edit['fields'] as List? ?? const []).cast<String>())
        if (!_noiseFields.contains(field)) field,
    ];
    if (fields.isNotEmpty && edit['action'] == 'update') {
      parts.add('Changed ${fields.map(_humanize).join(', ').toLowerCase()}');
    }
    if (showEntity || edit['action'] != 'update') {
      parts.insert(0, edit['label'] as String? ?? 'a $noun');
    }
    return parts.isEmpty ? 'No visible change' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = DateFormat.jms();
    return _Section(
      title: 'Edit timeline (${widget.total})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          // Newest first, matching the audit list.
          for (final (index, edit) in edits.take(_visible).indexed)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Column(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: index == 0
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 84,
                  child: Text(
                    time.format(
                      DateTime.parse(edit['timestamp'] as String).toLocal(),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${_isSystemActor(edit['actor'] as String) ? 'The system' : actorNames[edit['actor']] ?? edit['actor']}: '
                    '${_summary(edit)}',
                  ),
                ),
              ],
            ),
          if (_visible < edits.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _visible += _page),
                child: Text('Show more (${edits.length - _visible} left)'),
              ),
            )
          else if (edits.length < widget.total)
            Text(
              'Showing the latest ${edits.length} of ${widget.total}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _FieldChanges extends StatelessWidget {
  const _FieldChanges({
    required this.changes,
    required this.roleNames,
    required this.created,
    required this.deleted,
  });

  final List<Json> changes;
  final Map<String, String> roleNames;
  final bool created;
  final bool deleted;

  String _item(String field, Object? value) => switch (field) {
    'roles' => roleNames[value] ?? 'Unknown role',
    'permissions' => _humanize('$value'),
    _ => '$value',
  };

  String _scalar(String field, Object? value) {
    if (value == null) return 'None';
    if (value is Map || value is List) {
      return const JsonEncoder.withIndent('  ').convert(value);
    }
    if (value is String && value.isEmpty) return 'Empty';
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Section(
      title: created
          ? 'Initial values'
          : deleted
          ? 'Final values'
          : 'Changes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final change in changes)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text(
                  _humanize(change['field'] as String),
                  style: theme.textTheme.labelLarge,
                ),
                _body(context, change),
              ],
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, Json change) {
    final field = change['field'] as String;
    final before = change['before'];
    final after = change['after'];
    final colors = _DiffColors.of(context);
    final listLike =
        (before is List || before == null) &&
        (after is List || after == null) &&
        (before is List || after is List) &&
        [
          ...?(before as List?),
          ...?(after as List?),
        ].every((item) => item is! Map && item is! List);
    if (listLike) {
      final from = [...?before].map((e) => '$e').toList();
      final to = [...?after].map((e) => '$e').toList();
      final removed = from.where((item) => !to.contains(item)).toList();
      final added = to.where((item) => !from.contains(item)).toList();
      final kept = to.where(from.contains).toList();
      if (removed.isEmpty && added.isEmpty) {
        return const Text('Order changed');
      }
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in added)
            _Pill(
              _item(field, item),
              color: colors.added,
              icon: LucideIcons.plus,
            ),
          for (final item in removed)
            _Pill(
              _item(field, item),
              color: colors.removed,
              icon: LucideIcons.minus,
              strike: true,
            ),
          for (final item in kept) _Pill(_item(field, item)),
        ],
      );
    }
    Widget box(String title, String text, Color? color) {
      final theme = Theme.of(context);
      final structured = text.contains('\n');
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color == null
              ? theme.colorScheme.surfaceContainerHighest
              : colors.fill(color),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              title,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color == null
                    ? theme.colorScheme.onSurfaceVariant
                    : colors.text(color),
              ),
            ),
            Text(
              text,
              style: structured
                  ? theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace')
                  : theme.textTheme.bodyMedium,
            ),
          ],
        ),
      );
    }

    final hasBefore = change.containsKey('before');
    final hasAfter = change.containsKey('after');
    final left = hasBefore
        ? box(
            deleted ? 'Value' : 'Before',
            _scalar(field, before),
            colors.removed,
          )
        : null;
    final right = hasAfter
        ? box(created ? 'Value' : 'After', _scalar(field, after), colors.added)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxes = [?left, ?right];
        if (boxes.length == 1 || constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: boxes,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [for (final item in boxes) Expanded(child: item)],
        );
      },
    );
  }
}
