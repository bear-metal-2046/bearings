import 'dart:convert';

import 'package:grove/grove.dart';
import 'package:riverpod/riverpod.dart';

/// A bundled Grove entity snapshot used to power local interactive demo mode.
class DemoGroveSnapshot {
  const DemoGroveSnapshot({
    required this.eventKey,
    required this.season,
    required this.demoSubject,
    required this.records,
  });

  final String eventKey;
  final int season;
  final String demoSubject;
  final List<EntityRecord> records;

  factory DemoGroveSnapshot.fromJson(Map<String, dynamic> json) {
    final rawRecords = (json['records'] as List?) ?? const [];
    return DemoGroveSnapshot(
      eventKey: json['eventKey'] as String,
      season: (json['season'] as num).toInt(),
      demoSubject: json['demoSubject'] as String,
      records: [
        for (final item in rawRecords)
          EntityRecord.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
    );
  }
}

/// Active local demo sandbox state.
class DemoModeState {
  const DemoModeState({
    this.active = false,
    this.snapshot,
    this.sessionVersion = 0,
  });

  final bool active;
  final DemoGroveSnapshot? snapshot;
  final int sessionVersion;
}

class DemoModeNotifier extends Notifier<DemoModeState> {
  @override
  DemoModeState build() => const DemoModeState();

  /// Enter local demo mode using [snapshot].
  void enter(DemoGroveSnapshot snapshot) {
    state = DemoModeState(
      active: true,
      snapshot: snapshot,
      sessionVersion: state.sessionVersion + 1,
    );
  }

  /// Reset all local in-memory demo mutations back to the bundled snapshot.
  void reset() {
    final snapshot = state.snapshot;
    if (!state.active || snapshot == null) return;
    state = DemoModeState(
      active: true,
      snapshot: snapshot,
      sessionVersion: state.sessionVersion + 1,
    );
  }

  /// Leave demo mode and return to normal authentication.
  void exit() {
    state = DemoModeState(
      active: false,
      snapshot: null,
      sessionVersion: state.sessionVersion + 1,
    );
  }
}

final demoModeProvider = NotifierProvider<DemoModeNotifier, DemoModeState>(
  DemoModeNotifier.new,
);

final isDemoModeProvider = Provider<bool>(
  (ref) => ref.watch(demoModeProvider.select((s) => s.active)),
);

/// In-memory [GroveTransport] pre-seeded from a [DemoGroveSnapshot].
class DemoGroveTransport extends MemoryGroveTransport {
  DemoGroveTransport({
    required EntityRegistry registry,
    required this.snapshot,
  }) : super(registry) {
    for (final rec in snapshot.records) {
      final clonedData = jsonDecode(jsonEncode(rec.data)) as Json;
      records['${rec.type}/${rec.id}'] = EntityRecord(
        type: rec.type,
        id: rec.id,
        version: rec.version,
        revision: rec.revision,
        deleted: rec.deleted,
        data: clonedData,
      );
    }
  }

  final DemoGroveSnapshot snapshot;

  @override
  Future<EntityRecord> mutate(EntityMutation mutation) {
    if (mutation.kind == MutationKind.create &&
        mutation.type == 'gamepack.report' &&
        mutation.data != null &&
        mutation.data!['author'] == null) {
      final patched = EntityMutation(
        mutationId: mutation.mutationId,
        type: mutation.type,
        id: mutation.id,
        version: mutation.version,
        kind: mutation.kind,
        data: {...mutation.data!, 'author': snapshot.demoSubject},
        changes: mutation.changes,
      );
      return super.mutate(patched);
    }
    return super.mutate(mutation);
  }
}
