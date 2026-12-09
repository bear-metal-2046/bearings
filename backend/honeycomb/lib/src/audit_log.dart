import 'dart:convert';

import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:sqlite3/sqlite3.dart';

/// Reads committed mutation receipts alongside changes made outside mutate().
class AuditLog {
  /// Initializes the indexes and the table for non-mutation events.
  AuditLog(this._database) {
    _database
      ..execute('''
CREATE TABLE IF NOT EXISTS audit_events (
  id INTEGER PRIMARY KEY,
  revision INTEGER NOT NULL,
  actor TEXT NOT NULL,
  timestamp TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  action TEXT NOT NULL,
  details TEXT NOT NULL
)''')
      ..execute(
        'CREATE INDEX IF NOT EXISTS audit_events_revision '
        'ON audit_events(revision, id)',
      )
      ..execute(
        'CREATE INDEX IF NOT EXISTS audit_events_actor '
        'ON audit_events(actor, revision, id)',
      )
      ..execute(
        'CREATE INDEX IF NOT EXISTS audit_events_entity '
        'ON audit_events(entity_type, entity_id, revision, id)',
      )
      ..execute(
        'CREATE INDEX IF NOT EXISTS mutations_actor '
        'ON mutations(actor, revision)',
      );
  }

  final Database _database;

  /// Stores an event after the caller confirms the action succeeded.
  void record({
    required int revision,
    required String actor,
    required String type,
    required String id,
    required String action,
    Json details = const {},
  }) {
    _database.execute(
      'INSERT INTO audit_events '
      '(revision,actor,timestamp,entity_type,entity_id,action,details) '
      'VALUES (?,?,?,?,?,?,?)',
      [
        revision,
        actor,
        DateTime.now().toUtc().toIso8601String(),
        type,
        id,
        action,
        jsonEncode(details),
      ],
    );
  }

  /// Stores a change performed outside the normal Grove mutation path.
  void recordChange({
    required int revision,
    required String actor,
    required String type,
    required String id,
    required Json? before,
    required Json? after,
  }) => record(
    revision: revision,
    actor: actor,
    type: type,
    id: id,
    action: before == null ? 'create' : (after == null ? 'delete' : 'update'),
    details: _details(type, before, after),
  );

  /// Returns a revision-ordered page restricted to readable entity types.
  Json page(Json filters, Set<String> readableTypes) {
    String? string(String key, int max) {
      final value = filters[key];
      if (value == null) return null;
      if (value is! String || value.isEmpty || value.length > max) {
        throw ArgumentError('Invalid audit filter: $key');
      }
      return value;
    }

    String? date(String key) {
      final value = string(key, 40);
      if (value == null) return null;
      final parsed = DateTime.tryParse(value);
      if (parsed == null) throw ArgumentError('Invalid audit date');
      return parsed.toUtc().toIso8601String();
    }

    final actor = string('actor', 256);
    final type = string('type', 128);
    final entityId = string('entityId', 256);
    final action = string('action', 40);
    // Automated service activity (imports) is hidden unless asked for.
    final includeSystem = filters['includeSystem'] == true;
    final from = date('from');
    final until = date('until');
    if (type != null && !readableTypes.contains(type)) {
      throw const GroveException('forbidden', 'Entity history is unavailable');
    }
    final types = type == null ? readableTypes : {type};
    final sortedTypes = readableTypes.toList()..sort();
    if (types.isEmpty) return {'entries': <Json>[], 'entityTypes': sortedTypes};

    final cursor = string('before', 40);
    final parts = cursor?.split(':');
    final revision = parts?.length == 2 ? int.tryParse(parts!.first) : null;
    final eventId = parts?.length == 2 ? int.tryParse(parts!.last) : null;
    if (cursor != null &&
        (revision == null || revision < 1 || eventId == null || eventId < 0)) {
      throw ArgumentError('Invalid audit cursor');
    }

    final args = <Object?>[];
    String where(
      String type,
      String id,
      String actionColumn,
      String rowId,
      int? revision,
      int? eventId,
    ) {
      final conditions = [
        '$type IN (${List<String>.filled(types.length, '?').join(',')})',
        if (actor != null) 'actor = ?',
        if (actor == null && !includeSystem) "actor NOT LIKE 'honeycomb:%'",
        if (entityId != null) '$id = ?',
        if (action != null) '$actionColumn = ?',
        if (from != null) 'julianday(timestamp) >= julianday(?)',
        if (until != null) 'julianday(timestamp) < julianday(?)',
        if (revision != null) '(revision, $rowId) < (?, ?)',
      ];
      args.addAll([
        ...types,
        ?actor,
        ?entityId,
        ?action,
        ?from,
        ?until,
        if (revision != null) ...[revision, eventId],
      ]);
      return conditions.join(' AND ');
    }

    const mutationType = r"json_extract(mutation, '$.type')";
    const mutationEntity = r"json_extract(mutation, '$.id')";
    const mutationAction = r"json_extract(mutation, '$.kind')";
    const limit = 50;
    const batch = 200;

    List<Row> fetch(int? afterRevision, int? afterEvent) {
      args.clear();
      final first = where(
        mutationType,
        mutationEntity,
        mutationAction,
        '0',
        afterRevision,
        afterEvent,
      );
      final second = where(
        'entity_type',
        'entity_id',
        'action',
        'id',
        afterRevision,
        afterEvent,
      );
      return _database.select('''
SELECT revision, actor, timestamp, $mutationType AS entity_type,
       $mutationEntity AS entity_id, $mutationAction AS action, 0 AS event_id,
       result AS payload, mutation
FROM mutations WHERE $first
UNION ALL
SELECT revision, actor, timestamp, entity_type, entity_id, action, id AS event_id,
       details AS payload, NULL AS mutation
FROM audit_events WHERE $second
ORDER BY revision DESC, event_id DESC LIMIT $batch
''', args).toList();
    }

    // Rows are grouped before paging so a burst of edits never spans a page.
    final groups = <List<Row>>[];
    var exhausted = false;
    var afterRevision = revision;
    var afterEvent = eventId;
    while (groups.length <= limit && !exhausted) {
      final rows = fetch(afterRevision, afterEvent);
      exhausted = rows.length < batch;
      for (final row in rows) {
        if (groups.isNotEmpty && _joins(groups.last.last, row)) {
          groups.last.add(row);
        } else {
          groups.add([row]);
        }
      }
      if (rows.isNotEmpty) {
        afterRevision = rows.last['revision'] as int;
        afterEvent = rows.last['event_id'] as int;
      }
    }
    final shown = groups.take(limit).toList();
    final last = shown.isEmpty ? null : shown.last.last;

    return {
      'entityTypes': sortedTypes,
      'entries': [
        for (final group in shown)
          if (group.length == 1) _entry(group.single) else _group(group),
      ],
      if (groups.length > limit && last != null)
        'next': '${last['revision']}:${last['event_id']}',
    };
  }

  /// Consecutive creates, updates or deletes of one entity type belong to one group while each
  /// is within this gap of the next, so a group can span any total length.
  static const _sessionGap = Duration(minutes: 5);

  /// Per-edit detail sent with one group.
  static const _maxEdits = 50;

  /// Rows are newest-first; [older] is the next row after the group's tail.
  static bool _joins(Row tail, Row older) {
    if (!const {'create', 'update', 'delete'}.contains(tail['action']) ||
        older['action'] != tail['action'] ||
        older['entity_type'] != tail['entity_type']) {
      return false;
    }
    final newer = DateTime.tryParse(tail['timestamp'] as String);
    final earlier = DateTime.tryParse(older['timestamp'] as String);
    return newer != null &&
        earlier != null &&
        newer.difference(earlier).abs() <= _sessionGap;
  }

  Json _group(List<Row> rows) {
    final type = rows.first['entity_type'] as String;
    final entities = {for (final row in rows) row['entity_id'] as String};
    final actors = {for (final row in rows) row['actor'] as String}.toList();
    // A net before/after diff only makes sense for one entity's updates that
    // were all committed through mutations, which keep full history.
    final single =
        entities.length == 1 &&
        rows.first['action'] == 'update' &&
        rows.every((row) => row['event_id'] == 0);
    final edits = [
      // Huge groups ship only their newest edits; the count stays exact.
      for (final row in rows.take(_maxEdits))
        () {
          final details = _rowDetails(row);
          final picklist = details['picklist'];
          return <String, Object?>{
            'key': '${row['revision']}:${row['event_id']}',
            'timestamp': row['timestamp'],
            'actor': row['actor'],
            'entityId': row['entity_id'],
            'action': row['action'],
            if (details['label'] != null) 'label': details['label'],
            // Values are omitted to keep large documents out of the payload.
            'fields': [
              for (final item in details['changes'] as List)
                if ((item as Json)['field'] != 'teams') item['field'],
            ],
            if (picklist is Json)
              'picklist': {
                for (final entry in picklist.entries)
                  if (entry.key != 'before' && entry.key != 'after')
                    entry.key: entry.value,
              },
          };
        }(),
    ];
    final Json details;
    if (single) {
      final newest = _resolve(rows.first);
      final oldest = _resolve(rows.last);
      details = _details(type, oldest.before, newest.after, only: oldest.only);
    } else {
      details = const {};
    }
    return {
      'key': '${rows.first['revision']}:${rows.first['event_id']}',
      'timestamp': rows.first['timestamp'],
      'actor': rows.first['actor'],
      'actors': actors,
      'type': type,
      'entityId': rows.first['entity_id'],
      'action': rows.first['action'],
      ...details,
      'group': {
        'count': rows.length,
        'entities': entities.length,
        'shown': edits.length,
        'from': rows.last['timestamp'],
        'until': rows.first['timestamp'],
      },
      'edits': edits,
    };
  }

  /// Reconstructs the entity state before and after one committed row.
  ({Json? before, Json? after, Set<String>? only}) _resolve(Row row) {
    final type = row['entity_type'] as String;
    final id = row['entity_id'] as String;
    final action = row['action'] as String;
    final payload = jsonDecode(row['payload'] as String) as Json;
    if (row['event_id'] != 0) return (before: null, after: null, only: null);
    final result = EntityRecord.fromJson(payload);
    final previous = action == 'create'
        ? null
        : _database
              .select(
                r'''
SELECT result FROM mutations
WHERE json_extract(mutation, '$.type') = ? AND json_extract(mutation, '$.id') = ?
  AND revision < ?
ORDER BY revision DESC LIMIT 1
''',
                [type, id, row['revision']],
              )
              .firstOrNull;
    final before = previous == null
        ? null
        : EntityRecord.fromJson(
            jsonDecode(previous['result'] as String) as Json,
          );
    final requestedFields = action == 'update' && before == null
        ? EntityMutation.fromJson(
            jsonDecode(row['mutation'] as String) as Json,
          ).changes.map((change) => change.path.first).toSet()
        : null;
    return (
      before: before?.data ?? (action == 'delete' ? result.data : null),
      after: action == 'delete' ? null : result.data,
      only: requestedFields,
    );
  }

  Json _rowDetails(Row row) {
    if (row['event_id'] != 0) {
      return jsonDecode(row['payload'] as String) as Json;
    }
    final change = _resolve(row);
    return _details(
      row['entity_type'] as String,
      change.before,
      change.after,
      only: change.only,
    );
  }

  Json _entry(Row row) {
    final type = row['entity_type'] as String;
    final id = row['entity_id'] as String;
    final action = row['action'] as String;
    final details = _rowDetails(row);
    return {
      'key': '${row['revision']}:${row['event_id']}',
      'timestamp': row['timestamp'],
      'actor': row['actor'],
      'type': type,
      'entityId': id,
      'action': action,
      ...details,
    };
  }

  static Json _details(
    String type,
    Json? before,
    Json? after, {
    Set<String>? only,
  }) {
    if (type != 'strategy.picklist') {
      return _fieldDetails(type, before, after, only: only);
    }
    final details = _fieldDetails(
      type,
      before,
      after,
      only: (only ?? {'title', 'emoji'}).intersection({'title', 'emoji'}),
    );
    // Without the prior state, the team order cannot be reconstructed.
    if (only != null) return details;
    final from = _teams(before);
    final to = _teams(after);
    if (_sameList(from, to)) return details;
    final fromSet = from.toSet();
    final toSet = to.toSet();
    final kept = [
      for (final team in from)
        if (toSet.contains(team)) team,
    ];
    final keptAfter = [
      for (final team in to)
        if (fromSet.contains(team)) team,
    ];
    final stable = _commonSubsequence(kept, keptAfter).toSet();
    return {
      ...details,
      'changes': [
        ...details['changes'] as List,
        {'field': 'teams', 'before': from, 'after': to},
      ],
      'picklist': {
        'before': from,
        'after': to,
        'added': [
          for (final team in to)
            if (!fromSet.contains(team)) team,
        ],
        'removed': [
          for (final team in from)
            if (!toSet.contains(team)) team,
        ],
        'moved': [
          for (final team in kept)
            if (!stable.contains(team))
              {
                'team': team,
                'from': from.indexOf(team) + 1,
                'to': to.indexOf(team) + 1,
              },
        ],
      },
    };
  }

  static List<String> _teams(Json? data) {
    if (data == null) return const [];
    try {
      return GrovePicklist.fromJson(data).teamKeys;
    } on Object {
      return const [];
    }
  }

  static bool _sameList(List<String> left, List<String> right) =>
      left.length == right.length &&
      left.indexed.every((entry) => entry.$2 == right[entry.$1]);

  static List<String> _commonSubsequence(List<String> a, List<String> b) {
    final table = List.generate(
      a.length + 1,
      (_) => List.filled(b.length + 1, 0),
    );
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        table[i][j] = a[i] == b[j]
            ? table[i + 1][j + 1] + 1
            : (table[i + 1][j] > table[i][j + 1]
                  ? table[i + 1][j]
                  : table[i][j + 1]);
      }
    }
    final result = <String>[];
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        result.add(a[i]);
        i++;
        j++;
      } else if (table[i + 1][j] >= table[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return result;
  }

  static Json _fieldDetails(
    String type,
    Json? before,
    Json? after, {
    Set<String>? only,
  }) {
    final fields = (only ?? {...?before?.keys, ...?after?.keys}).difference({
      'id',
    });
    final record = after ?? before;
    final label = switch (type) {
      'strategy.picklist' => _short(record?['title']),
      'gamepack' when record?['document'] is Map => _short(
        (record!['document'] as Map)['name'],
      ),
      _ => _short(record?['name']),
    };
    return {
      if (label != null) 'label': label,
      'changes': [
        for (final field in fields)
          if (!(_blank(before?[field]) && _blank(after?[field])) &&
              (canonicalJson(before?[field]) != canonicalJson(after?[field]) ||
                  (before?.containsKey(field) ?? false) !=
                      (after?.containsKey(field) ?? false)))
            {
              'field': field,
              if (before?.containsKey(field) ?? false) 'before': before![field],
              if (after?.containsKey(field) ?? false) 'after': after![field],
            },
      ],
    };
  }

  /// A missing value and an empty string read the same to an auditor.
  static bool _blank(Object? value) => value == null || value == '';

  static String? _short(Object? value) =>
      value is String ? String.fromCharCodes(value.runes.take(160)) : null;
}
