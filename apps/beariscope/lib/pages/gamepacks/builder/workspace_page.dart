import 'dart:async';
import 'dart:convert';

import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/widgets/grove_presence_stack.dart';
import 'package:core/core.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/gamepack_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';

import 'analysis_editor.dart';
import 'builder_help.dart';
import 'design.dart';
import 'fixture.dart';
import 'fixture_editor.dart';
import 'form_editor.dart';
import 'team_card_editor.dart';
import 'sorting_editor.dart';
import 'worksheet_editor.dart';
import 'workspace_dock.dart';

class GamePackWorkspacePage extends ConsumerStatefulWidget {
  const GamePackWorkspacePage({
    super.key,
    required this.gamePackId,
    this.event,
  });

  final String gamePackId;
  final String? event;

  @override
  ConsumerState<GamePackWorkspacePage> createState() =>
      _GamePackWorkspacePageState();
}

typedef _ReviewIssue = ({GamePackBuilderSection? section, String message});

class _GamePackWorkspacePageState extends ConsumerState<GamePackWorkspacePage> {
  GamePackBuilderSection _section = GamePackBuilderSection.forms;
  final _visited = {GamePackBuilderSection.forms};
  final _formSelection = ValueNotifier<String?>(null);
  GamePackDockTab? _dockTray;
  GamePackDockTab? _sidebarGroup = GamePackDockTab.forms;

  late final Grove _grove = ref.read(bearingsGroveProvider);
  late final GrovePresence _presence = GrovePresence(
    _grove.watchPresence<GamePack>(widget.gamePackId),
  );

  GamePack? _basePack;
  GamePack? _pendingBase;
  GamePackDesign _design = GamePackDesign();
  GamePackDesign? _reviewed;
  List<_ReviewIssue> _issues = const [];
  String? _loadError;

  GamePackFixture? _savedFixture;
  bool _fixtureLoaded = false;
  late GamePackBuilderFixture _fixture = _loadFixture();
  bool _fixtureSaving = false;

  bool _hasPendingLocal = false;
  bool _saving = false;
  Timer? _saveTimer;
  String? _saveError;
  bool _assigning = false;
  bool _disposed = false;

  String get _activeEvent {
    if (widget.event case final event?) return event;
    return ref.read(currentEventProvider);
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_hasPendingLocal && !_saving) {
      final base = _pendingBase ?? _basePack;
      if (base != null) {
        final snapshot = _design;
        unawaited(_persistOnExit(base, snapshot));
      }
    }
    _presence.dispose();
    _formSelection.dispose();
    super.dispose();
  }

  Future<void> _persistOnExit(GamePack base, GamePackDesign snapshot) async {
    try {
      await _grove.update<GamePack>(
        widget.gamePackId,
        (_) => GamePack(id: widget.gamePackId, document: snapshot.toJson()),
        basedOn: base,
        allowOffline: false,
      );
    } on Object {
      // Ignore background flush failures after leaving or closing Grove in tests.
    }
  }

  void _open(GamePackBuilderSection section) {
    if (section != _section) FocusScope.of(context).unfocus();
    setState(() {
      _visited.add(section);
      _section = section;
      _sidebarGroup = _selectedTab.hasChoices ? _selectedTab : null;
      _dockTray = null;
    });
  }

  void _dismissTray() => setState(() => _dockTray = null);

  void _selectDockTab(GamePackDockTab tab) {
    switch (tab) {
      case GamePackDockTab.forms || GamePackDockTab.outputs:
        setState(() => _dockTray = _dockTray == tab ? null : tab);
      case GamePackDockTab.metrics:
        _open(GamePackBuilderSection.metrics);
      case GamePackDockTab.review:
        _open(GamePackBuilderSection.review);
    }
  }

  void _selectDockChoice(String id) {
    if (_dockTray == GamePackDockTab.forms) {
      _formSelection.value = id;
      _open(GamePackBuilderSection.forms);
    } else if (_dockTray == GamePackDockTab.outputs) {
      _open(GamePackBuilderSection.values.byName(id));
    }
  }

  bool get _isOutputDetail => GamePackBuilderSection.outputs.contains(_section);

  void _applyLayout(GamePackCardEdit edited) {
    final kind = edited.layout.kind;
    final layout = edited.layout;
    _change(
      _design.copyWith(
        calculations: edited.calculations,
        teamCards: [
          for (final existing in _design.teamCards)
            if (existing.kind != kind) existing,
          if (layout.sections.isNotEmpty) layout,
        ],
      ),
    );
  }

  bool _isInSeason(String event, int? season) =>
      season != null && event.startsWith(season.toString());

  String _defaultTestEvent(int? season) =>
      _isInSeason(_activeEvent, season) ? _activeEvent : '';

  GamePackBuilderFixture _loadFixture([Object? raw]) {
    final defaultEvent = _defaultTestEvent(_design.season);
    final fixture = GamePackBuilderFixture.fromJson(
      raw,
      defaultEvent: defaultEvent,
      design: _design,
    );
    return fixture.event.isEmpty || _isInSeason(fixture.event, _design.season)
        ? fixture
        : fixture.selectEvent(defaultEvent);
  }

  void _syncRemotePack(GamePack? remote) {
    if (remote == null) {
      if (!_hasPendingLocal && !_saving) {
        _basePack = null;
        _loadError = null;
      }
      return;
    }
    final previousBase = _basePack;
    if (previousBase != null &&
        canonicalJson(remote.document) ==
            canonicalJson(previousBase.document)) {
      return;
    }
    if (previousBase != null && (_hasPendingLocal || _saving)) {
      return;
    }
    try {
      final parsed = GamePackDesign.fromJson(remote.document);
      _basePack = remote;
      _design = parsed;
      _loadError = null;
      if (!_fixtureLoaded) {
        _fixture = _loadFixture();
      }
    } on FormatException catch (error) {
      _basePack = remote;
      _loadError = error.message;
    }
  }

  void _syncRemoteFixture(GamePackFixture? stored) {
    if (stored == null) {
      if (!_fixtureSaving) _savedFixture = null;
      return;
    }
    if (_fixtureSaving) return;
    if (_fixtureLoaded &&
        _savedFixture != null &&
        canonicalJson(stored.data) == canonicalJson(_savedFixture!.data)) {
      return;
    }
    _fixtureLoaded = true;
    _savedFixture = stored;
    _fixture = _loadFixture(stored.data);
  }

  void _change(GamePackDesign next) {
    setState(() {
      if (!_hasPendingLocal) {
        _pendingBase = _basePack;
      }
      if (next.season != _design.season &&
          !_isInSeason(_fixture.event, next.season)) {
        _fixture = _fixture.selectEvent(_defaultTestEvent(next.season));
      }
      _design = next;
      _hasPendingLocal = true;
      _saveError = null;
    });
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted && !_disposed) unawaited(_flushSave());
    });
  }

  Future<void> _flushSave() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_disposed || _saving || !_hasPendingLocal) return;
    final base = _pendingBase ?? _basePack;
    if (base == null) return;
    if ((_nameError ?? _seasonError) case final error?) {
      if (mounted) setState(() => _saveError = error);
      return;
    }
    final snapshot = _design;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final merged = await _grove.update<GamePack>(
        widget.gamePackId,
        (_) => GamePack(id: widget.gamePackId, document: snapshot.toJson()),
        basedOn: base,
        allowOffline: false,
      );
      if (!mounted || _disposed) {
        if (!identical(_design, snapshot) && _hasPendingLocal) {
          unawaited(_persistOnExit(merged, _design));
        }
        return;
      }
      _basePack = merged;
      if (identical(_design, snapshot)) {
        _design = GamePackDesign.fromJson(merged.document);
        _pendingBase = null;
        _hasPendingLocal = false;
        _saveError = null;
      } else {
        // Keep _pendingBase so queued follow-up edits still diff cleanly from the
        // pre-flush snapshot rather than reverting concurrent remote fields.
      }
    } catch (error) {
      if (mounted && !_disposed) {
        _saveError = _describe(error);
      } else if (!identical(_design, snapshot) && _hasPendingLocal) {
        unawaited(_persistOnExit(base, _design));
      }
    } finally {
      if (mounted && !_disposed) {
        setState(() => _saving = false);
        if (_hasPendingLocal && _saveError == null) {
          unawaited(_flushSave());
        }
      }
    }
  }

  Future<void> _persistFixture(GamePackBuilderFixture next) async {
    setState(() {
      _fixtureSaving = true;
      _fixtureLoaded = true;
      _fixture = next;
      _saveError = null;
    });
    final fixtureEntity = GamePackFixture(
      id: widget.gamePackId,
      gamePack: EntityRef(widget.gamePackId),
      data: next.toJson(),
    );
    try {
      GamePackFixture saved;
      final existing = _savedFixture;
      if (existing == null) {
        try {
          saved = await _grove.create<GamePackFixture>(
            fixtureEntity,
            allowOffline: false,
          );
        } on GroveException catch (error) {
          if (error.code == 'conflict' || error.code == 'already_exists') {
            saved = await _grove.update<GamePackFixture>(
              widget.gamePackId,
              (_) => fixtureEntity,
              allowOffline: false,
            );
          } else {
            rethrow;
          }
        }
      } else {
        saved = await _grove.update<GamePackFixture>(
          widget.gamePackId,
          (_) => fixtureEntity,
          basedOn: existing,
          allowOffline: false,
        );
      }
      if (mounted && !_disposed) {
        setState(() {
          _savedFixture = saved;
          _fixture = _loadFixture(saved.data);
        });
      }
    } catch (error) {
      if (mounted && !_disposed) {
        setState(() => _saveError = _describe(error));
      }
    } finally {
      if (mounted && !_disposed) {
        setState(() => _fixtureSaving = false);
      }
    }
  }

  Future<void> _assignToEvent(String event, String eventLabel) async {
    setState(() => _assigning = true);
    try {
      await _flushSave();
      if (_saveError != null) return;
      final existing = await _grove
          .query<EventGamePack>()
          .byId(event)
          .oneOrNull();
      if (existing == null) {
        await _grove.create(
          EventGamePack(id: event, gamePack: EntityRef(widget.gamePackId)),
          allowOffline: false,
        );
      } else {
        await _grove.update<EventGamePack>(
          event,
          (_) =>
              EventGamePack(id: event, gamePack: EntityRef(widget.gamePackId)),
          allowOffline: false,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Assigned ${_design.name} to $eventLabel')),
          );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _saveError = _describe(error));
      }
    } finally {
      if (mounted) setState(() => _assigning = false);
    }
  }

  String _describe(Object error) => switch (error) {
    FormatException() => error.message,
    GroveException() => error.message,
    _ => error.toString(),
  };

  String? get _nameError => validateGamePackName(_design.name);
  String? get _seasonError =>
      validateGamePackSeason(_design.season?.toString());

  void _validatePackDetails() {
    if ((_nameError ?? _seasonError) case final error?) {
      throw FormatException(error);
    }
  }

  Future<void> _editPackDetails(BuildContext context) async {
    if (_dockTray != null) _dismissTray();
    final details = await BearingsModal.show<({String name, int? season})>(
      context,
      builder: (_) =>
          _PackDetailsModal(name: _design.name, season: _design.season),
    );
    if (!mounted ||
        details == null ||
        (details.name == _design.name && details.season == _design.season)) {
      return;
    }
    _change(_design.copyWith(name: details.name, season: () => details.season));
  }

  Future<void> _openTestData(
    BuildContext context,
    GamePackBuilderFixture fixture,
  ) async {
    if (_dockTray != null) _dismissTray();
    final updated = await BearingsModal.show<GamePackBuilderFixture>(
      context,
      builder: (_) => GamePackFixtureEditor(design: _design, fixture: fixture),
    );
    if (!mounted || updated == null) return;
    final changed =
        jsonEncode(updated.toJson()) != jsonEncode(_fixture.toJson());
    if (changed) {
      unawaited(_persistFixture(updated));
    }
  }

  List<_ReviewIssue> _review() {
    if (identical(_reviewed, _design)) return _issues;
    final issues = <_ReviewIssue>[];
    const forms = GamePackBuilderSection.forms;
    const metrics = GamePackBuilderSection.metrics;
    void check(GamePackBuilderSection? section, VoidCallback validate) {
      try {
        validate();
      } on FormatException catch (error) {
        issues.add((section: section, message: error.message));
      }
    }

    check(null, _validatePackDetails);
    if (_design.questions.isEmpty) {
      issues.add((
        section: forms,
        message: 'Add at least one question to a scouting form.',
      ));
    }
    for (final form in _design.configuredForms) {
      check(forms, () => form.validate(_design.fieldById));
    }
    GamePackAnalysis? analysis;
    if (issues.isEmpty) {
      check(metrics, () {
        analysis = GamePackAnalysis(
          fields: _design.fields,
          forms: _design.forms,
          tbaFields: _design.tbaFields,
          calculations: _design.calculations,
          reportChoices: _design.reportChoices,
        );
      });
    }
    if (analysis case final catalog?) {
      for (final layout in _design.teamCards) {
        check(
          layout.kind == GamePackTeamCardKind.compact
              ? GamePackBuilderSection.card
              : GamePackBuilderSection.details,
          () => layout.validate(catalog),
        );
      }
      for (final sort in _design.outputs.sorts) {
        check(GamePackBuilderSection.sorting, () => sort.validate(catalog));
      }
      for (final filter in _design.outputs.filters) {
        check(GamePackBuilderSection.sorting, () => filter.validate(catalog));
      }
      for (final sheet in _design.outputs.sheets) {
        check(
          GamePackBuilderSection.exports,
          () => sheet.validate(catalog, _design.forms),
        );
      }
    }
    _reviewed = _design;
    _issues = issues;
    return issues;
  }

  Widget _reviewPage(
    BuildContext context, {
    required bool wide,
    required String event,
    required String eventLabel,
    required bool assignedHere,
    required bool eventHasData,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final issues = _review();
    final ready = issues.isEmpty;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    String count(int total, String label) =>
        '$total $label${total == 1 ? '' : 's'}';
    final summary = [
      (
        GamePackBuilderSection.forms,
        '${count(_design.configuredForms.length, 'form')} · ${count(_design.questions.length, 'question')}',
      ),
      (
        GamePackBuilderSection.metrics,
        count(_design.calculations.length, 'calculation'),
      ),
      (
        GamePackBuilderSection.card,
        count(_design.teamCards.length, 'team layout'),
      ),
      (
        GamePackBuilderSection.sorting,
        '${count(_design.outputs.sorts.length, 'sort')} · ${count(_design.outputs.filters.length, 'filter')}',
      ),
      (
        GamePackBuilderSection.exports,
        count(_design.outputs.sheets.length, 'sheet'),
      ),
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(wide ? 22 : 16, 4, 16, 24),
      children: [
        Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Icon(
                      ready ? LucideIcons.circleCheck : LucideIcons.circleAlert,
                      size: 17,
                      color: ready ? colors.onSurfaceVariant : colors.error,
                    ),
                    Expanded(
                      child: Text(
                        ready
                            ? 'Ready to assign'
                            : 'Finish these before assigning',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (ready)
                  Text(
                    'Forms with questions are included. Assign this GamePack to an event to use it for scouting.',
                    style: muted,
                  )
                else
                  for (final issue in issues)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        issue.message,
                        style: theme.textTheme.bodyMedium,
                      ),
                      subtitle: Text(
                        issue.section?.label ?? 'Pack details',
                        style: muted,
                      ),
                      trailing: Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      onTap: () => issue.section == null
                          ? _editPackDetails(context)
                          : _open(issue.section!),
                    ),
                if (ready) ...[
                  const SizedBox(height: 12),
                  if (assignedHere)
                    Row(
                      spacing: 8,
                      children: [
                        Icon(
                          LucideIcons.check,
                          size: 16,
                          color: colors.primary,
                        ),
                        Expanded(
                          child: Text(
                            'Assigned to $eventLabel',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ],
                    )
                  else if (eventHasData)
                    Text(
                      'Saved reports on $eventLabel lock its assignment.',
                      style: muted,
                    )
                  else
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.tonalIcon(
                        onPressed: _assigning || _saving
                            ? null
                            : () => _assignToEvent(event, eventLabel),
                        icon: const Icon(LucideIcons.link, size: 17),
                        label: Text('Assign to $eventLabel'),
                      ),
                    ),
                ],
                const Divider(height: 32),
                Text('In this GamePack', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                for (final (section, detail) in summary)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    title: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        Text(section.label, style: theme.textTheme.bodyMedium),
                        Text(detail, style: muted),
                      ],
                    ),
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      color: colors.onSurfaceVariant,
                      size: 16,
                    ),
                    onTap: () => _open(section),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _page(
    BuildContext context,
    GamePackBuilderSection section, {
    required bool wide,
    required bool formsLocked,
    required GamePackBuilderFixture fixture,
    required String event,
    required String eventLabel,
    required bool assignedHere,
    required bool eventHasData,
  }) {
    return switch (section) {
      GamePackBuilderSection.forms => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (formsLocked)
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? 24 : 16,
                12,
                wide ? 24 : 16,
                0,
              ),
              child: Card.outlined(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Forms are locked because an event assigned to this GamePack has saved reports. You can still inspect and preview them; other GamePack sections remain editable.',
                  ),
                ),
              ),
            ),
          Expanded(
            child: GamePackFormsEditor(
              design: _design,
              onChanged: _change,
              compact: !wide,
              formSelection: _formSelection,
              readOnly: formsLocked,
            ),
          ),
        ],
      ),
      GamePackBuilderSection.metrics => GamePackAnalysisEditor(
        design: _design,
        fixture: fixture,
        compact: !wide,
        onChanged: _change,
      ),
      GamePackBuilderSection.card ||
      GamePackBuilderSection.details => GamePackTeamCardEditor(
        kind: section == GamePackBuilderSection.card
            ? GamePackTeamCardKind.compact
            : GamePackTeamCardKind.details,
        design: _design,
        fixture: fixture,
        compact: !wide,
        onChanged: _applyLayout,
      ),
      GamePackBuilderSection.sorting => GamePackSortingEditor(
        design: _design,
        fixture: fixture,
        compact: !wide,
        onChanged: _change,
      ),
      GamePackBuilderSection.exports => GamePackWorksheetEditor(
        design: _design,
        fixture: fixture,
        compact: !wide,
        onChanged: _change,
      ),
      GamePackBuilderSection.review => _reviewPage(
        context,
        wide: wide,
        event: event,
        eventLabel: eventLabel,
        assignedHere: assignedHere,
        eventHasData: eventHasData,
      ),
    };
  }

  GamePackDockTab get _selectedTab => switch (_section) {
    GamePackBuilderSection.forms => GamePackDockTab.forms,
    GamePackBuilderSection.metrics => GamePackDockTab.metrics,
    GamePackBuilderSection.review => GamePackDockTab.review,
    _ => GamePackDockTab.outputs,
  };

  List<GamePackDockChoice> _navigationChoices(GamePackDockTab? group) =>
      switch (group) {
        GamePackDockTab.forms => [
          for (final form in _design.forms)
            (
              id: form.id,
              label: form.label,
              icon: switch (form.kind) {
                GamePackFormKind.match => LucideIcons.clipboardList,
                GamePackFormKind.strategy => LucideIcons.workflow,
                GamePackFormKind.pit => LucideIcons.wrench,
                GamePackFormKind.notes => LucideIcons.notebookPen,
              },
            ),
        ],
        GamePackDockTab.outputs => [
          for (final output in GamePackBuilderSection.outputs)
            (id: output.name, label: output.label, icon: output.icon),
        ],
        _ => const [],
      };

  String? _selectedChoice(GamePackDockTab? group, String? form) {
    if (group != _selectedTab) return null;
    if (group == GamePackDockTab.forms) return form;
    if (group == GamePackDockTab.outputs && _isOutputDetail) {
      return _section.name;
    }
    return null;
  }

  Widget _sidebar() => ValueListenableBuilder<String?>(
    valueListenable: _formSelection,
    builder: (context, form, _) => GamePackWorkspaceSidebar(
      selected: _selectedTab,
      expanded: _sidebarGroup,
      choices: _navigationChoices(_sidebarGroup),
      selectedChoice: _sidebarGroup == _selectedTab
          ? _selectedChoice(_sidebarGroup, form)
          : null,
      enabled: true,
      onTab: (tab) {
        switch (tab) {
          case GamePackDockTab.forms || GamePackDockTab.outputs:
            setState(() => _sidebarGroup = _sidebarGroup == tab ? null : tab);
          case GamePackDockTab.metrics:
            _open(GamePackBuilderSection.metrics);
          case GamePackDockTab.review:
            _open(GamePackBuilderSection.review);
        }
      },
      onChoice: (id) {
        if (_sidebarGroup == GamePackDockTab.forms) {
          _formSelection.value = id;
          _open(GamePackBuilderSection.forms);
        } else {
          _open(GamePackBuilderSection.values.byName(id));
        }
      },
    ),
  );

  Widget _workspaceLayout({required bool showDock, required Widget child}) {
    final tray = showDock ? _dockTray : null;
    return ValueListenableBuilder<String?>(
      valueListenable: _formSelection,
      child: child,
      builder: (context, form, child) => GamePackWorkspaceDock(
        visible: showDock,
        selected: _selectedTab,
        expanded: tray,
        choices: _navigationChoices(tray),
        selectedChoice: _selectedChoice(tray, form),
        onTab: _selectDockTab,
        onChoice: _selectDockChoice,
        onDismiss: _dismissTray,
        enabled: true,
        child: child!,
      ),
    );
  }

  Widget _pageHeader(BuildContext context, bool wide) {
    if (_section == GamePackBuilderSection.forms ||
        _section == GamePackBuilderSection.metrics ||
        _isOutputDetail) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final review = _section == GamePackBuilderSection.review;
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 22 : 16, wide ? 19 : 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            _section.label,
            style: wide && !review
                ? theme.textTheme.headlineSmall
                : theme.textTheme.titleLarge,
          ),
          if (wide && !review)
            Text(
              _section.description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String activeEvent = widget.event ?? ref.watch(currentEventProvider);
    final eventLabel =
        ref.watch(competitionEventProvider(activeEvent)).value?.name ??
        activeEvent;
    final packAsync = ref.watch(
      groveQueryProvider(_grove.query<GamePack>().byId(widget.gamePackId)),
    );
    final storedFixture = ref
        .watch(gamePackFixtureProvider(widget.gamePackId))
        .value;
    final formsLocked =
        ref.watch(gamePackFormsLockedProvider(widget.gamePackId)).value ??
        false;
    final binding = ref.watch(eventGamePackBindingProvider(activeEvent)).value;
    final eventHasData =
        ref.watch(eventGamePackHasDataProvider(activeEvent)).value ?? true;
    final assignedHere = binding?.gamePack?.id == widget.gamePackId;

    if (packAsync.hasValue) {
      _syncRemotePack(packAsync.value!.items.singleOrNull);
    }
    _syncRemoteFixture(storedFixture);

    if (_basePack == null) {
      if (packAsync.isLoading && !packAsync.hasValue) {
        return Scaffold(
          appBar: AppBar(title: const Text('GamePack')),
          body: const Center(child: BearingsSpinner()),
        );
      }
      if (packAsync.hasError) {
        return Scaffold(
          appBar: AppBar(title: const Text('GamePack')),
          body: BearingsStatusView(
            icon: LucideIcons.circleAlert,
            title: 'GamePack unavailable',
            subtitle: _describe(packAsync.error!),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('GamePack')),
        body: const BearingsStatusView(
          icon: LucideIcons.blocks,
          title: 'GamePack not found',
          subtitle: 'This GamePack may have been deleted.',
        ),
      );
    }

    if (_loadError case final loadError?) {
      return Scaffold(
        appBar: AppBar(title: Text(_basePack!.name)),
        body: BearingsStatusView(
          icon: LucideIcons.circleAlert,
          title: 'Cannot open GamePack',
          subtitle: loadError,
        ),
      );
    }

    final eventData = ref.watch(gamePackFixtureEventProvider(_fixture.event));
    final fixture = _fixture.withData(eventData.value ?? _fixture.data);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final syncLabel = _saveError != null
        ? 'Save failed'
        : _saving || _fixtureSaving || _hasPendingLocal
        ? 'Saving…'
        : 'Saved';

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _flushSave,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _flushSave,
      },
      child: InputDecorationTheme(
        data: InputDecorationTheme.of(context).copyWith(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          isDense: true,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final showDock =
                !wide && MediaQuery.viewInsetsOf(context).bottom == 0;
            final trayOpen = showDock && _dockTray != null;
            final showTestDataLabel = constraints.maxWidth >= 420;
            void editTestData() => _openTestData(context, fixture);
            const testDataIcon = Icon(LucideIcons.flaskConical, size: 19);
            return PopScope<void>(
              canPop: !trayOpen,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) {
                  unawaited(_flushSave());
                } else if (trayOpen) {
                  _dismissTray();
                }
              },
              child: Scaffold(
                appBar: AppBar(
                  titleSpacing: 0,
                  title: Tooltip(
                    message: 'Edit GamePack details',
                    child: TextButton(
                      onPressed: () => _editPackDetails(context),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurface,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(48, 48),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _design.name.isEmpty
                                      ? 'Untitled GamePack'
                                      : _design.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium,
                                ),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    _design.season == null
                                        ? syncLabel
                                        : '${_design.season} · $syncLabel',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: _saveError != null
                                          ? colors.error
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(LucideIcons.chevronDown, size: 16),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    GrovePresenceStack(presence: _presence),
                    if (showTestDataLabel)
                      TextButton.icon(
                        onPressed: editTestData,
                        icon: testDataIcon,
                        label: const Text('Edit test data'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: 'Edit test data',
                        onPressed: editTestData,
                        icon: testDataIcon,
                      ),
                    IconButton(
                      tooltip: 'Builder help',
                      onPressed: () {
                        if (trayOpen) _dismissTray();
                        showGamePackBuilderHelp(context, _section);
                      },
                      icon: const Icon(LucideIcons.circleHelp, size: 19),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
                body: _workspaceLayout(
                  showDock: showDock,
                  child: Column(
                    children: [
                      if (_assigning)
                        const LinearProgressIndicator()
                      else
                        const Divider(height: 1),
                      if (_saveError case final message?)
                        Material(
                          color: colors.errorContainer,
                          child: ListTile(
                            leading: Icon(
                              LucideIcons.circleAlert,
                              color: colors.onErrorContainer,
                            ),
                            title: Text(
                              message,
                              style: TextStyle(color: colors.onErrorContainer),
                            ),
                            trailing: TextButton(
                              onPressed: _saving ? null : _flushSave,
                              child: Text(
                                'Retry',
                                style: TextStyle(
                                  color: colors.onErrorContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Row(
                          children: [
                            SizedBox(
                              width: wide ? 208 : 0,
                              child: wide ? _sidebar() : null,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _pageHeader(context, wide),
                                  Expanded(
                                    child: IndexedStack(
                                      index: _section.index,
                                      sizing: StackFit.expand,
                                      children: [
                                        for (final section
                                            in GamePackBuilderSection.values)
                                          if (_visited.contains(section))
                                            TickerMode(
                                              enabled: _section == section,
                                              child: ExcludeFocus(
                                                excluding: _section != section,
                                                child:
                                                    PrimaryScrollController.none(
                                                      child: _page(
                                                        context,
                                                        section,
                                                        wide: wide,
                                                        formsLocked:
                                                            formsLocked,
                                                        fixture: fixture,
                                                        event: activeEvent,
                                                        eventLabel: eventLabel,
                                                        assignedHere:
                                                            assignedHere,
                                                        eventHasData:
                                                            eventHasData,
                                                      ),
                                                    ),
                                              ),
                                            )
                                          else
                                            const SizedBox.shrink(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

String? validateGamePackName(String? name) {
  try {
    validateGamePackLabel(name ?? '');
    return null;
  } on FormatException catch (error) {
    return error.message;
  }
}

String? validateGamePackSeason(String? value) {
  final input = value?.trim() ?? '';
  if (input.isEmpty) return null;
  final season = int.tryParse(input);
  return season == null || season < 1992 || season > 9999
      ? 'Enter a valid FRC season.'
      : null;
}

class _PackDetailsModal extends StatefulWidget {
  const _PackDetailsModal({required this.name, required this.season});
  final String name;
  final int? season;

  @override
  State<_PackDetailsModal> createState() => _PackDetailsModalState();
}

class _PackDetailsModalState extends State<_PackDetailsModal> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.name;
  late String _season = widget.season?.toString() ?? '';

  void _apply() {
    if (!_form.currentState!.validate()) return;
    BearingsModal.complete(context, (
      name: _name.trim(),
      season: int.tryParse(_season.trim()),
    ));
  }

  @override
  Widget build(BuildContext context) => BearingsModal(
    title: 'Pack details',
    actions: const [],
    primaryAction: BearingsModalPrimaryAction(
      label: 'Done',
      icon: LucideIcons.check,
      onPressed: _apply,
    ),
    content: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextFormField(
            initialValue: _name,
            decoration: const InputDecoration(labelText: 'Pack name'),
            textInputAction: TextInputAction.next,
            validator: validateGamePackName,
            onChanged: (value) => _name = value,
          ),
          TextFormField(
            initialValue: _season,
            decoration: const InputDecoration(labelText: 'Season'),
            keyboardType: TextInputType.number,
            validator: validateGamePackSeason,
            onChanged: (value) => _season = value,
            onFieldSubmitted: (_) => _apply(),
          ),
        ],
      ),
    ),
  );
}
