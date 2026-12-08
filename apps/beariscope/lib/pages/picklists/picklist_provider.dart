import 'dart:async';
import 'dart:convert';

import 'package:beariscope/pages/picklists/picklist_model.dart';
import 'package:beariscope/pages/picklists/picklist_presence.dart';
import 'package:beariscope/providers/current_event_provider.dart';
import 'package:beariscope/providers/shared_preferences_provider.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:services/providers/auth_provider.dart';
import 'package:services/providers/demo_mode_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:uuid/uuid.dart';

final sharedPicklistsProvider =
    Provider<AsyncValue<QueryResult<GrovePicklist>>?>((ref) {
      if (ref.watch(isDemoModeProvider)) return null;
      final authenticated =
          ref.watch(authStatusProvider) == AuthStatus.authenticated;
      final access = ref.watch(permissionCheckerProvider);
      if (!authenticated ||
          !(access?.hasPermission(PermissionKey.picklistsRead) ?? false)) {
        return null;
      }
      final grove = ref.watch(bearingsGroveProvider);
      final event = ref.watch(currentEventProvider);
      return ref.watch(
        groveQueryProvider(
          grove.query<GrovePicklist>().where(
            GrovePicklistFields.eventKey.equals(event),
          ),
        ),
      );
    });

final sharedPicklistsOfflineProvider = Provider<bool>((ref) {
  return ref.watch(sharedPicklistsProvider)?.value?.offline ?? false;
});

// Rebuilt on demo entry, reset, and exit. The demo library never reads or
// writes the device's real offline picklists and never joins a shared room.
final _demoPicklistsProvider = Provider<List<Picklist>?>((ref) {
  final demo = ref.watch(demoModeProvider);
  final snapshot = demo.snapshot;
  if (!demo.active || snapshot == null) return null;

  return [
    for (final record in snapshot.records)
      if (record.type == grovePicklistEntity.type && !record.deleted)
        _demoPicklist(grovePicklistEntity.read(record)),
  ];
});

Picklist _demoPicklist(GrovePicklist record) => Picklist(
  id: record.id,
  eventKey: record.eventKey,
  title: record.title,
  emoji: record.emoji,
  teamKeys: record.teamKeys,
  isLocked: record.isLocked,
  crossedOutTeamKeys: record.crossedOutTeamKeys,
  createdAt: record.createdAt,
  updatedAt: record.updatedAt,
);

class PicklistLibraryNotifier extends Notifier<List<Picklist>> {
  static const storageKey = 'offline_picklists_v1';
  late String _eventKey;
  late Grove _grove;
  final _presence = <String, PicklistPresence>{};
  final _shared = <String, Picklist>{};
  late List<Picklist> _local;
  List<Picklist>? _demoPicklists;

  @override
  List<Picklist> build() {
    _eventKey = ref.watch(currentEventProvider);
    _grove = ref.watch(bearingsGroveProvider);
    final demoPicklists = ref.watch(_demoPicklistsProvider);
    _demoPicklists = demoPicklists;
    _local = demoPicklists == null ? _readLocal() : [...demoPicklists];
    ref.onDispose(() {
      for (final room in _presence.values) {
        room.dispose();
      }
      _presence.clear();
      _shared.clear();
    });
    _setShared(ref.read(sharedPicklistsProvider));
    ref.listen(sharedPicklistsProvider, (_, next) {
      _setShared(next);
      state = _library();
    });
    ref.listen(permissionCheckerProvider, (_, _) => state = _library());
    return _library();
  }

  void _setShared(AsyncValue<QueryResult<GrovePicklist>>? result) {
    final records = result?.hasError == true
        ? const <GrovePicklist>[]
        : result?.value?.items ?? const [];
    _shared
      ..clear()
      ..addEntries(
        records.map(
          (record) => MapEntry(record.id, Picklist.fromGrove(record)),
        ),
      );
    for (final id in _presence.keys.toList()) {
      if (!_shared.containsKey(id)) close(id);
    }
  }

  List<Picklist> _library() => [
    ..._local.where((picklist) => picklist.eventKey == _eventKey),
    ..._shared.values,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  Future<Picklist> create({
    required String title,
    String? emoji,
    List<String> teamKeys = const [],
    PicklistMode mode = PicklistMode.offline,
  }) async {
    if (mode == PicklistMode.multiplayer) _requireEditing();
    final now = DateTime.now();
    final id = const Uuid().v4();
    final name = _title(title);
    final icon = emoji ?? randomPicklistEmoji();
    if (mode == PicklistMode.multiplayer) {
      final grove = _grove;
      final record = await grove.create(
        GrovePicklist(
          id: id,
          eventKey: _eventKey,
          title: name,
          emoji: icon,
          createdAt: now,
          updatedAt: now,
        ).replaceTeams(teamKeys, at: now),
      );
      return Picklist.fromGrove(record);
    }

    final picklist = Picklist(
      id: id,
      eventKey: _eventKey,
      title: name,
      emoji: icon,
      teamKeys: List.unmodifiable(teamKeys.toSet()),
      createdAt: now,
      updatedAt: now,
    );
    _local = [picklist, ..._local];
    await _saveLocal();
    return picklist;
  }

  PicklistPresence? open(String id) {
    if (!_shared.containsKey(id) || !_canReadRemotely) return null;
    return _presence.putIfAbsent(
      id,
      () => PicklistPresence(_grove.watchPresence<GrovePicklist>(id)),
    );
  }

  void close(String id) => _presence.remove(id)?.dispose();

  Future<void> customize(String id, {String? title, String? emoji}) async {
    if (title == null && emoji == null) return;
    final now = DateTime.now();
    final name = title == null ? null : _title(title);
    if (state.any((item) => item.id == id && item.isLocked)) {
      throw StateError('Locked picklists cannot be edited');
    }
    if (_shared.containsKey(id)) {
      _requireEditing();
      if (_shared[id]!.isLocked)
        throw StateError('Locked picklists cannot be edited');
      await _grove.update<GrovePicklist>(
        id,
        (record) => record.customize(title: name, emoji: emoji, at: now),
      );
    } else {
      await _editLocal(
        id,
        (item) => item.copyWith(title: name, emoji: emoji, updatedAt: now),
      );
    }
  }

  Future<void> setTeams(
    String id,
    List<String> teamKeys, {
    Picklist? basedOn,
  }) async {
    final now = DateTime.now();
    if (state.any((item) => item.id == id && item.isLocked)) {
      throw StateError('Locked picklists cannot be edited');
    }
    final base = basedOn?.shared ?? _shared[id]?.shared;
    if (base != null) {
      _requireEditing();
      if (base.isLocked) throw StateError('Locked picklists cannot be edited');
      await _grove.update<GrovePicklist>(
        id,
        (record) => record.replaceTeams(teamKeys, at: now),
        basedOn: base,
      );
    } else {
      await _editLocal(
        id,
        (item) => item.copyWith(
          teamKeys: List.unmodifiable(teamKeys.toSet()),
          updatedAt: now,
        ),
      );
    }
  }

  Future<void> lock(String id) async {
    final item = state.where((picklist) => picklist.id == id).firstOrNull;
    if (item == null || item.isLocked) return;
    final now = DateTime.now();
    if (_shared.containsKey(id)) {
      _requireEditing();
      await _grove.update<GrovePicklist>(id, (record) => record.lock(at: now));
    } else {
      await _editLocal(
        id,
        (value) => value.copyWith(isLocked: true, updatedAt: now),
      );
    }
  }

  Future<void> setTeamCrossedOut(
    String id,
    String teamKey,
    bool crossedOut,
  ) async {
    final item = state.where((picklist) => picklist.id == id).firstOrNull;
    if (item == null || !item.isLocked || !item.teamKeys.contains(teamKey))
      return;
    final now = DateTime.now();
    if (_shared.containsKey(id)) {
      if (!_canReadRemotely || ref.read(sharedPicklistsOfflineProvider)) {
        throw StateError('Reconnect to update this shared picklist');
      }
      await _grove.update<GrovePicklist>(
        id,
        (record) => record.setTeamCrossedOut(teamKey, crossedOut, at: now),
      );
    } else {
      await _editLocal(id, (value) {
        final keys = {...value.crossedOutTeamKeys};
        crossedOut ? keys.add(teamKey) : keys.remove(teamKey);
        return value.copyWith(
          crossedOutTeamKeys: keys.toList(),
          updatedAt: now,
        );
      });
    }
  }

  Future<Picklist?> duplicate(String id, {PicklistMode? mode}) async {
    final source = state.where((picklist) => picklist.id == id).firstOrNull;
    if (source == null || !canManage(source)) return null;
    return create(
      title: 'Copy of ${source.title}',
      emoji: source.emoji,
      teamKeys: source.teamKeys,
      // Copies always start as a fresh, unlocked picklist.
      mode: mode ?? source.mode,
    );
  }

  Future<void> delete(String id) async {
    if (_shared.containsKey(id)) {
      _requireEditing();
      await _grove.delete<GrovePicklist>(id);
      return;
    }
    if (!_local.any((item) => item.id == id)) return;
    _local = _local.where((item) => item.id != id).toList();
    await _saveLocal();
  }

  Future<void> _editLocal(String id, Picklist Function(Picklist) edit) async {
    if (!_local.any((item) => item.id == id)) return;
    _local = [
      for (final item in _local)
        if (item.id == id) edit(item) else item,
    ];
    await _saveLocal();
  }

  Future<void> _saveLocal() async {
    final demoPicklists = _demoPicklists;
    if (demoPicklists != null) {
      demoPicklists
        ..clear()
        ..addAll(_local);
      state = _library();
      return;
    }
    state = _library();
    await ref
        .read(sharedPreferencesProvider)
        .setString(
          storageKey,
          jsonEncode(_local.map((item) => item.toJson()).toList()),
        );
  }

  bool canEdit(Picklist item) =>
      !item.isLocked && (item.mode == PicklistMode.offline || canManage(item));

  bool canManage(Picklist item) =>
      item.mode == PicklistMode.offline ||
      (_canManageRemotely && !ref.read(sharedPicklistsOfflineProvider));

  bool canCrossOut(Picklist item) =>
      item.isLocked &&
      (item.mode == PicklistMode.offline ||
          (_canReadRemotely && !ref.read(sharedPicklistsOfflineProvider)));

  void _requireEditing() {
    if (!_canManageRemotely) {
      throw StateError('Multiplayer picklists require editing permission');
    }
    if (ref.read(sharedPicklistsOfflineProvider)) throw const GroveOffline();
  }

  bool get _canReadRemotely =>
      !ref.read(isDemoModeProvider) &&
      ref.read(authStatusProvider) == AuthStatus.authenticated &&
      (ref
              .read(permissionCheckerProvider)
              ?.hasPermission(PermissionKey.picklistsRead) ??
          false);

  bool get _canManageRemotely =>
      _canReadRemotely &&
      (ref
              .read(permissionCheckerProvider)
              ?.hasPermission(PermissionKey.picklistsManage) ??
          false);

  List<Picklist> _readLocal() {
    final raw = ref.read(sharedPreferencesProvider).getString(storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((item) => Picklist.fromJson(Map<String, dynamic>.from(item)))
          .where(
            (item) =>
                item.mode == PicklistMode.offline &&
                item.id.isNotEmpty &&
                item.eventKey.isNotEmpty,
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String _title(String value) =>
      value.trim().isEmpty ? 'Untitled Picklist' : value.trim();
}

final picklistLibraryProvider =
    NotifierProvider<PicklistLibraryNotifier, List<Picklist>>(
      PicklistLibraryNotifier.new,
    );
