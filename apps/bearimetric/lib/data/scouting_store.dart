import 'dart:async';
import 'dart:convert';

import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:hive_ce/hive.dart';
import 'package:services/providers/connectivity_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:uuid/uuid.dart';
//
const scoutingBoxName = 'bearimetric_matches';

final scoutingStoreProvider = Provider<ScoutingStore>((ref) {
  final store = ScoutingStore(
    ref.watch(bearingsGroveProvider),
    box: Hive.box<String>(scoutingBoxName),
    endpoint: ref.watch(honeycombEndpointPreferenceProvider).baseUrl,
    subject: ref.watch(groveSubjectProvider.future),
  );
  ref.onDispose(store.close);
  return store;
});

final scoutingRecordsProvider =
    StreamProvider.autoDispose<List<ScoutingRecord>>((ref) {
      final store = ref.watch(scoutingStoreProvider);
      return Stream<void>.multi((controller) {
        final subscription = store.changes.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.onCancel = subscription.cancel;
        controller.add(null);
      }).asyncMap((_) => store.records());
    });

String scoutingRecordKey({
  required bool practice,
  required String pack,
  required String form,
  required String match,
  required int station,
  required String? team,
  required String? scout,
}) =>
    'gamepack:draft:${canonicalJson([if (practice) 'practice', pack, form, match, station, team, ?scout])}';

class ScoutingSubject {
  const ScoutingSubject({
    required this.event,
    required this.match,
    required this.gamePack,
    required this.station,
    required this.form,
    this.team,
    this.scout,
  });

  factory ScoutingSubject.fromJson(Json json) => ScoutingSubject(
    event: json['event'] as String,
    match: json['match'] as String,
    gamePack: json['gamePack'] as String,
    station: (json['station'] as num).toInt(),
    form: json['form'] as String,
    team: json['team'] as String?,
    scout: json['scout'] as String?,
  );

  final String event;
  final String match;
  final String gamePack;
  final int station;
  final String form;
  final String? team;
  final String? scout;

  Json toJson() => {
    'event': event,
    'match': match,
    'gamePack': gamePack,
    'station': station,
    'form': form,
    if (team != null) 'team': team,
    if (scout != null) 'scout': scout,
  };
}

class ScoutingRecord {
  const ScoutingRecord({
    required this.key,
    required this.subject,
    required this.answers,
    required this.working,
    required this.defaults,
    required this.practice,
    this.approved,
    this.approvedAt,
    this.ready,
    this.confirmedAnswers,
    this.head,
    this.flight,
    this.error,
    this.rejectedAnswers,
    this.rejectedIds = const [],
  });

  factory ScoutingRecord.fromJson(Json json) => ScoutingRecord(
    key: json['key'] as String,
    subject: ScoutingSubject.fromJson(
      Map<String, dynamic>.from(json['subject'] as Map),
    ),
    answers: Map<String, dynamic>.from(json['answers'] as Map? ?? const {}),
    working: Map<String, dynamic>.from(json['working'] as Map? ?? const {}),
    defaults: Map<String, dynamic>.from(json['defaults'] as Map? ?? const {}),
    practice: json['practice'] == true,
    approved: json['approved'] is Map
        ? Map<String, dynamic>.from(json['approved'] as Map)
        : null,
    approvedAt: json['approvedAt'] as String?,
    ready: json['ready'] is Map
        ? Map<String, dynamic>.from(json['ready'] as Map)
        : null,
    confirmedAnswers: json['confirmedAnswers'] is Map
        ? Map<String, dynamic>.from(json['confirmedAnswers'] as Map)
        : null,
    head: json['head'] as String?,
    flight: json['flight'] is Map
        ? Map<String, dynamic>.from(json['flight'] as Map)
        : null,
    error: json['error'] as String?,
    rejectedAnswers: json['rejectedAnswers'] is Map
        ? Map<String, dynamic>.from(json['rejectedAnswers'] as Map)
        : null,
    rejectedIds: (json['rejectedIds'] as List? ?? const [])
        .whereType<String>()
        .toList(),
  );

  final String key;
  final ScoutingSubject subject;
  final Json answers;
  final Json working;
  final Json defaults;
  final bool practice;
  final Json? approved;
  final String? approvedAt;
  final Json? ready;
  final Json? confirmedAnswers;
  final String? head;
  final Json? flight;
  final String? error;
  final Json? rejectedAnswers;
  final List<String> rejectedIds;

  bool get isDraft =>
      ready == null &&
      canonicalJson(working) !=
          canonicalJson(approved ?? confirmedAnswers ?? defaults);

  bool get hasPendingWork {
    final nextReady = ready;
    if (nextReady == null) return false;
    if (rejectedAnswers != null &&
        canonicalJson(nextReady) == canonicalJson(rejectedAnswers)) {
      return false;
    }
    if (confirmedAnswers != null) {
      return canonicalJson(nextReady) != canonicalJson(confirmedAnswers);
    }
    return true;
  }

  bool get isSynced =>
      !practice &&
      error == null &&
      flight == null &&
      head != null &&
      confirmedAnswers != null &&
      ready != null &&
      canonicalJson(ready) == canonicalJson(confirmedAnswers);

  String get statusLabel {
    if (error != null) return 'Needs attention';
    if (practice) return isDraft ? 'Draft' : 'On device';
    if (isDraft) return 'Draft';
    if (flight != null || hasPendingWork) return 'Queued';
    return head != null ? 'Synced' : 'On device';
  }

  ScoutingUploadTarget toTarget() => ScoutingUploadTarget(
    event: subject.event,
    match: subject.match,
    station: subject.station,
    scout: subject.scout,
    gamePackId: subject.gamePack,
    formId: subject.form,
  );

  ScoutingRecord copyWith({
    ScoutingSubject? subject,
    Json? answers,
    Json? working,
    Json? defaults,
    bool? practice,
    Json? approved,
    bool clearApproved = false,
    String? approvedAt,
    Json? ready,
    bool clearReady = false,
    Json? confirmedAnswers,
    String? head,
    Json? flight,
    bool clearFlight = false,
    String? error,
    bool clearError = false,
    Json? rejectedAnswers,
    bool clearRejectedAnswers = false,
    List<String>? rejectedIds,
  }) => ScoutingRecord(
    key: key,
    subject: subject ?? this.subject,
    answers: answers ?? this.answers,
    working: working ?? this.working,
    defaults: defaults ?? this.defaults,
    practice: practice ?? this.practice,
    approved: clearApproved ? null : (approved ?? this.approved),
    approvedAt: approvedAt ?? this.approvedAt,
    ready: clearReady ? null : (ready ?? this.ready),
    confirmedAnswers: confirmedAnswers ?? this.confirmedAnswers,
    head: head ?? this.head,
    flight: clearFlight ? null : (flight ?? this.flight),
    error: clearError ? null : (error ?? this.error),
    rejectedAnswers: clearRejectedAnswers
        ? null
        : (rejectedAnswers ?? this.rejectedAnswers),
    rejectedIds: rejectedIds ?? this.rejectedIds,
  );

  Json toJson() => {
    'key': key,
    'subject': subject.toJson(),
    'answers': answers,
    'working': working,
    'defaults': defaults,
    'practice': practice,
    if (approved != null) 'approved': approved,
    if (approvedAt != null) 'approvedAt': approvedAt,
    if (ready != null) 'ready': ready,
    if (confirmedAnswers != null) 'confirmedAnswers': confirmedAnswers,
    if (head != null) 'head': head,
    if (flight != null) 'flight': flight,
    if (error != null) 'error': error,
    if (rejectedAnswers != null) 'rejectedAnswers': rejectedAnswers,
    if (rejectedIds.isNotEmpty) 'rejectedIds': rejectedIds,
  };
}

/// Bearimetric owns working answers. Only immutable, eligible uploads enter Grove.
class ScoutingStore {
  ScoutingStore(
    this.grove, {
    required this.box,
    required String endpoint,
    required Future<String?> subject,
  }) {
    _scope = subject.then((id) {
      if (id == null) throw StateError('Tablet identity is unavailable');
      return '${const Uuid().v5(Namespace.url.value, jsonEncode([endpoint, id]))}:';
    });
    final transport = grove.transport;
    if (transport is GroveConnectionTransport) {
      _connection = transport.watchConnection().listen((_) => _wake());
    }
    _sync = grove.watchSyncStatus().listen(
      (_) => _wake(),
      onError: (Object _) {},
    );
    _wake();
  }

  final Grove grove;
  final Box<String>? box;
  final _memory = <String, String>{};
  late final Future<String> _scope;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  StreamSubscription<GroveConnectionState>? _connection;
  late final StreamSubscription<GroveSyncStatus> _sync;
  Future<void> _writes = Future.value();
  bool _closed = false;
  bool _draining = false;
  bool _wakeAgain = false;

  bool get _online {
    final transport = grove.transport;
    return transport is! GroveConnectionTransport ||
        transport.connectionState == GroveConnectionState.connected;
  }

  Future<String> _storageKey(String key) async =>
      '${await _scope}${const Uuid().v5(Namespace.url.value, key)}';

  ScoutingRecord? _tryDecode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return ScoutingRecord.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  Future<ScoutingRecord?> read(String key) async {
    final scoped = await _storageKey(key);
    final value = box?.get(scoped) ?? _memory[scoped];
    return value == null ? null : _tryDecode(value);
  }

  Future<List<ScoutingRecord>> records() async {
    final scope = await _scope;
    final keys = (box?.keys ?? _memory.keys)
        .whereType<String>()
        .where((key) => key.startsWith(scope))
        .toList();
    final items = <ScoutingRecord>[];
    for (final key in keys) {
      final raw = box?.get(key) ?? _memory[key];
      if (raw == null) continue;
      final parsed = _tryDecode(raw);
      if (parsed != null) items.add(parsed);
    }
    return items;
  }

  Future<void> _writeSerialized(Future<void> Function() action) {
    if (_closed) {
      return Future.error(StateError('The tablet storage session ended'));
    }
    final result = _writes.then((_) async {
      await action();
      if (!_closed) _changes.add(null);
    });
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> update(
    String key,
    ScoutingRecord Function(ScoutingRecord?) change,
  ) => _writeSerialized(() async {
    final scoped = await _storageKey(key);
    final next = jsonEncode(change(await read(key)).toJson());
    if (box case final target?) {
      await target.put(scoped, next);
    } else {
      _memory[scoped] = next;
    }
  });

  Future<void> _updateIfPresent(
    String key,
    ScoutingRecord Function(ScoutingRecord) change,
  ) => _writeSerialized(() async {
    final existing = await read(key);
    if (existing == null) return;
    final scoped = await _storageKey(key);
    final next = jsonEncode(change(existing).toJson());
    if (box case final target?) {
      await target.put(scoped, next);
    } else {
      _memory[scoped] = next;
    }
  });

  Future<void> save(
    String key, {
    required ScoutingSubject subject,
    required Json answers,
    required bool practice,
    required Json working,
    required Json defaults,
    Json? ready,
    ScoutingRecord? initial,
    bool forceRetry = false,
  }) async {
    await update(key, (current) {
      final base = current ?? initial;
      final approved = ready ?? base?.approved;
      final eligible =
          approved != null && canonicalJson(approved) == canonicalJson(working)
          ? approved
          : null;
      final approvedChanged =
          ready != null &&
          (base?.approvedAt == null ||
              canonicalJson(ready) != canonicalJson(base?.approved));
      final clearError =
          ready != null &&
          (forceRetry ||
              canonicalJson(ready) != canonicalJson(base?.rejectedAnswers));
      return ScoutingRecord(
        key: key,
        subject: subject,
        answers: Map.of(answers),
        working: Map.of(working),
        defaults: Map.of(defaults),
        practice: practice,
        approved: approved,
        approvedAt: approvedChanged
            ? DateTime.now().toUtc().toIso8601String()
            : base?.approvedAt,
        ready: eligible,
        confirmedAnswers: practice && ready != null
            ? ready
            : base?.confirmedAnswers,
        head: base?.head,
        flight: base?.flight,
        error: clearError ? null : base?.error,
        rejectedAnswers: clearError ? null : base?.rejectedAnswers,
        rejectedIds: base?.rejectedIds ?? const [],
      );
    });
    if (_online) _wake();
  }

  Future<void> retry(String key) async {
    await update(key, (current) {
      final record = current!;
      return record.copyWith(clearError: true, clearRejectedAnswers: true);
    });
    _wake();
  }

  Future<void> discardRecord(String key) => _writeSerialized(() async {
    final scoped = await _storageKey(key);
    final existing = await read(key);
    if (existing?.flight != null) {
      throw StateError('An active upload is in flight.');
    }
    if (box case final target?) {
      await target.delete(scoped);
    } else {
      _memory.remove(scoped);
    }
  });

  Future<int> clearSyncedAndPractice() async {
    var removed = 0;
    await _writeSerialized(() async {
      final items = await records();
      for (final record in items) {
        if (record.practice || record.isSynced) {
          final scoped = await _storageKey(record.key);
          if (box case final target?) {
            await target.delete(scoped);
          } else {
            _memory.remove(scoped);
          }
          removed++;
        }
      }
    });
    return removed;
  }

  void _wake() {
    if (_closed) return;
    if (_draining) {
      _wakeAgain = true;
      return;
    }
    _draining = true;
    unawaited(_drain());
  }

  Future<void> _drain() async {
    try {
      do {
        _wakeAgain = false;
        for (final row in await records()) {
          if (_closed) return;
          if (row.practice) continue;
          try {
            await _deliver(row);
          } catch (error) {
            if (_closed) return;
            await _updateIfPresent(row.key, (latest) {
              return latest.copyWith(error: error.toString());
            });
          }
        }
      } while (_wakeAgain && !_closed);
    } catch (_) {
      // A storage or identity failure is surfaced when the scout tries to save.
    } finally {
      _draining = false;
    }
  }

  Future<void> _deliver(ScoutingRecord row) async {
    var flight = row.flight;
    if (flight != null) {
      final flightId = flight['id'] as String;
      final outcome = await grove.createDelivery<GamePackReport>(flightId);
      if (outcome.confirmed || outcome.error != null) {
        final flightAnswers = Map<String, dynamic>.from(
          flight['answers'] as Map,
        );
        await _updateIfPresent(row.key, (latest) {
          if (outcome.confirmed) {
            return latest.copyWith(
              clearFlight: true,
              clearError: true,
              clearRejectedAnswers: true,
              head: flightId,
              confirmedAnswers: flightAnswers,
            );
          }
          return latest.copyWith(
            clearFlight: true,
            error: outcome.error,
            rejectedAnswers: flightAnswers,
            rejectedIds: [...latest.rejectedIds, flightId],
          );
        });
        _wakeAgain = true;
        return;
      }
      if (outcome.queued || !_online || _closed) return;
    } else {
      if (!_online || _closed || !row.hasPendingWork) return;
      // Persist the exact payload before any handoff. Re-read within the write
      // queue so an edit racing this scan cannot freeze a stale snapshot.
      await _updateIfPresent(row.key, (latest) {
        if (!latest.hasPendingWork) return latest;
        final parent = latest.head;
        flight = {
          ...latest.subject.toJson(),
          'id': const Uuid().v4(),
          'capturedAt':
              latest.approvedAt ?? DateTime.now().toUtc().toIso8601String(),
          'answers': latest.ready,
          'supersedes': parent,
          'reason': parent == null ? null : 'Updated by the scout',
        };
        return latest.copyWith(flight: flight, clearError: true);
      });
    }
    if (flight != null && !_closed && _online) {
      try {
        await grove.stageCreate(gamePackReportEntity.decode(flight!));
      } catch (error) {
        if (_closed) return;
        final rawAnswers = flight!['answers'];
        final flightAnswers = rawAnswers is Map
            ? Map<String, dynamic>.from(rawAnswers)
            : null;
        await _updateIfPresent(
          row.key,
          (latest) => latest.copyWith(
            clearFlight: true,
            error: error.toString(),
            rejectedAnswers: flightAnswers,
          ),
        );
      }
    }
  }

  void close() {
    _closed = true;
    unawaited(_connection?.cancel());
    unawaited(_sync.cancel());
    unawaited(_changes.close());
  }
}

class ScoutingUploadTarget {
  const ScoutingUploadTarget({
    required this.event,
    required this.match,
    required this.station,
    required this.gamePackId,
    required this.formId,
    this.scout,
  });

  final String event;
  final String match;
  final int station;
  final String gamePackId;
  final String formId;
  final String? scout;
}
