import 'dart:async';

import 'package:uuid/uuid.dart';

import 'entity.dart';
import 'query.dart';
import 'transport.dart';

const _maxRejectedEntries = 200;

class Grove {
  Grove({required this.registry, required this.transport, GroveCache? cache})
    : cache = cache ?? MemoryGroveCache() {
    final connection = transport;
    if (connection is GroveConnectionTransport) {
      _connectionSubscription = connection.watchConnection().listen((state) {
        if (state == GroveConnectionState.connected) {
          _syncTimer?.cancel();
          _scheduleSync(Duration.zero);
        }
      });
    } else {
      _scheduleSync(Duration.zero);
    }
  }
  final EntityRegistry registry;
  final GroveTransport transport;
  final GroveCache cache;
  final _localChanges = StreamController<String?>.broadcast();
  Future<void> _queueTail = Future.value();
  bool _closed = false;
  Future<void>? _closing;
  Timer? _syncTimer;
  StreamSubscription<GroveConnectionState>? _connectionSubscription;
  String? _syncError;

  GroveQuery<T> query<T>() {
    final descriptor = registry.descriptor<T>();
    return GroveQuery(
      this,
      descriptor,
      QueryDescription(
        type: descriptor.type,
        schemaVersion: descriptor.version,
      ),
    );
  }

  List<Json> _normalizeEntries(Object? raw) {
    if (raw is! List) return <Json>[];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<List<Json>> _pending() async =>
      _normalizeEntries((await cache.read('pending'))?['mutations']);

  Future<int> get pendingMutationCount async => (await _pending()).length;

  /// Reads the local delivery outcome for an immutable create, without a
  /// network request. A missing receipt can safely be replayed with the same ID.
  Future<({bool queued, bool confirmed, String? error})> createDelivery<T>(
    String id,
  ) async {
    final type = registry.descriptor<T>().type;
    final state = await cache.read('pending');
    final mutationId = 'create:${canonicalJson([type, id])}';
    bool matches(Json entry) {
      final mutation = entry['mutation'];
      return mutation is Map && mutation['mutationId'] == mutationId;
    }

    final rejected = _normalizeEntries(state?['rejected'])
        .where(matches)
        .lastOrNull;
    final queued = _normalizeEntries(state?['mutations']).any(matches);
    final receipt = await cache.read('query:${_idQuery(type, id).key}');
    return (
      queued: queued,
      confirmed: (receipt?['records'] as List?)?.isNotEmpty == true,
      error: rejected?['error'] as String?,
    );
  }

  Future<void> dismissRejected(String mutationId) => _serialized(() async {
    if (_closed) return;
    final state = await cache.read('pending');
    if (state == null) return;
    final pending = _normalizeEntries(state['mutations']);
    final rejected = _normalizeEntries(state['rejected'])
      ..removeWhere((entry) {
        final mutation = entry['mutation'];
        return mutation is Map && mutation['mutationId'] == mutationId;
      });
    await cache.write('pending', {'mutations': pending, 'rejected': rejected});
    _emitLocalChange(null);
  });

  Future<void> clearRejected() => _serialized(() async {
    if (_closed) return;
    final state = await cache.read('pending');
    if (state == null) return;
    final pending = _normalizeEntries(state['mutations']);
    await cache.write('pending', {
      'mutations': pending,
      'rejected': const <Json>[],
    });
    _emitLocalChange(null);
  });

  void _emitLocalChange(String? type) {
    if (!_closed && !_localChanges.isClosed) {
      _localChanges.add(type);
    }
  }

  Future<GroveSyncStatus> _syncStatus() async {
    final state = await cache.read('pending');
    return GroveSyncStatus(
      pending: _normalizeEntries(state?['mutations']).length,
      rejected: _normalizeEntries(state?['rejected']).length,
      error: _syncError,
    );
  }

  Stream<GroveSyncStatus> watchSyncStatus() {
    late StreamController<GroveSyncStatus> controller;
    StreamSubscription<String?>? subscription;
    var cancelled = false;
    var tail = Future.value();
    void push() {
      tail = tail.then((_) async {
        if (cancelled) return;
        try {
          final status = await _syncStatus();
          if (!cancelled && !controller.isClosed && controller.hasListener) {
            controller.add(status);
          }
        } catch (error, stack) {
          if (!cancelled && !controller.isClosed && controller.hasListener) {
            controller.addError(error, stack);
          }
        }
      });
    }

    controller = StreamController(
      onListen: () {
        subscription = _localChanges.stream.listen(
          (_) => push(),
          onDone: () {
            cancelled = true;
            unawaited(tail.whenComplete(controller.close));
          },
        );
        push();
      },
      onCancel: () {
        cancelled = true;
        return subscription?.cancel();
      },
    );
    return controller.stream;
  }

  QueryDescription _idQuery(String type, String id) => QueryDescription(
    type: type,
    schemaVersion: registry.named(type).version,
    filters: [QueryFilter('id', FilterOperator.equal, id)],
  );

  Future<void> _cacheRecord(EntityRecord record) async {
    final query = _idQuery(record.type, record.id);
    final previous = await cache.read('query:${query.key}');
    if (previous != null && (previous['revision'] as int) > record.revision) {
      return;
    }
    await cache.write(
      'query:${query.key}',
      QuerySnapshot(
        record.deleted ? [] : [record],
        revision: record.revision,
      ).toJson(),
    );
  }

  void _scheduleSync(Duration delay) {
    final connection = transport;
    if (_closed ||
        _syncTimer?.isActive == true ||
        (connection is GroveConnectionTransport &&
            connection.connectionState != GroveConnectionState.connected)) {
      return;
    }
    _syncTimer = Timer(delay, () async {
      try {
        await synchronize();
      } catch (error) {
        _syncError = error.toString();
        _emitLocalChange(null);
      }
      if (!_closed) {
        try {
          if (await pendingMutationCount > 0) {
            _scheduleSync(const Duration(seconds: 5));
          }
        } catch (error) {
          _syncError = error.toString();
          _emitLocalChange(null);
        }
      }
    });
  }

  Future<R> _serialized<R>(Future<R> Function() operation) {
    if (_closed) return Future.error(const GroveOffline());
    final completer = Completer<R>();
    _queueTail = _queueTail.then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<QueryResult<T>> fetch<T>(
    GroveQuery<T> query, {
    bool cacheEntities = false,
  }) async {
    QuerySnapshot snapshot;
    var offline = false;
    var hasSnapshot = true;
    try {
      snapshot = await transport.fetch(query.description);
      await cache.write('query:${query.description.key}', snapshot.toJson());
      if (cacheEntities) {
        for (final record in snapshot.records) {
          await _cacheRecord(record);
        }
      }
    } catch (error) {
      if (error is! GroveOffline && error is! GroveRequestTimeout) rethrow;
      offline = true;
      final cached = await cache.read('query:${query.description.key}');
      hasSnapshot = cached != null;
      snapshot = cached == null
          ? QuerySnapshot([])
          : QuerySnapshot.fromJson(cached);
    }
    return _decode(query, snapshot, offline: offline, hasSnapshot: hasSnapshot);
  }

  Future<QueryResult<T>> _decode<T>(
    GroveQuery<T> query,
    QuerySnapshot snapshot, {
    bool offline = false,
    bool hasSnapshot = true,
  }) async {
    final records = {for (final record in snapshot.records) record.id: record};
    final unsupported = <EntityRecord>[];
    for (final entry in await _pending()) {
      final rawMutation = entry['mutation'];
      if (rawMutation is! Map) continue;
      final EntityMutation mutation;
      try {
        mutation = EntityMutation.fromJson(
          Map<String, dynamic>.from(rawMutation),
        );
      } catch (_) {
        continue;
      }
      if (mutation.type != query.description.type) continue;
      final rawBase = entry['base'];
      final base =
          records[mutation.id] ??
          (rawBase is Map
              ? EntityRecord.fromJson(Map<String, dynamic>.from(rawBase))
              : null);
      if (mutation.kind == MutationKind.create && base != null) continue;
      try {
        final record = commitMutation(
          registry,
          mutation,
          base,
          snapshot.revision,
        );
        records[mutation.id] = record;
      } on UnsupportedSchema {
        if (base != null) unsupported.add(base);
      } on GroveException {
        continue;
      }
    }
    final latest = <EntityRecord>[];
    for (final record in records.values.where((r) => !r.deleted)) {
      try {
        latest.add(
          EntityRecord(
            type: record.type,
            id: record.id,
            version: query.descriptor.version,
            data: query.descriptor.latest(record.data, record.version),
            revision: record.revision,
          ),
        );
      } on UnsupportedSchema {
        unsupported.add(record);
      }
    }
    final selected = evaluateQuery(query.description, latest);
    return QueryResult(
      selected.map((r) => query.descriptor.decode(r.data)),
      complete: !offline && unsupported.isEmpty,
      offline: offline,
      hasSnapshot: hasSnapshot,
      unsupported: List.unmodifiable(unsupported),
      revision: snapshot.revision,
    );
  }

  Stream<QueryResult<T>> watch<T>(GroveQuery<T> query) {
    late StreamController<QueryResult<T>> controller;
    StreamSubscription<QuerySnapshot>? remote;
    StreamSubscription<String?>? local;
    QuerySnapshot? latest;
    var offline = true;
    var hasSnapshot = false;
    var cancelled = false;
    Future<void> tail = Future.value();
    void emit({QuerySnapshot? received, bool? disconnected}) {
      tail = tail
          .then((_) async {
            if (cancelled) return;
            final snapshot = received ?? latest ?? QuerySnapshot([]);
            latest = snapshot;
            offline = disconnected ?? offline;
            hasSnapshot = received != null || hasSnapshot;
            if (!offline && received != null) {
              await cache.write(
                'query:${query.description.key}',
                snapshot.toJson(),
              );
            }
            final value = await _decode(
              query,
              snapshot,
              offline: offline,
              hasSnapshot: hasSnapshot,
            );
            if (!cancelled) controller.add(value);
          })
          .catchError((Object error, StackTrace stack) {
            if (!cancelled) controller.addError(error, stack);
          });
    }

    controller = StreamController(
      onListen: () async {
        try {
          final cached = await cache.read('query:${query.description.key}');
          if (cancelled) return;
          if (cached != null) {
            emit(received: QuerySnapshot.fromJson(cached), disconnected: true);
          }
        } catch (_) {
          if (cancelled) return;
        }
        if (query.descriptor.offlineMutable) {
          local = _localChanges.stream.listen((type) {
            if ((type == null || type == query.descriptor.type) &&
                latest != null) {
              emit();
            }
          });
        }
        remote = transport
            .watch(query.description)
            .listen(
              (snapshot) {
                emit(received: snapshot, disconnected: false);
                _scheduleSync(Duration.zero);
              },
              onError: (Object error, StackTrace stack) {
                if (error is GroveOffline) {
                  emit(disconnected: true);
                } else {
                  tail = tail
                      .then((_) async {
                        if (cancelled) return;
                        if (error is GroveException &&
                            error.code == 'forbidden') {
                          latest = null;
                          hasSnapshot = false;
                          await cache.remove('query:${query.description.key}');
                        }
                        if (!cancelled) controller.addError(error, stack);
                      })
                      .catchError((Object e, StackTrace s) {
                        if (!cancelled) controller.addError(e, s);
                      });
                }
              },
              onDone: () {
                unawaited(tail.whenComplete(controller.close));
              },
            );
      },
      onCancel: () async {
        cancelled = true;
        await remote?.cancel();
        await local?.cancel();
      },
    );
    return controller.stream;
  }

  /// Durably queues an append-only record with a retry key derived from its ID.
  /// Allocate a new entity ID for every distinct submission.
  Future<T> stageCreate<T>(T entity) => _serialized(() async {
    if (_closed) throw const GroveOffline();
    final descriptor = registry.descriptor<T>();
    if (!descriptor.offlineMutable) {
      throw const GroveException(
        'online_required',
        'This entity cannot be staged offline',
      );
    }
    final data = descriptor.encode(entity);
    final id = data['id'] as String;
    final mutation = EntityMutation(
      mutationId: 'create:${canonicalJson([descriptor.type, id])}',
      type: descriptor.type,
      id: id,
      version: descriptor.version,
      kind: MutationKind.create,
      data: data,
    );
    final pending = await _pending();
    for (final entry in pending) {
      final previous = entry['mutation'];
      if (previous is! Map || previous['mutationId'] != mutation.mutationId) {
        continue;
      }
      if (canonicalJson(previous) != canonicalJson(mutation.toJson())) {
        throw const GroveException(
          'conflict',
          'This submission ID is already queued with different contents',
        );
      }
      return descriptor.decode(data);
    }
    return descriptor.read(await _queue(mutation, null, pending));
  });

  /// Observes other authenticated viewers of this entity while subscribed.
  Stream<List<GrovePresencePeer>> watchPresence<T>(String id) {
    final source = transport;
    if (source is! GrovePresenceTransport) return Stream.value(const []);
    return (source as GrovePresenceTransport).watchPresence(
      registry.descriptor<T>().type,
      id,
    );
  }

  Future<T> create<T>(T entity, {bool allowOffline = true}) =>
      _serialized(() async {
        if (_closed) throw const GroveOffline();
        final descriptor = registry.descriptor<T>();
        final data = descriptor.encode(entity);
        final mutation = EntityMutation(
          mutationId: const Uuid().v4(),
          type: descriptor.type,
          id: data['id'] as String,
          version: descriptor.version,
          kind: MutationKind.create,
          data: data,
        );
        return descriptor.read(
          await _mutateUnlocked(
            descriptor,
            mutation,
            null,
            allowOffline: allowOffline,
          ),
        );
      });

  Future<EntityRecord> _current<T>(String id) async {
    final query = this.query<T>().byId(id);
    // Use the raw record for schema-preserving writes and the pending overlay
    // for repeated offline edits.
    QuerySnapshot snapshot;
    try {
      snapshot = await transport.fetch(query.description);
      await cache.write('query:${query.description.key}', snapshot.toJson());
    } catch (error) {
      if (error is! GroveOffline && error is! GroveRequestTimeout) rethrow;
      final cached = await cache.read('query:${query.description.key}');
      snapshot = cached == null
          ? QuerySnapshot([])
          : QuerySnapshot.fromJson(cached);
    }
    EntityRecord? current = snapshot.records
        .where((r) => r.id == id)
        .firstOrNull;
    for (final entry in await _pending()) {
      final rawMutation = entry['mutation'];
      if (rawMutation is! Map) continue;
      final EntityMutation mutation;
      try {
        mutation = EntityMutation.fromJson(
          Map<String, dynamic>.from(rawMutation),
        );
      } catch (_) {
        continue;
      }
      if (mutation.type != query.description.type || mutation.id != id) {
        continue;
      }
      final rawBase = entry['base'];
      current ??= rawBase is Map
          ? EntityRecord.fromJson(Map<String, dynamic>.from(rawBase))
          : null;
      if (mutation.kind == MutationKind.create && current != null) continue;
      current = commitMutation(registry, mutation, current, snapshot.revision);
    }
    if (current == null || current.deleted) {
      throw const GroveException('not_found', 'Entity not available');
    }
    return current;
  }

  Future<T> update<T>(
    String id,
    T Function(T current) change, {
    T? basedOn,
    bool allowOffline = true,
  }) => _serialized(() async {
    if (_closed) throw const GroveOffline();
    final descriptor = registry.descriptor<T>();
    final current = await _current<T>(id);
    final before = descriptor.encode(basedOn ?? descriptor.read(current));
    if (before['id'] != id) throw ArgumentError('Base entity ID mismatch');
    final after = descriptor.encode(
      change(descriptor.decode(cloneJson(before))),
    );
    final changes = changedFields(before, after);
    if (after['id'] != id) throw ArgumentError('Entity ID is immutable');
    if (changes.isEmpty) return descriptor.read(current);
    final mutation = EntityMutation(
      mutationId: const Uuid().v4(),
      type: descriptor.type,
      id: id,
      version: descriptor.version,
      kind: MutationKind.update,
      changes: changes,
    );
    return descriptor.read(
      await _mutateUnlocked(
        descriptor,
        mutation,
        current,
        allowOffline: allowOffline,
      ),
    );
  });

  Future<void> delete<T>(String id, {bool allowOffline = true}) =>
      _serialized(() async {
        if (_closed) throw const GroveOffline();
        final descriptor = registry.descriptor<T>();
        final current = await _current<T>(id);
        await _mutateUnlocked(
          descriptor,
          EntityMutation(
            mutationId: const Uuid().v4(),
            type: descriptor.type,
            id: id,
            version: descriptor.version,
            kind: MutationKind.delete,
          ),
          current,
          allowOffline: allowOffline,
        );
      });

  Future<EntityRecord> _mutateUnlocked<T>(
    EntityDescriptor<T> descriptor,
    EntityMutation mutation,
    EntityRecord? base, {
    required bool allowOffline,
  }) async {
    final canQueue = allowOffline && descriptor.offlineMutable;
    final pending = await _pending();
    if (pending.isEmpty || !canQueue) {
      try {
        final result = await transport.mutate(mutation);
        await _cacheRecord(result);
        return result;
      } on GroveOffline {
        if (!canQueue) rethrow;
      } on GroveRequestTimeout {
        if (!canQueue) rethrow;
      } on GroveException catch (error) {
        if (!canQueue || error.code != 'unauthenticated') rethrow;
      }
    }
    return _queue(mutation, base, pending);
  }

  Future<EntityRecord> _queue(
    EntityMutation mutation,
    EntityRecord? base,
    List<Json> pending,
  ) async {
    final local = commitMutation(registry, mutation, base, base?.revision ?? 0);
    pending.add({'mutation': mutation.toJson(), 'base': base?.toJson()});
    final state = await cache.read('pending') ?? {};
    await cache.write('pending', {...state, 'mutations': pending});
    _emitLocalChange(mutation.type);
    _scheduleSync(Duration.zero);
    return local;
  }

  /// Last accepted server commit wins per changed field. Replayed mutation IDs
  /// are idempotent; deletes retain tombstones, so stale edits cannot resurrect.
  Future<void> synchronize() => _serialized(() async {
    if (_closed) return;
    final state = await cache.read('pending') ?? {};
    final pending = _normalizeEntries(state['mutations']);
    final rejected = _normalizeEntries(state['rejected']);
    while (pending.isNotEmpty && !_closed) {
      final entry = pending.first;
      final rawMutation = entry['mutation'];
      EntityMutation? mutation;
      try {
        if (rawMutation is! Map) {
          throw const FormatException('Corrupt queued mutation');
        }
        mutation = EntityMutation.fromJson(
          Map<String, dynamic>.from(rawMutation),
        );
      } catch (error) {
        rejected.add({...entry, 'error': error.toString()});
        if (rejected.length > _maxRejectedEntries) {
          rejected.removeRange(0, rejected.length - _maxRejectedEntries);
        }
        pending.removeAt(0);
        await cache.write('pending', {
          'mutations': pending,
          'rejected': rejected,
        });
        _emitLocalChange(null);
        continue;
      }
      try {
        final record = await transport.mutate(mutation);
        await _cacheRecord(record);
      } on GroveOffline {
        return;
      } on GroveRequestTimeout {
        return;
      } on GroveException catch (error) {
        if (!(error.code == 'forbidden' &&
                mutation.kind == MutationKind.create &&
                mutation.mutationId.startsWith('create:')) &&
            !const {
              'conflict',
              'not_found',
              'unsupported_schema',
              'invalid_request',
            }.contains(error.code)) {
          rethrow;
        }
        rejected.add({...entry, 'error': error.toString()});
        if (rejected.length > _maxRejectedEntries) {
          rejected.removeRange(0, rejected.length - _maxRejectedEntries);
        }
      }
      pending.removeAt(0);
      _syncError = null;
      await cache.write('pending', {
        'mutations': pending,
        'rejected': rejected,
      });
      _emitLocalChange(mutation.type);
    }
  });

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    _syncTimer?.cancel();
    await _connectionSubscription?.cancel();
    await transport.close();
    await _queueTail;
    await _localChanges.close();
  }
}

/// Submission state distinguishes durable local acceptance from server commit.
class GroveSyncStatus {
  const GroveSyncStatus({
    required this.pending,
    required this.rejected,
    this.error,
  });
  final int pending;
  final int rejected;
  final String? error;
}
