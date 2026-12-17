import 'package:beariscope/providers/current_event_provider.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:ui/widgets/bearings_popup_menu.dart';
import 'package:ui/widgets/bearings_alert_dialog.dart';
import 'package:beariscope/pages/picklists/picklist_emoji.dart';
// dart format width=120

import 'dart:async';

import 'package:beariscope/pages/picklists/picklist_options_sheet.dart';
import 'package:beariscope/pages/picklists/picklist_presence.dart';
import 'package:beariscope/pages/picklists/picklist_team_quick_view_sheet.dart';

import 'package:beariscope/pages/picklists/picklist_presence_stack.dart';

import 'dart:math' as math;

import 'package:beariscope/pages/gamepacks/gamepack_displays.dart';
import 'package:beariscope/pages/picklists/picklist_model.dart';
import 'package:beariscope/pages/picklists/picklist_provider.dart';
import 'package:beariscope/pages/team_lookup/team_model.dart';
import 'package:beariscope/pages/team_lookup/team_providers.dart';
import 'package:beariscope/pages/team_lookup/team_sorting.dart';
import 'package:beariscope/providers/rankings_provider.dart';
import 'package:beariscope/widgets/editor_draggable.dart';
import 'package:ui/widgets/bearings_modal.dart';
import 'package:ui/widgets/bearings_search_bar.dart';
import 'package:ui/widgets/bearings_status_view.dart';
import 'package:beariscope/widgets/screenshot_guard.dart';
import 'package:beariscope/widgets/team_card.dart';
import 'package:beariscope/utils/competition_media_display.dart';
import 'package:core/core.dart' show GamePackValue;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:ui/widgets/bearings_spinner.dart';

final _eventTeamAvatarsProvider = Provider.autoDispose((ref) {
  final media = ref.watch(eventTeamMediaProvider).value ?? const [];
  final avatars = <String, Uint8List>{};
  for (final record in media) {
    if (!record.isAvatar) continue;
    final bytes = record.avatarBytes;
    if (bytes == null) continue;
    for (final team in record.teams) {
      if (record.preferred || !avatars.containsKey(team.id)) {
        avatars[team.id] = bytes;
      }
    }
  }
  return avatars;
});

class PicklistEditorPage extends ConsumerStatefulWidget {
  final String picklistId;

  const PicklistEditorPage({super.key, required this.picklistId});

  @override
  ConsumerState<PicklistEditorPage> createState() => _PicklistEditorPageState();
}

class _PicklistEditorPageState extends ConsumerState<PicklistEditorPage>
    with SingleTickerProviderStateMixin {
  static const _collapsedSheetHeight = 64.0;

  final _dragPosition = ValueNotifier<Offset?>(null);
  final _dragPresentation = _DragPresentation();
  final _sheetHeight = ValueNotifier<double>(_collapsedSheetHeight);
  late final AnimationController _sheetController;
  late Animation<double> _sheetAnimation;
  Timer? _copyResetTimer;
  PicklistLibraryNotifier? _library;
  bool _showCopyCheck = false;
  bool _mobileLibraryExpanded = false;
  bool _isDesktopLayout = false;
  bool _draggingSheet = false;
  double _safeAreaBottom = 0;
  String? _draggingTeam;

  bool get _isDraggingTeam => _draggingTeam != null;
  double _mobileMaxHeight = 560;

  double get _collapsedSheetExtent => _collapsedSheetHeight + _safeAreaBottom;

  PicklistPresence? _presence;

  @override
  void initState() {
    super.initState();
    _sheetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _sheetAnimation = const AlwaysStoppedAnimation(_collapsedSheetHeight);
    _sheetController.addListener(() {
      if (!_draggingSheet) _sheetHeight.value = _sheetAnimation.value;
    });
    _library = ref.read(picklistLibraryProvider.notifier);
    _presence = _library!.open(widget.picklistId);
    ref.listenManual(picklistLibraryProvider, (_, _) {
      final updated = _library?.open(widget.picklistId);
      if (!identical(updated, _presence) && mounted) {
        setState(() => _presence = updated);
      }
    });
  }

  @override
  void didUpdateWidget(covariant PicklistEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.picklistId != widget.picklistId) {
      _library?.close(oldWidget.picklistId);
      _presence = _library?.open(widget.picklistId);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final previousCollapsedExtent = _collapsedSheetExtent;
    _safeAreaBottom = MediaQuery.paddingOf(context).bottom;
    if ((_sheetHeight.value - previousCollapsedExtent).abs() < .5) {
      _sheetHeight.value = _collapsedSheetExtent;
    }
  }

  @override
  void dispose() {
    _library?.close(widget.picklistId);
    _copyResetTimer?.cancel();
    _sheetController.dispose();
    _sheetHeight.dispose();
    _dragPosition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picklist = ref
        .watch(picklistLibraryProvider)
        .where((item) => item.id == widget.picklistId)
        .firstOrNull;
    if (picklist == null) {
      final shared = ref.watch(sharedPicklistsProvider);
      if (shared?.isLoading ?? false) {
        return const ScreenshotGuard(
          child: Scaffold(body: Center(child: CircularProgressIndicator())),
        );
      }
      return ScreenshotGuard(child: _missingPicklist());
    }

    _library ??= ref.read(picklistLibraryProvider.notifier);
    final presence = _presence;
    final canEdit = _library!.canEdit(picklist);
    final sharedOffline =
        picklist.mode == PicklistMode.multiplayer &&
        ref.watch(sharedPicklistsOfflineProvider);

    return ScreenshotGuard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 850;
          _isDesktopLayout = desktop;

          final editor = _PicklistSurface(
            picklist: picklist,
            canEdit: canEdit,
            isDraggingTeam: _isDraggingTeam,
            dragPosition: _dragPosition,
            onDraggingChanged: _setTeamDragging,
            onInsertTeam: (teamKey, index) =>
                _insertTeam(picklist, teamKey, index),
            onRemoveTeam: (teamKey) => _removeTeam(picklist, teamKey),
          );

          return _DragPresentationScope(
            presentation: _dragPresentation,
            child: Scaffold(
              appBar: AppBar(
                backgroundColor: Theme.of(context).colorScheme.surface,
                scrolledUnderElevation: 0,
                surfaceTintColor: Colors.transparent,
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: Divider(height: 1, thickness: 1),
                ),
                leading: IconButton(
                  tooltip: 'Back to Picklists',
                  onPressed: () => context.go('/picklists'),
                  icon: const Icon(LucideIcons.arrowLeft),
                ),
                titleSpacing: 0,
                title: Tooltip(
                  message: canEdit ? 'Edit picklist' : picklist.title,
                  child: TextButton(
                    onPressed: canEdit
                        ? () => showPicklistOptions(context, ref, picklist)
                        : null,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(48, 48),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PicklistEmoji(picklist.emoji, size: 26),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            picklist.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (canEdit) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.expand_more, size: 20),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  if (presence != null)
                    PicklistPresenceStack(presence: presence),
                  if (desktop)
                    IconButton(
                      tooltip: 'Copy team numbers',
                      onPressed: picklist.teamKeys.isEmpty
                          ? null
                          : () => _copyTeams(picklist.teamKeys),
                      icon: AnimatedSwitcher(
                        duration: _motionDuration(context),
                        child: Icon(
                          _showCopyCheck ? LucideIcons.check : LucideIcons.copy,
                          key: ValueKey(_showCopyCheck),
                        ),
                      ),
                    ),
                  if (canEdit || !desktop)
                    BearingsPopupMenu.overflow(
                      tooltip: 'Picklist options',
                      menuChildren: [
                        if (!desktop)
                          BearingsMenuItem(
                            leadingIcon: const Icon(LucideIcons.copy),
                            onPressed: picklist.teamKeys.isEmpty
                                ? null
                                : () => _copyTeams(picklist.teamKeys),
                            child: const Text('Copy team numbers'),
                          ),
                        if (canEdit)
                          BearingsMenuItem(
                            destructive: true,
                            leadingIcon: const Icon(LucideIcons.trash2),
                            onPressed: () => _confirmClear(picklist),
                            child: const Text('Clear picklist'),
                          ),
                      ],
                    ),
                ],
              ),
              body: LayoutBuilder(
                builder: (context, bodyConstraints) {
                  if (sharedOffline) {
                    return Column(
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHigh,
                            child: const Text(
                              'Offline. Reconnect to edit this shared picklist.',
                            ),
                          ),
                        ),
                        Expanded(child: editor),
                      ],
                    );
                  }
                  _mobileMaxHeight = math.max(
                    _collapsedSheetExtent,
                    math.min(700, bodyConstraints.maxHeight * .8),
                  );
                  return desktop
                      ? SafeArea(
                          top: false,
                          child: _desktopBody(picklist, editor, canEdit),
                        )
                      : _mobileBody(picklist, editor, canEdit);
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _desktopBody(Picklist picklist, Widget editor, bool canEdit) {
    if (!canEdit) return editor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 340,
          child: _returnTarget(
            picklist,
            _TeamLibrary(
              returning: _isDraggingTeam,
              selectedTeamKeys: picklist.teamKeys.toSet(),
              onAdd: (teamKey) =>
                  _insertTeam(picklist, teamKey, picklist.teamKeys.length),
              onDraggingChanged: _setTeamDragging,
              onDragUpdate: (position) => _dragPosition.value = position,
            ),
          ),
        ),
        VerticalDivider(
          width: 1,
          thickness: 1,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
        Expanded(child: editor),
      ],
    );
  }

  Widget _mobileBody(Picklist picklist, Widget editor, bool canEdit) {
    if (!canEdit) return editor;
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: _collapsedSheetExtent),
          child: editor,
        ),
        ValueListenableBuilder<double>(
          valueListenable: _sheetHeight,
          builder: (context, height, _) => Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height.clamp(_collapsedSheetExtent, _mobileMaxHeight),
            child: _returnTarget(
              picklist,
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context).colorScheme.shadow
                          .withValues(alpha: .22),
                      blurRadius: 24,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  surfaceTintColor: Colors.transparent,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _toggleMobileLibrary,
                        onVerticalDragStart: (_) {
                          _draggingSheet = true;
                          _sheetController.stop();
                        },
                        onVerticalDragUpdate: (details) {
                          _sheetHeight
                              .value = (_sheetHeight.value - details.delta.dy)
                              .clamp(_collapsedSheetExtent, _mobileMaxHeight)
                              .toDouble();
                        },
                        onVerticalDragCancel: () {
                          _draggingSheet = false;
                          _snapMobileLibrary(0);
                        },
                        onVerticalDragEnd: (details) {
                          _draggingSheet = false;
                          _snapMobileLibrary(details.primaryVelocity ?? 0);
                        },
                        child: Semantics(
                          button: true,
                          label: 'Toggle team library',
                          child: _TeamLibraryHeader(
                            selectedCount: picklist.teamKeys.length,
                            expanded: height > _collapsedSheetExtent + 10,
                            returning: _isDraggingTeam,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: _safeAreaBottom),
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.topCenter,
                              minHeight: math.max(
                                160,
                                _mobileMaxHeight - _collapsedSheetExtent,
                              ),
                              maxHeight: math.max(
                                160,
                                _mobileMaxHeight - _collapsedSheetExtent,
                              ),
                              child: _TeamLibrary(
                                selectedTeamKeys: picklist.teamKeys.toSet(),
                                onAdd: (teamKey) => _insertTeam(
                                  picklist,
                                  teamKey,
                                  picklist.teamKeys.length,
                                ),
                                onDraggingChanged: _setTeamDragging,
                                onDragUpdate: (position) =>
                                    _dragPosition.value = position,
                                showHeader: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _setTeamDragging(String? value) {
    if (!mounted || _draggingTeam == value) return;
    setState(() => _draggingTeam = value);
    if (value == null) _dragPosition.value = null;
    if (value != null) FocusManager.instance.primaryFocus?.unfocus();
    if (!_isDesktopLayout) {
      _animateSheet(
        value != null
            ? _collapsedSheetExtent
            : (_mobileLibraryExpanded
                  ? _mobileMaxHeight
                  : _collapsedSheetExtent),
      );
    }
  }

  Widget _returnTarget(Picklist picklist, Widget child) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) => _removeTeam(picklist, details.data),
      builder: (context, candidates, rejected) => AnimatedContainer(
        duration: _motionDuration(context),
        curve: Curves.easeOutCubic,
        foregroundDecoration: BoxDecoration(
          color: candidates.isNotEmpty
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .12)
              : Colors.transparent,
          border: Border.all(
            color: candidates.isNotEmpty
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      ),
    );
  }

  void _removeTeam(Picklist picklist, String teamKey) {
    if (!(_library?.canEdit(picklist) ?? false)) return;
    _setTeamDragging(null);
    final index = picklist.teamKeys.indexOf(teamKey);
    if (index < 0) return;
    HapticFeedback.mediumImpact();
    unawaited(_setTeams(picklist, [...picklist.teamKeys]..removeAt(index)));
  }

  void _insertTeam(Picklist picklist, String teamKey, int index) {
    if (!(_library?.canEdit(picklist) ?? false)) return;
    if (!_isDesktopLayout && _isDraggingTeam) _mobileLibraryExpanded = false;
    _setTeamDragging(null);
    HapticFeedback.mediumImpact();

    final isNoteTemplate = teamKey.startsWith('note-template:');
    final itemKey = isNoteTemplate
        ? 'note-${DateTime.now().microsecondsSinceEpoch}'
        : teamKey;

    final teams = [...picklist.teamKeys];
    if (!isNoteTemplate) {
      final previous = teams.indexOf(itemKey);
      if (previous >= 0) {
        teams.removeAt(previous);
        if (previous < index) index--;
      }
    }
    teams.insert(index.clamp(0, teams.length), itemKey);
    unawaited(_setTeams(picklist, teams));
  }

  Future<void> _setTeams(Picklist picklist, List<String> teams) async {
    try {
      await ref
          .read(picklistLibraryProvider.notifier)
          .setTeams(picklist.id, teams, basedOn: picklist);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update the picklist: $error')),
      );
    }
  }

  void _toggleMobileLibrary() {
    HapticFeedback.lightImpact();
    _mobileLibraryExpanded = !_mobileLibraryExpanded;
    _animateSheet(
      _mobileLibraryExpanded ? _mobileMaxHeight : _collapsedSheetExtent,
    );
  }

  void _snapMobileLibrary(double velocity) {
    final midpoint = (_mobileMaxHeight + _collapsedSheetExtent) / 2;
    final expand = velocity.abs() > 150
        ? velocity < 0
        : _sheetHeight.value >= midpoint;
    _mobileLibraryExpanded = expand;
    HapticFeedback.lightImpact();
    _animateSheet(expand ? _mobileMaxHeight : _collapsedSheetExtent);
  }

  void _animateSheet(double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _sheetController.stop();
      _sheetHeight.value = target;
      return;
    }
    _sheetAnimation = Tween<double>(begin: _sheetHeight.value, end: target)
        .animate(
          CurvedAnimation(parent: _sheetController, curve: Curves.easeOutCubic),
        );
    _sheetController
      ..reset()
      ..forward();
  }

  Widget _missingPicklist() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Picklist'),
        backgroundColor: Theme.of(context).colorScheme.surface,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BearingsStatusView(
              icon: LucideIcons.listX,
              title: 'Picklist unavailable',
              subtitle: 'This picklist is not available for the current event.',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/picklists'),
              child: const Text('Back to Picklists'),
            ),
          ],
        ),
      ),
    );
  }

  void _copyTeams(List<String> teamKeys) {
    final numbers = teamKeys
        .map((key) => RegExp(r'\d+').firstMatch(key)?.group(0) ?? key)
        .join(',');
    Clipboard.setData(ClipboardData(text: numbers));
    setState(() => _showCopyCheck = true);
    _copyResetTimer?.cancel();
    _copyResetTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _showCopyCheck = false);
    });
  }

  Future<void> _confirmClear(Picklist picklist) async {
    final clear = await BearingsAlertDialog.show<bool>(
      context: context,
      title: 'Clear this picklist?',
      message: 'This removes the teams that were on the list when you opened this dialog. The picklist stays in your library.',
      actions: const [
        BearingsAlertAction(label: 'Cancel', result: false),
        BearingsAlertAction(
          label: 'Clear',
          result: true,
          role: BearingsAlertActionRole.destructive,
        ),
      ],
    );
    if (clear == true && mounted) await _setTeams(picklist, []);
  }
}

class _TeamLibraryHeader extends StatelessWidget {
  final int selectedCount;
  final bool? expanded;
  final bool returning;

  const _TeamLibraryHeader({
    required this.selectedCount,
    this.expanded,
    this.returning = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (expanded != null)
            Positioned(
              top: 8,
              child: Container(
                width: 34,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.bot, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        returning ? 'Drop to return' : 'Library',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (MediaQuery.textScalerOf(context).scale(14) <= 17)
                        Text(
                          returning
                              ? 'Return to team library'
                              : '$selectedCount teams in picklist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
                if (expanded != null)
                  Icon(
                    expanded! ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TeamLibrary extends ConsumerStatefulWidget {
  final Set<String> selectedTeamKeys;
  final ValueChanged<String> onAdd;
  final ValueChanged<String?> onDraggingChanged;
  final ValueChanged<Offset> onDragUpdate;
  final bool showHeader;
  final bool returning;

  const _TeamLibrary({
    required this.selectedTeamKeys,
    required this.onAdd,
    required this.onDraggingChanged,
    required this.onDragUpdate,
    this.showHeader = true,
    this.returning = false,
  });

  @override
  ConsumerState<_TeamLibrary> createState() => _TeamLibraryState();
}

class _TeamLibraryState extends ConsumerState<_TeamLibrary> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String? _metricId;
  Set<String> _filterIds = {};
  bool _metricAscending = false;

  final _noteControllers = <String, TextEditingController>{};
  TextEditingController _controllerFor(String key) =>
      _noteControllers.putIfAbsent(key, () => TextEditingController());

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_searchChanged);
    ref.listenManual(currentEventProvider, (previous, next) {
      if (previous != next && mounted) {
        setState(() {
          _metricId = null;
          _filterIds = {};
        });
      }
    });
  }

  void _searchChanged() => setState(() {});

  @override
  void dispose() {
    _searchController
      ..removeListener(_searchChanged)
      ..dispose();
    _searchFocusNode.dispose();
    for (final controller in _noteControllers.values) {
      controller.dispose();
    }
    _noteControllers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedSort = ref.watch(teamSortProvider);
    final event = ref.watch(currentEventProvider);
    final analysis =
        ref.watch(permissionCheckerProvider)?.canReadGamePackAnalysis == true
        ? ref.watch(gamePackEventAnalysisProvider(event)).value
        : null;
    final metrics = teamSortMetrics(analysis);
    final filters = teamFilters(analysis);
    final enabled = filters
        .where((rule) => _filterIds.contains(rule.id))
        .toList();
    final session = analysis?.session(analysis.gamePack.definition.analysis);
    final selectedMetric = metrics
        .where((binding) => binding.id == _metricId)
        .firstOrNull;
    final rankings =
        ref.watch(eventRankingsProvider).value ?? const <int, TeamRanking>{};
    final avatarByTeam = ref.watch(_eventTeamAvatarsProvider);
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          if (widget.showHeader)
            _TeamLibraryHeader(
              selectedCount: widget.selectedTeamKeys.length,
              returning: widget.returning,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: BearingsSearchBar(
                    focusNode: _searchFocusNode,
                    controller: _searchController,
                    hintText: 'Team name or number',
                    elevation: 0,
                  ),
                ),
                if (filters.isNotEmpty)
                  GamePackTeamFilterMenu(
                    filters: filters,
                    enabled: enabled.map((rule) => rule.id).toSet(),
                    onChanged: (ids) => setState(() => _filterIds = ids),
                  ),
                BearingsPopupMenu.icon(
                  tooltip: 'Sort teams',
                  icon: Icon(
                    (selectedMetric == null
                            ? selectedSort.isAscending
                            : _metricAscending)
                        ? LucideIcons.arrowUpNarrowWide
                        : LucideIcons.arrowDownWideNarrow,
                  ),
                  menuChildren: [
                    for (final sort in TeamSortOptions.values)
                      BearingsMenuItem(
                        selected:
                            selectedMetric == null && selectedSort.sort == sort,
                        onPressed: () {
                          final ascending =
                              selectedMetric == null &&
                                  selectedSort.sort == sort
                              ? !selectedSort.isAscending
                              : sort == TeamSortOptions.teamNumber ||
                                    sort == TeamSortOptions.rank;
                          setState(() => _metricId = null);
                          ref
                              .read(teamSortProvider.notifier)
                              .setSort(sort, ascending);
                        },
                        child: Text(sort.label),
                      ),
                    for (final metric in metrics)
                      BearingsMenuItem(
                        selected: selectedMetric == metric,
                        onPressed: () => setState(() {
                          _metricAscending = selectedMetric == metric
                              ? !_metricAscending
                              : metric.ascending;
                          _metricId = metric.id;
                        }),
                        child: Text(metric.label),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ref
                .watch(competitionTeamsProvider(event))
                .whenData((result) => result.requireAvailable().items)
                .when(
                  loading: () => const Center(child: BearingsSpinner()),
                  error: (error, _) =>
                      Center(child: Text('Could not load teams: $error')),
                  data: (rawTeams) {
                    final teams = rawTeams
                        .map(Team.fromCompetition)
                        .where(
                          (team) =>
                              teamMatchesSearch(team, _searchController.text) &&
                              (session == null ||
                                  teamPassesFilters(
                                    session,
                                    team.key,
                                    enabled,
                                  )),
                        )
                        .toList();
                    final values = selectedMetric == null
                        ? const <String, GamePackValue>{}
                        : sortTeamsByMetric(
                            teams,
                            analysis!,
                            selectedMetric,
                            ascending: _metricAscending,
                          );
                    if (selectedMetric == null) {
                      sortTeams(teams, selectedSort, rankings);
                    }
                    if (teams.isEmpty) {
                      return const Center(
                        child: SingleChildScrollView(
                          child: BearingsStatusView(
                            icon: LucideIcons.users,
                            title: 'No teams found',
                            subtitle: 'Try adjusting your search or selecting another event.',
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: teams.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final team = teams[index];
                        final templateKey = 'note-template:${team.key}';
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 600),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _draggableTeam(team, avatarByTeam[team.key]),
                                const SizedBox(height: 6),
                                _EditorNoteTile(
                                  noteId: templateKey,
                                  noteController: _controllerFor(templateKey),
                                  hintText: 'Note for team ${team.number}',
                                  draggable: true,
                                  onDraggingChanged: widget.onDraggingChanged,
                                  onDragUpdate: widget.onDragUpdate,
                                  action: const SizedBox.shrink(),
                                ),
                                if (values[team.key] case final value?)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                                    child: Text(
                                      '${selectedMetric!.label} · ${formatGamePackValue(value)}',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
          ),
        ],
      ),
    );
  }

  Widget _draggableTeam(Team team, [Uint8List? avatarBytes]) {
    final selected = widget.selectedTeamKeys.contains(team.key);
    return _EditorTeamTile(
      teamKey: team.key,
      team: team,
      avatarBytes: avatarBytes,
      selected: selected,
      onDraggingChanged: widget.onDraggingChanged,
      onDragUpdate: widget.onDragUpdate,
      action: IconButton(
        tooltip: selected ? 'Already in picklist' : 'Add team ${team.number}',
        onPressed: selected ? null : () => widget.onAdd(team.key),
        icon: Icon(selected ? LucideIcons.check : LucideIcons.plus, size: 20),
      ),
    );
  }
}

Duration _motionDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 220);

class _PicklistTeamCard extends StatelessWidget {
  final String teamKey;
  final Team? team;
  final Uint8List? avatarBytes;

  const _PicklistTeamCard({required this.teamKey, this.team, this.avatarBytes});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          const SizedBox(width: 12),
          SizedBox(
            width: 32,
            height: 32,
            child: avatarBytes == null
                ? Icon(LucideIcons.bot, color: colors.onSurfaceVariant)
                : Image.memory(
                    avatarBytes!,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (context, error, stackTrace) =>
                        Icon(LucideIcons.bot, color: colors.onSurfaceVariant),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  team?.number.toString() ?? teamKey.replaceFirst('frc', ''),
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  team?.name ?? 'Team',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DragPresentation {
  final feedbackKey = GlobalKey();
  Widget Function(int? rank)? cardBuilder;
}

class _DragPresentationScope extends InheritedWidget {
  final _DragPresentation presentation;

  const _DragPresentationScope({
    required this.presentation,
    required super.child,
  });

  static _DragPresentation of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_DragPresentationScope>()!
      .presentation;

  @override
  bool updateShouldNotify(_DragPresentationScope oldWidget) =>
      presentation != oldWidget.presentation;
}

/// Continue the drag in the overlay until the real destination card is ready.
class _LandingTeamCard extends StatefulWidget {
  final Rect begin;
  final Rect Function() destination;
  final Widget sourceCard;
  final Widget destinationCard;
  final VoidCallback onComplete;

  const _LandingTeamCard({
    required this.begin,
    required this.destination,
    required this.sourceCard,
    required this.destinationCard,
    required this.onComplete,
  });

  @override
  State<_LandingTeamCard> createState() => _LandingTeamCardState();
}

class _LandingTeamCardState extends State<_LandingTeamCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 300),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onComplete();
        });
    // The reorder and scroll extent must finish layout before measuring the slot.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final progress = Curves.easeOutCubic.transform(_controller.value);
      final rect = progress == 0
          ? widget.begin
          : Rect.lerp(widget.begin, widget.destination(), progress)!;
      return Positioned.fromRect(
        rect: rect,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Material(
              key: const ValueKey('picklist-landing-card'),
              // The flight already animates elevation every frame. Material's
              // implicit animation would lag behind and get cut off at landing.
              animationDuration: Duration.zero,
              elevation: 12 * (1 - progress),
              borderRadius: BorderRadius.circular(12),
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox(
                  width: rect.width,
                  height: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      widget.sourceCard,
                      Opacity(opacity: progress, child: widget.destinationCard),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// One card presentation for the library, ranked list, and drag overlay.
/// Feedback uses the source width and density, so picking up a card never reshapes it.
class _EditorTeamTile extends StatelessWidget {
  final String teamKey;
  final Team? team;
  final Uint8List? avatarBytes;
  final bool selected;
  final bool draggable;
  final int? rank;
  final Widget action;
  final ValueChanged<String?> onDraggingChanged;
  final ValueChanged<Offset> onDragUpdate;

  const _EditorTeamTile({
    required this.teamKey,
    this.team,
    this.avatarBytes,
    required this.action,
    required this.onDraggingChanged,
    required this.onDragUpdate,
    this.selected = false,
    this.draggable = true,
    this.rank,
  });

  Widget _teamContent(BuildContext context, {int? landingRank}) {
    final rank = landingRank ?? this.rank;
    return Row(
      children: [
        if (rank != null)
          SizedBox(
            width: 28,
            child: AnimatedSwitcher(
              duration: _motionDuration(context),
              child: Text(
                '$rank',
                key: ValueKey(rank),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        Expanded(
          child: _PicklistTeamCard(
            team: team,
            teamKey: teamKey,
            avatarBytes: avatarBytes,
          ),
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context, {
    int? landingRank,
    bool placeholder = false,
  }) {
    final content = _teamContent(context, landingRank: landingRank);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: placeholder ? Opacity(opacity: .2, child: content) : content,
          ),
          if (landingRank == null)
            action
          else
            const SizedBox(
              width: 48,
              height: 48,
              child: Icon(LucideIcons.gripVertical, size: 20),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final presentation = _DragPresentationScope.of(context);

      Widget present(Widget child) => AnimatedSize(
        duration: _motionDuration(context),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedOpacity(
          opacity: selected ? .5 : 1,
          duration: _motionDuration(context),
          child: child,
        ),
      );

      final card = _card(context);
      if (selected || !draggable) {
        return present(card);
      }

      final feedback = SizedBox(
        width: constraints.maxWidth,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: _motionDuration(context),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => Transform.scale(
            scale: 1 + .025 * value,
            child: Material(
              key: presentation.feedbackKey,
              animationDuration: Duration.zero,
              elevation: 12 * value,
              borderRadius: BorderRadius.circular(12),
              child: child,
            ),
          ),
          child: card,
        ),
      );
      void start() {
        presentation.cardBuilder = (rank) => _card(context, landingRank: rank);
        HapticFeedback.selectionClick();
        onDraggingChanged(teamKey);
      }

      void finish() {
        presentation.cardBuilder = null;
        onDraggingChanged(null);
      }

      return present(
        MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: EditorDraggable<String>(
            data: teamKey,
            canStart: () => presentation.cardBuilder == null,
            feedback: feedback,
            childWhenDragging: _card(context, placeholder: true),
            onDragStarted: start,
            onDragUpdate: (details) => onDragUpdate(details.globalPosition),
            onDragCompleted: finish,
            onDraggableCanceled: (_, _) => finish(),
            child: card,
          ),
        ),
      );
    },
  );
}

//note cards stuff
class _EditorNoteTile extends StatelessWidget {
  final String noteId;
  final TextEditingController? noteController;
  final String hintText;
  final bool selected;
  final bool draggable;
  final int? rank;
  final Widget action;
  final ValueChanged<String?> onDraggingChanged;
  final ValueChanged<Offset> onDragUpdate;

  const _EditorNoteTile({
    required this.noteId,
    required this.action,
    required this.onDraggingChanged,
    required this.onDragUpdate,
    this.noteController,
    this.hintText = 'Write a note',
    this.selected = false,
    this.draggable = true,
    this.rank,
  });

  Widget _noteContent(
      BuildContext context,
      {int? landingRank,
        bool isFeedback = false,
      }) {
    final rank = landingRank ?? this.rank;
    final currentText = noteController?.text ?? '';
    return Row(
      children: [
        if (rank != null)
          SizedBox(
            width: 28,
            child: AnimatedSwitcher(
              duration: _motionDuration(context),
              child: Text(
                '$rank',
                key: ValueKey(rank),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        const SizedBox (width: 12,),
        Expanded(
          child: isFeedback
              ? Text(
            currentText.trim().isEmpty ? hintText : currentText.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          )
              : Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextField(
              controller: noteController,
              maxLines: null,
              decoration: InputDecoration.collapsed(hintText: hintText),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        )
      ],
    );
  }

  Widget _card(
      BuildContext context, {
        int? landingRank,
        bool placeholder = false,
        bool isFeedback = false,
      }) {
    final content = _noteContent(context, landingRank: landingRank, isFeedback: isFeedback);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: placeholder ? Opacity(opacity: .2, child: content) : content,
          ),
          if (landingRank == null)
            action
          else
            const SizedBox(
              width: 48,
              height: 48,
              child: Icon(LucideIcons.gripVertical, size: 20),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final presentation = _DragPresentationScope.of(context);

      Widget present(Widget child) => AnimatedSize(
        duration: _motionDuration(context),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedOpacity(
          opacity: selected ? .5 : 1,
          duration: _motionDuration(context),
          child: child,
        ),
      );

      final card = _card(context);
      if (selected || !draggable) {
        return present(card);
      }

      final feedbackCard = _card(context, isFeedback: true);
      final feedback = SizedBox(
        width: constraints.maxWidth,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: _motionDuration(context),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => Transform.scale(
            scale: 1 + .025 * value,
            child: Material(
              key: presentation.feedbackKey,
              animationDuration: Duration.zero,
              elevation: 12 * value,
              borderRadius: BorderRadius.circular(12),
              child: child,
            ),
          ),
          child: feedbackCard,
        ),
      );

      void start() {
        presentation.cardBuilder = (rank) => _card(context, landingRank: rank);
        HapticFeedback.selectionClick();
        onDraggingChanged(noteId);
      }

      void finish() {
        presentation.cardBuilder = null;
        onDraggingChanged(null);
      }

      return present(
        MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: EditorDraggable<String>(
            data: noteId,
            canStart: () => presentation.cardBuilder == null,
            feedback: feedback,
            childWhenDragging: _card(context, placeholder: true),
            onDragStarted: start,
            onDragUpdate: (details) => onDragUpdate(details.globalPosition),
            onDragCompleted: finish,
            onDraggableCanceled: (_, _) => finish(),
            child: card,
          ),
        ),
      );
    },
  );
}


class _PicklistSurface extends ConsumerStatefulWidget {
  final Picklist picklist;
  final bool canEdit;
  final bool isDraggingTeam;
  final ValueNotifier<Offset?> dragPosition;
  final ValueChanged<String?> onDraggingChanged;
  final void Function(String teamKey, int index) onInsertTeam;
  final ValueChanged<String> onRemoveTeam;

  const _PicklistSurface({
    required this.picklist,
    required this.canEdit,
    required this.isDraggingTeam,
    required this.dragPosition,
    required this.onDraggingChanged,
    required this.onInsertTeam,
    required this.onRemoveTeam,
  });

  @override
  ConsumerState<_PicklistSurface> createState() => _PicklistSurfaceState();
}

class _PicklistSurfaceState extends ConsumerState<_PicklistSurface> {
  final _noteControllers = <String, TextEditingController>{};

  TextEditingController _controllerForNote(String noteId) =>
      _noteControllers.putIfAbsent(noteId, () => TextEditingController());
  bool _isNote(String key) => key.startsWith('note-');

  int get _teamCount =>
      widget.picklist.teamKeys.where((key) => !_isNote(key)).length;
  final _scrollController = ScrollController();
  Timer? _scrollTimer;
  double _scrollStep = 0;
  String? _landingTeam;
  OverlayEntry? _landingOverlay;

  void _finishLanding() {
    _landingOverlay?.remove();
    _landingOverlay?.dispose();
    _landingOverlay = null;
    if (mounted && _landingTeam != null) setState(() => _landingTeam = null);
  }

  void _acceptTeam(String teamKey, int index) {
    final presentation = _DragPresentationScope.of(context);
    final feedback = presentation.feedbackKey.currentContext
        ?.findRenderObject();
    final cardBuilder = presentation.cardBuilder;
    _finishLanding();
    if (!widget.isDraggingTeam ||
        feedback is! RenderBox ||
        cardBuilder == null ||
        MediaQuery.disableAnimationsOf(context)) {
      widget.onInsertTeam(teamKey, index);
      return;
    }
    final overlay = Overlay.of(context);
    final overlayBox = overlay.context.findRenderObject()! as RenderBox;
    final begin = MatrixUtils.transformRect(
      feedback.getTransformTo(overlayBox),
      Offset.zero & feedback.size,
    );
    final previous = widget.picklist.teamKeys.indexOf(teamKey);
    final rank = (index - (previous >= 0 && previous < index ? 1 : 0)).clamp(
      0,
      widget.picklist.teamKeys.length - (previous >= 0 ? 1 : 0),
    );
    final sourceCard = cardBuilder(null);
    final destinationCard = cardBuilder(rank + 1);
    setState(() => _landingTeam = teamKey);
    widget.onInsertTeam(teamKey, index);
    _landingOverlay = OverlayEntry(
      builder: (context) => _LandingTeamCard(
        begin: begin,
        destination: () {
          final box = this.context.findRenderObject()! as RenderBox;
          final width = math.min(720.0, box.size.width - 24);
          final scroll = _scrollController.hasClients
              ? _scrollController.offset
              : 0.0;
          final offset = box.localToGlobal(
            Offset((box.size.width - width) / 2, rank * 72.0 + 4 - scroll),
            ancestor: overlayBox,
          );
          return offset & Size(width, 64);
        },
        sourceCard: sourceCard,
        destinationCard: destinationCard,
        onComplete: _finishLanding,
      ),
    );
    overlay.insert(_landingOverlay!);
  }

  @override
  void initState() {
    super.initState();
    widget.dragPosition.addListener(_dragMoved);
  }

  void _dragMoved() {
    final position = widget.dragPosition.value;
    if (position == null) {
      _stopScrolling();
    } else {
      _trackDrag(position);
    }
  }

  @override
  void didUpdateWidget(covariant _PicklistSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isDraggingTeam) _stopScrolling();
  }

  void _stopScrolling() {
    _scrollTimer?.cancel();
    _scrollTimer = null;
    _scrollStep = 0;
  }

  void _trackDrag(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox;
    final local = box.globalToLocal(globalPosition);
    if (local.dx < 0 ||
        local.dx > box.size.width ||
        local.dy < 0 ||
        local.dy > box.size.height) {
      _stopScrolling();
      return;
    }
    final y = local.dy;
    _scrollStep = y < 90 ? -8 : (y > box.size.height - 72 ? 8 : 0);
    if (_scrollStep == 0) {
      _stopScrolling();
      return;
    }
    _scrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      _scrollController.jumpTo(
        (position.pixels + _scrollStep).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  void dispose() {
    _landingOverlay?.remove();
    _landingOverlay?.dispose();
    _stopScrolling();
    widget.dragPosition.removeListener(_dragMoved);
    _scrollController.dispose();
    for (final controller in _noteControllers.values) {
      controller.dispose();
    }
    _noteControllers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final teams = widget.picklist.teamKeys;
    final resolvedTeams = {
      for (final team
          in ref
                  .watch(
                    competitionTeamsProvider(ref.watch(currentEventProvider)),
                  )
                  .value
                  ?.items ??
              const [])
        team.id: Team.fromCompetition(team),
    };
    final avatarByTeam = ref.watch(_eventTeamAvatarsProvider);
    if (!widget.canEdit) {
      if (teams.isEmpty) return const SizedBox.expand();
      return _AnimatedRanking(
        teamKeys: teams,
        controller: _scrollController,
        itemBuilder: (context, index) => Center(
          key: ValueKey(teams[index]),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  if (_isNote(teams[index]))
                    _EditorNoteTile(
                      noteId: teams[index],
                      noteController: _controllerForNote(teams[index]),
                      rank: index + 1,
                      draggable: false,
                      onDraggingChanged: widget.onDraggingChanged,
                      onDragUpdate: (position) =>
                      widget.dragPosition.value = position,
                      action: const SizedBox.shrink(),
                    )
                  else
                    _EditorTeamTile(
                      teamKey: teams[index],
                      team: resolvedTeams[teams[index]],
                      avatarBytes: avatarByTeam[teams[index]],
                      rank: index + 1,
                      onDraggingChanged: widget.onDraggingChanged,
                      onDragUpdate: (position) =>
                      widget.dragPosition.value = position,
                      action: const SizedBox.shrink(),
                    ),
                ],
              )
            ),
          ),
        ),
      );
    }
    return DragTarget<String>(
      onWillAcceptWithDetails: (_) => false,

      onLeave: (_) => _stopScrolling(),
      builder: (context, candidates, rejected) => teams.isEmpty
          ? _InsertionDropZone(
              active: widget.isDraggingTeam,
              index: 0,
              expandedEmptyState: true,
              onAccept: _acceptTeam,
            )
          : _AnimatedRanking(
              teamKeys: teams,
              landingTeam: _landingTeam,
              controller: _scrollController,
              insertionBuilder: (context, index) => widget.isDraggingTeam
                  ? _InsertionDropZone(
                      active: true,
                      index: index,
                      onAccept: _acceptTeam,
                    )
                  : const SizedBox.shrink(),
              leadingInsertionBuilder: (context, index) => widget.isDraggingTeam
                  ? _InsertionDropZone(
                      active: true,
                      index: index,
                      onAccept: _acceptTeam,
                      alignment: Alignment.topCenter,
                    )
                  : const SizedBox.shrink(),
              trailingInsertionBuilder: (context, index) =>
                  widget.isDraggingTeam
                  ? _InsertionDropZone(
                      active: true,
                      index: index,
                      onAccept: _acceptTeam,
                      fillAvailableSpace: true,
                      alignment: Alignment.topCenter,
                      dividerTop: 36,
                    )
                  : const SizedBox.shrink(),
              itemBuilder: (context, index) => Center(
                key: ValueKey(teams[index]),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: IgnorePointer(
                      ignoring: _landingTeam == teams[index],
                      child: Opacity(
                        opacity: _landingTeam == teams[index] ? 0 : 1,
                        child: _EditorTeamTile(
                          teamKey: teams[index],
                          team: resolvedTeams[teams[index]],
                          avatarBytes: avatarByTeam[teams[index]],
                          rank: index + 1,
                          onDraggingChanged: widget.onDraggingChanged,
                          onDragUpdate: (position) =>
                              widget.dragPosition.value = position,
                          action: BearingsPopupMenu.icon(
                            icon: const Icon(
                              LucideIcons.gripVertical,
                              size: 20,
                            ),
                            tooltip: 'Team actions',
                            menuChildren: [
                              if (resolvedTeams[teams[index]] case final team?)
                                BearingsMenuItem(
                                  leadingIcon: const Icon(LucideIcons.info),
                                  onPressed: () async {
                                    final diveDeeper =
                                        await BearingsModal.show<bool>(
                                          context,
                                          builder: (_) =>
                                              PicklistTeamQuickViewSheet(
                                                team: team,
                                              ),
                                        );
                                    if (!context.mounted ||
                                        diveDeeper != true) {
                                      return;
                                    }
                                    Navigator.of(
                                      context,
                                      rootNavigator: true,
                                    ).push(
                                      MaterialPageRoute(
                                        builder: (context) => TeamDetailsPage(
                                          teamName: team.name,
                                          teamNumber: team.number,
                                          teamWebsite: team.website,
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('View team details'),
                                ),
                              if (index > 0)
                                BearingsMenuItem(
                                  leadingIcon: const Icon(LucideIcons.moveUp),
                                  onPressed: () => widget.onInsertTeam(
                                    teams[index],
                                    index - 1,
                                  ),
                                  child: const Text('Move up'),
                                ),
                              if (index < teams.length - 1)
                                BearingsMenuItem(
                                  leadingIcon: const Icon(LucideIcons.moveDown),
                                  onPressed: () => widget.onInsertTeam(
                                    teams[index],
                                    index + 2,
                                  ),
                                  child: const Text('Move down'),
                                ),
                              BearingsMenuItem(
                                leadingIcon: const Icon(
                                  LucideIcons.squareMinus,
                                ),
                                destructive: true,
                                onPressed: () =>
                                    widget.onRemoveTeam(teams[index]),
                                child: const Text('Remove from list'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Keep cards mounted by team identity so every affected row slides to its rank.
/// Rows have a fixed 64-pixel card and 8 pixels of spacing, including during drag.
class _AnimatedRanking extends StatelessWidget {
  final List<String> teamKeys;
  final String? landingTeam;
  final ScrollController controller;
  final IndexedWidgetBuilder itemBuilder;
  final IndexedWidgetBuilder? insertionBuilder;
  final IndexedWidgetBuilder? leadingInsertionBuilder;
  final IndexedWidgetBuilder? trailingInsertionBuilder;

  const _AnimatedRanking({
    required this.teamKeys,
    required this.controller,
    required this.itemBuilder,
    this.insertionBuilder,
    this.leadingInsertionBuilder,
    this.trailingInsertionBuilder,
    this.landingTeam,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      controller: controller,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SizedBox(
        height: math.max(constraints.maxHeight, teamKeys.length * 72.0 + 24),
        child: Stack(
          children: [
            for (var index = 0; index < teamKeys.length; index++)
              AnimatedPositioned(
                key: ValueKey(teamKeys[index]),
                duration: teamKeys[index] == landingTeam
                    ? Duration.zero
                    : _motionDuration(context),
                curve: Curves.easeOutCubic,
                top: index * 72.0,
                left: 0,
                right: 0,
                child: itemBuilder(context, index),
              ),
            if (leadingInsertionBuilder != null)
              Positioned(
                key: const ValueKey('picklist-insertion-0'),
                top: 0,
                height: 36,
                left: 0,
                right: 0,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: SizedBox.expand(
                      child: leadingInsertionBuilder!(context, 0),
                    ),
                  ),
                ),
              ),
            if (insertionBuilder != null)
              for (var index = 1; index < teamKeys.length; index++)
                Positioned(
                  key: ValueKey('picklist-insertion-$index'),
                  top: index * 72.0 - 36,
                  height: 72,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: SizedBox.expand(
                        child: insertionBuilder!(context, index),
                      ),
                    ),
                  ),
                ),
            if (trailingInsertionBuilder != null)
              Positioned(
                key: ValueKey('picklist-insertion-${teamKeys.length}'),
                top: (teamKeys.length - 1) * 72.0 + 36,
                bottom: 0,
                left: 0,
                right: 0,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: SizedBox.expand(
                      child: trailingInsertionBuilder!(
                        context,
                        teamKeys.length,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _InsertionDropZone extends StatelessWidget {
  final bool active;
  final int index;
  final bool expandedEmptyState;
  final bool fillAvailableSpace;
  final Alignment alignment;
  final double? dividerTop;
  final void Function(String teamKey, int index) onAccept;

  const _InsertionDropZone({
    required this.active,
    required this.index,
    required this.onAccept,
    this.expandedEmptyState = false,
    this.fillAvailableSpace = false,
    this.alignment = Alignment.center,
    this.dividerTop,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DragTarget<String>(
      onWillAcceptWithDetails: (_) {
        HapticFeedback.selectionClick();
        return true;
      },
      onAcceptWithDetails: (details) => onAccept(details.data, index),
      builder: (context, candidates, rejected) {
        final hovering = candidates.isNotEmpty;
        if (!expandedEmptyState) {
          return SizedBox(
            height: fillAvailableSpace ? null : 8,
            child: dividerTop == null
                ? Align(
                    alignment: alignment,
                    child: _InsertionDivider(hovering: hovering),
                  )
                : Stack(
                    children: [
                      Positioned(
                        top: dividerTop,
                        left: 0,
                        right: 0,
                        child: _InsertionDivider(hovering: hovering),
                      ),
                    ],
                  ),
          );
        }
        return AnimatedContainer(
          duration: _motionDuration(context),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: hovering ? colors.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hovering || active ? colors.primary : Colors.transparent,
            ),
          ),
          alignment: Alignment.center,
          child: SingleChildScrollView(
            child: BearingsStatusView(
              icon: LucideIcons.listPlus,
              iconColor: colors.primary,
              title: hovering ? 'Drop to add first' : 'Picklist is empty',
              subtitle: hovering ? null : 'Drag from the library to add',
            ),
          ),
        );
      },
    );
  }
}

class _InsertionDivider extends StatelessWidget {
  final bool hovering;

  const _InsertionDivider({required this.hovering});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: _motionDuration(context),
    height: 3,
    margin: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: hovering
          ? Theme.of(context).colorScheme.primary
          : Colors.transparent,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}