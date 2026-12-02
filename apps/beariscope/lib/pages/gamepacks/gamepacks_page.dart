import 'dart:convert';

import 'package:beariscope/pages/export/save_helper.dart';
import 'package:beariscope/pages/main_view.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/widgets/library_tile.dart';
import 'package:core/core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/gamepack_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:ui/ui.dart';
import 'package:uuid/uuid.dart';

import 'builder/design.dart';
import 'builder/workspace_page.dart';

class GamePacksPage extends ConsumerStatefulWidget {
  const GamePacksPage({super.key});

  @override
  ConsumerState<GamePacksPage> createState() => _GamePacksPageState();
}

class _GamePacksPageState extends ConsumerState<GamePacksPage> {
  final _searchController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  static const _supportedDocumentFields = {
    'formatVersion',
    'name',
    'season',
    'fields',
    'forms',
    'tbaFields',
    'calculations',
    'reportChoices',
    'outputs',
  };

  final _packStatusCache =
      <String, ({GamePack pack, String? error, bool ready, int? season})>{};

  GamePackDesign _design(GamePack gamePack) {
    if (gamePack.document is! Json) {
      throw const FormatException(
        'Stored GamePack document is not a JSON object.',
      );
    }
    final unknown = gamePack.document.keys
        .where((key) => !_supportedDocumentFields.contains(key))
        .toList();
    if (unknown.isNotEmpty) {
      throw FormatException(
        'Unsupported GamePack fields: ${unknown.join(', ')}',
      );
    }
    return GamePackDesign.fromJson(gamePack.document);
  }

  ({String? error, bool ready, int? season}) _statusFor(GamePack gamePack) {
    final cached = _packStatusCache[gamePack.id];
    if (cached != null && identical(cached.pack, gamePack)) {
      return (error: cached.error, ready: cached.ready, season: cached.season);
    }
    String? error;
    var ready = false;
    int? season;
    try {
      final design = _design(gamePack);
      season = design.season;
      ready = design.compile().forms.any((form) => form.controls.isNotEmpty);
    } on Object catch (failure) {
      error = failure is FormatException ? failure.message : failure.toString();
    }
    _packStatusCache[gamePack.id] = (
      pack: gamePack,
      error: error,
      ready: ready,
      season: season,
    );
    return (error: error, ready: ready, season: season);
  }

  Future<void> _openPack(String gamePackId, {required String event}) async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push<void>('/gamepacks/$gamePackId');
    } else {
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          builder: (_) =>
              GamePackWorkspacePage(gamePackId: gamePackId, event: event),
        ),
      );
    }
  }

  Future<void> _createPack(String event) async {
    final defaultSeason = tbaSeason(event) ?? ref.read(currentSeasonProvider);
    final details = await BearingsModal.show<({String name, int? season})>(
      context,
      builder: (_) => _CreateGamePackModal(defaultSeason: defaultSeason),
    );
    if (!mounted || details == null) return;
    setState(() => _busy = true);
    try {
      final id = const Uuid().v4();
      final design = GamePackDesign(name: details.name, season: details.season);
      await ref
          .read(bearingsGroveProvider)
          .create<GamePack>(
            GamePack(id: id, document: design.toJson()),
            allowOffline: false,
          );
      if (mounted) await _openPack(id, event: event);
    } catch (error) {
      if (mounted) _notice('Could not create GamePack: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _duplicatePack(GamePack source, String event) async {
    setState(() => _busy = true);
    try {
      final grove = ref.read(bearingsGroveProvider);
      final id = const Uuid().v4();
      final copyName = '${source.name} Copy';
      final document = Map<String, dynamic>.from(source.document as Json)
        ..['name'] = copyName;
      await grove.create<GamePack>(
        GamePack(id: id, document: document),
        allowOffline: false,
      );
      final fixture = await grove
          .query<GamePackFixture>()
          .byId(source.id)
          .oneOrNull();
      if (fixture != null) {
        await grove.create<GamePackFixture>(
          GamePackFixture(id: id, gamePack: EntityRef(id), data: fixture.data),
          allowOffline: false,
        );
      }
      if (mounted) await _openPack(id, event: event);
    } catch (error) {
      if (mounted) _notice('Could not duplicate GamePack: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPack(String event) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null || !mounted) return;
      final length = await file.length();
      if (length == null || length > 1024 * 1024) {
        throw const FormatException('Select a GamePack JSON file up to 1 MB.');
      }
      final document = jsonDecode(utf8.decode(await file.readAsBytes()));
      if (document is! Json) {
        throw const FormatException('A GamePack must be a JSON object.');
      }
      final design = GamePackDesign.fromJson(document);
      final name = design.name.trim().isEmpty
          ? 'Imported GamePack'
          : design.name;
      setState(() => _busy = true);
      final id = const Uuid().v4();
      await ref
          .read(bearingsGroveProvider)
          .create<GamePack>(
            GamePack(
              id: id,
              document: design.copyWith(name: name).toJson(),
            ),
            allowOffline: false,
          );
      if (mounted) await _openPack(id, event: event);
    } catch (error) {
      if (mounted) _notice('Could not import GamePack: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportJson(GamePack gamePack) async {
    try {
      final pretty = const JsonEncoder.withIndent('  ')
          .convert(gamePack.document);
      final slug = gamePack.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final filename = '${slug.isEmpty ? 'gamepack' : slug}.json';
      await saveOrShareJson(context, utf8.encode('$pretty\n'), filename);
    } catch (error) {
      if (mounted) _notice('Could not export GamePack: $error');
    }
  }

  Future<void> _setEventAssignment(
    String event,
    EventGamePack? existing,
    EntityRef<GamePack>? nextPack, {
    Grove? grove,
  }) async {
    final Grove client = grove ?? ref.read(bearingsGroveProvider);
    if (existing == null) {
      await client.create(
        EventGamePack(id: event, gamePack: nextPack),
        allowOffline: false,
      );
    } else {
      await client.update<EventGamePack>(
        event,
        (_) => EventGamePack(id: event, gamePack: nextPack),
        allowOffline: false,
      );
    }
  }

  Future<void> _assign(
    GamePack gamePack,
    EventGamePack? binding,
    String event,
    String eventLabel,
  ) async {
    final previousPack = binding?.gamePack;
    final grove = ref.read(bearingsGroveProvider);
    setState(() => _busy = true);
    try {
      await _setEventAssignment(
        event,
        binding,
        EntityRef(gamePack.id),
        grove: grove,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Assigned ${gamePack.name} to $eventLabel'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  final current = await grove
                      .query<EventGamePack>()
                      .byId(event)
                      .oneOrNull();
                  await _setEventAssignment(
                    event,
                    current,
                    previousPack,
                    grove: grove,
                  );
                } catch (error) {
                  if (mounted) _notice('Could not undo assignment: $error');
                }
              },
            ),
          ),
        );
    } catch (error) {
      if (mounted) _notice('Could not assign GamePack: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unassign(
    EventGamePack binding,
    String eventLabel,
    String? previousName,
  ) async {
    final previousPack = binding.gamePack;
    final grove = ref.read(bearingsGroveProvider);
    setState(() => _busy = true);
    try {
      await _setEventAssignment(binding.id, binding, null, grove: grove);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Unassigned ${previousName ?? 'GamePack'} from $eventLabel',
            ),
            action: previousPack == null
                ? null
                : SnackBarAction(
                    label: 'Undo',
                    onPressed: () async {
                      try {
                        final current = await grove
                            .query<EventGamePack>()
                            .byId(binding.id)
                            .oneOrNull();
                        await _setEventAssignment(
                          binding.id,
                          current,
                          previousPack,
                          grove: grove,
                        );
                      } catch (error) {
                        if (mounted) {
                          _notice('Could not restore assignment: $error');
                        }
                      }
                    },
                  ),
          ),
        );
    } catch (error) {
      if (mounted) _notice('Could not unassign GamePack: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickToAssign(
    List<GamePack> readyPacks,
    EventGamePack? binding,
    String event,
    String eventLabel, {
    String? currentId,
  }) async {
    final chosen = await BearingsModal.show<GamePack>(
      context,
      builder: (modalContext) => BearingsModal(
        title: currentId == null
            ? 'Assign to $eventLabel'
            : 'Swap GamePack for $eventLabel',
        actions: const [],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final pack in readyPacks)
              ListTile(
                leading: Icon(
                  pack.id == currentId ? LucideIcons.check : LucideIcons.blocks,
                ),
                title: Text(pack.name),
                subtitle: switch (_statusFor(pack).season) {
                  final int year => Text('$year'),
                  null => null,
                },
                selected: pack.id == currentId,
                onTap: pack.id == currentId
                    ? null
                    : () => BearingsModal.complete(modalContext, pack),
              ),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    await _assign(chosen, binding, event, eventLabel);
  }

  Future<void> _delete(GamePack gamePack) async {
    final accepted = await BearingsModal.show<bool>(
      context,
      builder: (context) => BearingsModal(
        title: 'Delete GamePack?',
        actions: const [],
        primaryAction: BearingsModalPrimaryAction(
          label: 'Delete GamePack',
          icon: LucideIcons.trash2,
          onPressed: () => BearingsModal.complete(context, true),
        ),
        content: Text(
          'Delete ${gamePack.name} from the library? Assigned GamePacks and GamePacks referenced by saved data cannot be deleted.',
        ),
      ),
    );
    if (!mounted || accepted != true) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(bearingsGroveProvider)
          .delete<GamePack>(gamePack.id, allowOffline: false);
      if (mounted) _notice('GamePack deleted');
    } catch (error) {
      if (mounted) _notice('Could not delete GamePack: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final main = MainViewController.maybeOf(context);
    final drawerButton = main != null && !main.isDesktop
        ? IconButton(
            tooltip: 'Open navigation',
            icon: const Icon(LucideIcons.menu),
            onPressed: main.openDrawer,
          )
        : null;
    final permissions = ref.watch(permissionCheckerProvider);
    final canRead = permissions?.hasPermission(gamePackReadPermission) ?? false;
    final canManage =
        permissions?.hasPermission(gamePackManagePermission) ?? false;
    if (!canRead) {
      return Scaffold(
        appBar: AppBar(title: const Text('GamePacks'), leading: drawerButton),
        body: const Center(child: Text('GamePack read permission required')),
      );
    }

    final event = ref.watch(currentEventProvider);
    final activeSeason = ref.watch(currentSeasonProvider);
    final eventSeason = tbaSeason(event) ?? activeSeason;
    final eventLabel =
        ref.watch(competitionEventProvider(event)).value?.name ?? event;
    final grove = ref.watch(bearingsGroveProvider);
    final library = canManage
        ? ref.watch(groveQueryProvider(grove.query<GamePack>()))
        : null;
    final bindings = canManage
        ? ref.watch(groveQueryProvider(grove.query<EventGamePack>()))
        : null;
    final assignedState = ref.watch(eventGamePackProvider(event));
    final bindingState = ref.watch(eventGamePackBindingProvider(event));
    final hasDataState = ref.watch(eventGamePackHasDataProvider(event));
    final assigned = assignedState.value;
    final binding = bindingState.value;
    final hasData = hasDataState.value ?? true;

    final gamePacks = [
      for (final pack in library?.value?.items ?? const <GamePack>[])
        if (_statusFor(pack).season == null ||
            _statusFor(pack).season == eventSeason ||
            pack.id == assigned?.id)
          pack,
    ]
      ..sort((a, b) {
        final aActive = a.id == assigned?.id;
        final bActive = b.id == assigned?.id;
        if (aActive != bActive) return aActive ? -1 : 1;
        final nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return nameCmp != 0 ? nameCmp : a.id.compareTo(b.id);
      });
    final readyPacks = gamePacks.where((pack) {
      final status = _statusFor(pack);
      return status.ready &&
          (status.season == null || status.season == eventSeason);
    }).toList();

    final eventCard = _CurrentEventAssignmentCard(
      eventLabel: eventLabel,
      assignedState: assignedState,
      hasData: hasData,
      canManage: canManage,
      canAssign: !hasData && bindingState.hasValue,
      canSwap:
          !hasData &&
          bindingState.hasValue &&
          readyPacks.any((pack) => pack.id != assigned?.id),
      hasReadyPacks: readyPacks.isNotEmpty,
      busy: _busy,
      onAssign: () => _pickToAssign(readyPacks, binding, event, eventLabel),
      onSwap: () => _pickToAssign(
        readyPacks,
        binding,
        event,
        eventLabel,
        currentId: assigned?.id,
      ),
      onUnassign: binding == null
          ? null
          : () => _unassign(binding, eventLabel, assigned?.name),
    );

    return BearingsScaffold(
      title: const Text('GamePacks'),
      leading: drawerButton,
      actions: [
        if (canManage)
          IconButton(
            tooltip: 'Import GamePack',
            onPressed: _busy ? null : () => _importPack(event),
            icon: const Icon(LucideIcons.fileUp),
          ),
      ],
      content: BearingsPage(
        search: canManage
            ? BearingsSearch(
                controller: _searchController,
                hintText: 'Search GamePacks',
              )
            : null,
        primaryAction: canManage
            ? BearingsAction(
                icon: const Icon(LucideIcons.plus),
                label: 'New GamePack',
                onPressed: _busy ? null : () => _createPack(event),
              )
            : null,
        bodyBuilder: (context, layout) => SafeArea(
          top: false,
          bottom: false,
          child: !canManage
              ? ListView(padding: layout.scrollPadding, children: [eventCard])
              : ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchController,
                  builder: (context, searchValue, _) {
                    final query = searchValue.text.trim().toLowerCase();
                    final visibleGamePacks = gamePacks
                        .where(
                          (gamePack) =>
                              query.isEmpty ||
                              gamePack.name.toLowerCase().contains(query) ||
                              gamePack.id.toLowerCase().contains(query) ||
                              (_statusFor(gamePack).season
                                      ?.toString()
                                      .contains(query) ??
                                  false),
                        )
                        .toList();
                    Widget? libraryErrorState;
                    if (library?.error case final error?) {
                      libraryErrorState = BearingsStatusView(
                        icon: LucideIcons.cloudAlert,
                        title: 'GamePack library unavailable',
                        subtitle: error.toString(),
                      );
                    }
                    Widget? emptyState;
                    if (visibleGamePacks.isEmpty) {
                      if (libraryErrorState != null) {
                        emptyState = libraryErrorState;
                      } else if (library?.isLoading ?? false) {
                        emptyState = const SizedBox(
                          height: 180,
                          child: Center(child: CircularProgressIndicator()),
                        );
                      } else if (gamePacks.isEmpty) {
                        emptyState = BearingsStatusView(
                          icon: LucideIcons.blocks,
                          title: 'No GamePacks yet',
                          subtitle:
                              'Create a GamePack for $eventLabel to get started.',
                        );
                      } else {
                        emptyState = const BearingsStatusView(
                          icon: LucideIcons.search,
                          title: 'No matching GamePacks',
                          subtitle: 'Try a different search.',
                        );
                      }
                    }

                    final packBindings = bindings?.value?.items ?? const [];

                    return LibraryGrid(
                      padding: layout.scrollPadding,
                      physics: const AlwaysScrollableScrollPhysics(),
                      header: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          eventCard,
                          if (emptyState != null) ...[
                            const SizedBox(height: 24),
                            emptyState,
                          ] else if (libraryErrorState != null) ...[
                            const SizedBox(height: 16),
                            libraryErrorState,
                          ],
                        ],
                      ),
                      itemCount: visibleGamePacks.length,
                      itemBuilder: (context, index) {
                        final gamePack = visibleGamePacks[index];
                        final status = _statusFor(gamePack);
                        final assignedEvents = [
                          for (final item in packBindings)
                            if (item.id != practiceGamePackKey &&
                                item.gamePack?.id == gamePack.id)
                              item.id,
                        ];
                        final otherEvents = assignedEvents
                            .where((id) => id != event)
                            .toList();
                        final assignedToPractice = packBindings.any(
                          (item) =>
                              item.id == practiceGamePackKey &&
                              item.gamePack?.id == gamePack.id,
                        );
                        return _GamePackLibraryTile(
                          gamePack: gamePack,
                          eventLabel: eventLabel,
                          eventSeason: eventSeason,
                          error: status.error,
                          season: status.season,
                          readyToAssign: status.ready,
                          otherEvents: otherEvents,
                          assignedToPractice: assignedToPractice,
                          assignedHere: assigned?.id == gamePack.id,
                          canAssign: !hasData && bindingState.hasValue,
                          eventHasData: hasData,
                          busy: _busy,
                          onOpen: () => _openPack(gamePack.id, event: event),
                          onDuplicate: () => _duplicatePack(gamePack, event),
                          onExport: () => _exportJson(gamePack),
                          onDelete: () => _delete(gamePack),
                          onAssign: () =>
                              _assign(gamePack, binding, event, eventLabel),
                          onUnassign: binding == null
                              ? null
                              : () => _unassign(
                                  binding,
                                  eventLabel,
                                  gamePack.name,
                                ),
                        );
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _CurrentEventAssignmentCard extends StatelessWidget {
  const _CurrentEventAssignmentCard({
    required this.eventLabel,
    required this.assignedState,
    required this.hasData,
    required this.canManage,
    required this.canAssign,
    required this.canSwap,
    required this.hasReadyPacks,
    required this.busy,
    required this.onAssign,
    required this.onSwap,
    required this.onUnassign,
  });

  final String eventLabel;
  final AsyncValue<GamePack?> assignedState;
  final bool hasData;
  final bool canManage;
  final bool canAssign;
  final bool canSwap;
  final bool hasReadyPacks;
  final bool busy;
  final VoidCallback onAssign;
  final VoidCallback onSwap;
  final VoidCallback? onUnassign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final assigned = assignedState.value;

    Widget? trailing;
    if (canManage && assignedState.hasValue) {
      if (assigned == null) {
        trailing = FilledButton.tonal(
          onPressed: !busy && canAssign && hasReadyPacks ? onAssign : null,
          child: const Text('Assign'),
        );
      } else if (hasData) {
        trailing = Tooltip(
          message: 'Saved reports lock the assignment and forms.',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(
                  LucideIcons.lock,
                  size: 14,
                  color: colors.onSurfaceVariant,
                ),
                Text(
                  'Locked',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        trailing = Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            OutlinedButton(
              onPressed: !busy && canSwap ? onSwap : null,
              child: const Text('Swap'),
            ),
            IconButton(
              tooltip: 'Unassign from event',
              onPressed: busy ? null : onUnassign,
              icon: const Icon(LucideIcons.unlink),
            ),
          ],
        );
      }
    }

    return Card.outlined(
      child: ListTile(
        leading: const Icon(LucideIcons.calendarCheck),
        title: Text(eventLabel),
        subtitle: Text(
          assignedState.when(
            data: (pack) => pack == null ? 'No GamePack assigned' : pack.name,
            loading: () => 'Checking assignment…',
            error: (error, _) => 'Assignment unavailable: $error',
          ),
        ),
        trailing: trailing,
      ),
    );
  }
}

enum _GamePackLibraryAction {
  edit,
  duplicate,
  exportJson,
  assign,
  unassign,
  delete,
}

class _GamePackLibraryTile extends ConsumerWidget {
  const _GamePackLibraryTile({
    required this.gamePack,
    required this.eventLabel,
    required this.eventSeason,
    required this.error,
    required this.season,
    required this.readyToAssign,
    required this.otherEvents,
    required this.assignedToPractice,
    required this.assignedHere,
    required this.canAssign,
    required this.eventHasData,
    required this.busy,
    required this.onOpen,
    required this.onDuplicate,
    required this.onExport,
    required this.onDelete,
    required this.onAssign,
    required this.onUnassign,
  });

  final GamePack gamePack;
  final String eventLabel;
  final int eventSeason;
  final String? error;
  final int? season;
  final bool readyToAssign;
  final List<String> otherEvents;
  final bool assignedToPractice;
  final bool assignedHere;
  final bool canAssign;
  final bool eventHasData;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onDuplicate;
  final VoidCallback onExport;
  final VoidCallback onDelete;
  final VoidCallback onAssign;
  final VoidCallback? onUnassign;

  String _caption(bool formsLocked) {
    if (error != null) return 'Could not read definition';
    final status = assignedHere
        ? 'Active'
        : otherEvents.length == 1
        ? 'Assigned to ${otherEvents.first}'
        : otherEvents.length > 1
        ? 'Used in ${otherEvents.length} events'
        : assignedToPractice
        ? 'Practice'
        : !readyToAssign
        ? 'Draft'
        : 'Ready';
    return [status, if (formsLocked) 'Locked'].join(' · ');
  }

  Future<void> _showOptions(BuildContext context, bool formsLocked) async {
    final action = await BearingsModal.show<_GamePackLibraryAction>(
      context,
      builder: (modalContext) {
        final colors = Theme.of(modalContext).colorScheme;
        void choose(_GamePackLibraryAction action) =>
            BearingsModal.complete(modalContext, action);

        final assignmentDetails = [
          if (assignedHere) eventLabel,
          ...otherEvents,
          if (assignedToPractice) 'Bearimetric Practice',
        ];

        return BearingsModal(
          title: gamePack.name,
          actions: const [],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (assignmentDetails.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    'Assigned: ${assignmentDetails.join(', ')}',
                    style: Theme.of(modalContext).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              if (error case final error?)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text('This GamePack cannot be opened: $error'),
                )
              else ...[
                ListTile(
                  leading: const Icon(LucideIcons.pencil),
                  title: Text(formsLocked ? 'Edit other sections' : 'Edit'),
                  subtitle: formsLocked
                      ? const Text('Saved reports lock the forms.')
                      : null,
                  onTap: () => choose(_GamePackLibraryAction.edit),
                ),
                ListTile(
                  leading: const Icon(LucideIcons.copy),
                  title: const Text('Duplicate GamePack'),
                  onTap: () => choose(_GamePackLibraryAction.duplicate),
                ),
                ListTile(
                  leading: const Icon(LucideIcons.download),
                  title: const Text('Export JSON'),
                  onTap: () => choose(_GamePackLibraryAction.exportJson),
                ),
                const Divider(),
                if (assignedHere)
                  ListTile(
                    leading: Icon(
                      eventHasData ? LucideIcons.lock : LucideIcons.unlink,
                    ),
                    title: Text(
                      eventHasData
                          ? 'Assigned to $eventLabel'
                          : 'Unassign from $eventLabel',
                    ),
                    subtitle: eventHasData
                        ? const Text('Saved reports lock this assignment.')
                        : null,
                    onTap: !eventHasData && onUnassign != null
                        ? () => choose(_GamePackLibraryAction.unassign)
                        : null,
                  )
                else
                  ListTile(
                    leading: const Icon(LucideIcons.link),
                    title: Text('Use for $eventLabel'),
                    subtitle: Text(
                      !readyToAssign
                          ? 'Complete setup before assigning.'
                          : season != null && season != eventSeason
                          ? 'This GamePack is for $season, not $eventSeason.'
                          : !canAssign
                          ? '$eventLabel already has saved reports.'
                          : 'Set as active GamePack for $eventLabel.',
                    ),
                    onTap:
                        canAssign &&
                            readyToAssign &&
                            (season == null || season == eventSeason)
                        ? () => choose(_GamePackLibraryAction.assign)
                        : null,
                  ),
              ],
              const Divider(),
              ListTile(
                leading: Icon(LucideIcons.trash2, color: colors.error),
                title: Text(
                  'Delete GamePack',
                  style: TextStyle(color: colors.error),
                ),
                onTap: () => choose(_GamePackLibraryAction.delete),
              ),
            ],
          ),
        );
      },
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case _GamePackLibraryAction.edit:
        onOpen();
      case _GamePackLibraryAction.duplicate:
        onDuplicate();
      case _GamePackLibraryAction.exportJson:
        onExport();
      case _GamePackLibraryAction.assign:
        onAssign();
      case _GamePackLibraryAction.unassign:
        onUnassign?.call();
      case _GamePackLibraryAction.delete:
        onDelete();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final malformed = error != null;
    final formsLocked = malformed
        ? false
        : ref.watch(gamePackFormsLockedProvider(gamePack.id)).value ?? false;

    final backgroundColor = malformed
        ? colors.errorContainer
        : assignedHere
        ? colors.primaryContainer
        : colors.surfaceContainerHighest;
    final foregroundColor = malformed
        ? colors.onErrorContainer
        : assignedHere
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;

    return LibraryTile(
      key: ValueKey('gamepack-${gamePack.id}'),
      title: malformed ? 'Problem GamePack' : gamePack.name,
      caption: _caption(formsLocked),
      color: backgroundColor,
      thumbnail: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: malformed
                ? Icon(
                    LucideIcons.circleAlert,
                    size: 52,
                    color: foregroundColor,
                  )
                : season != null
                ? Text(
                    '$season',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: foregroundColor,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : Icon(LucideIcons.blocks, size: 48, color: foregroundColor),
          ),
          if (assignedHere && !malformed)
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Icon(LucideIcons.check, size: 12, color: colors.onPrimary),
                    Text(
                      'Active',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (formsLocked && !malformed)
            Positioned(
              bottom: 8,
              right: 8,
              child: Tooltip(
                message: 'Forms locked',
                child: Icon(
                  LucideIcons.lock,
                  size: 15,
                  color: foregroundColor.withValues(alpha: 0.8),
                ),
              ),
            ),
        ],
      ),
      onTap: () {
        if (busy) return;
        if (malformed) {
          _showOptions(context, formsLocked);
        } else {
          onOpen();
        }
      },
      options: IconButton(
        tooltip: 'GamePack options for ${gamePack.name}',
        icon: const Icon(LucideIcons.ellipsis, size: 20),
        onPressed: busy ? null : () => _showOptions(context, formsLocked),
      ),
    );
  }
}

class _CreateGamePackModal extends StatefulWidget {
  const _CreateGamePackModal({this.defaultSeason});

  final int? defaultSeason;

  @override
  State<_CreateGamePackModal> createState() => _CreateGamePackModalState();
}

class _CreateGamePackModalState extends State<_CreateGamePackModal> {
  final _form = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  late final TextEditingController _seasonController = TextEditingController(
    text: widget.defaultSeason?.toString() ?? '',
  );

  @override
  void dispose() {
    _nameController.dispose();
    _seasonController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    BearingsModal.complete(context, (
      name: _nameController.text.trim(),
      season: int.tryParse(_seasonController.text.trim()),
    ));
  }

  @override
  Widget build(BuildContext context) => BearingsModal(
    title: 'New GamePack',
    actions: const [],
    primaryAction: BearingsModalPrimaryAction(
      label: 'Create GamePack',
      icon: LucideIcons.check,
      onPressed: _submit,
    ),
    content: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextFormField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Pack name'),
            textInputAction: TextInputAction.next,
            validator: validateGamePackName,
          ),
          TextFormField(
            controller: _seasonController,
            decoration: const InputDecoration(labelText: 'Season'),
            keyboardType: TextInputType.number,
            validator: validateGamePackSeason,
            onFieldSubmitted: (_) => _submit(),
          ),
        ],
      ),
    ),
  );
}
