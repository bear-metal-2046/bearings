part of 'audit_page.dart';

/// Service accounts such as TBA imports act as `honeycomb:<name>`.
bool _isSystemActor(String id) => id.startsWith('honeycomb:');

/// Bookkeeping fields that change on every edit and mean nothing to a reader.
const _noiseFields = {'id', 'uuid', 'updatedAt', 'createdAt', 'teamChanges'};

/// Drops bookkeeping fields and changes between blank values.
List<Json> _meaningful(Iterable<Json> changes) => [
  for (final change in changes)
    if (!_noiseFields.contains(change['field']) &&
        !((change['before'] ?? '') == '' && (change['after'] ?? '') == ''))
      change,
];

/// What a person calls one record of this type.
String _noun(String type) => switch (type) {
  'identity.user' => 'user',
  'authorization.role' => 'role',
  'authorization.access' => 'access setting',
  'strategy.picklist' => 'picklist',
  'scouting.scout' => 'scout',
  'gamepack' => 'GamePack',
  'gamepack.assignment' => 'GamePack assignment',
  'gamepack.fixture' => 'GamePack fixture',
  'gamepack.report' => 'scouting report',
  _ => 'record',
};

String _plural(String noun, int count) => count == 1 ? noun : '${noun}s';

String _count(int count, String noun) => '$count ${_plural(noun, count)}';

List<String> _actorIds(Json entry) =>
    (entry['actors'] as List?)?.cast<String>() ?? [entry['actor'] as String];

/// Names the actor, or the first actor and a count when several took part.
String _who(Json entry, Map<String, String> names) {
  final ids = _actorIds(entry);
  final first = _isSystemActor(ids.first)
      ? 'The system'
      : names[ids.first] ?? ids.first;
  return ids.length == 1
      ? first
      : '$first and ${ids.length - 1} ${ids.length == 2 ? 'other' : 'others'}';
}

/// The headline of an entry, written for someone who has never seen an ID.
String _sentence(Json entry, String actor, {String? entityLabel}) {
  final type = entry['type'] as String;
  final action = entry['action'] as String;
  final group = entry['group'] as Json?;
  final entities = group?['entities'] as int? ?? 1;
  final noun = _noun(type);
  final label = entry['label'] as String? ?? entityLabel;
  final named = label == null ? 'a $noun' : 'the $noun “$label”';
  if (group != null && entities > 1) {
    final many = _count(entities, noun);
    return switch (action) {
      'create' => '$actor added $many',
      'delete' => '$actor removed $many',
      _ => '$actor edited $many',
    };
  }
  if (group != null) {
    return '$actor made ${group['count']} edits to $named';
  }
  return switch (action) {
    'create' => '$actor added $named',
    'delete' => '$actor removed $named',
    'block' => '$actor blocked ${label ?? 'a user'}',
    'unblock' => '$actor unblocked ${label ?? 'a user'}',
    'password_reset_sent' =>
      '$actor sent a password reset to ${label ?? 'a user'}',
    'password_setup_sent' =>
      '$actor sent a setup email to ${label ?? 'a user'}',
    'device_revoked' => () {
      final device = entry['device'] as String?;
      final client = entry['client'] as String?;
      final what = [?client, ?device].join(' on ');
      return '$actor unlinked ${what.isEmpty ? 'a device' : what} '
          'for ${label ?? 'a user'}';
    }(),
    'all_devices_revoked' =>
      '$actor unlinked all devices for ${label ?? 'a user'}',
    _ => '$actor changed $named',
  };
}

/// A short line saying what changed, or null when the headline says it all.
String? _whatChanged(Json entry, Map<String, String> roleNames) {
  final group = entry['group'] as Json?;
  final action = entry['action'] as String;
  final entities = group?['entities'] as int? ?? 1;
  if (group != null && entities > 1) {
    if (action != 'update') return null;
    final fields = {
      for (final edit in (entry['edits'] as List).cast<Json>())
        for (final field in (edit['fields'] as List).cast<String>())
          if (!_noiseFields.contains(field)) _humanize(field).toLowerCase(),
    };
    return fields.isEmpty ? null : 'Changed ${fields.join(', ')}';
  }
  if (action != 'update') return null;
  final changes = _meaningful((entry['changes'] as List? ?? const []).cast());
  final picklist = entry['picklist'] as Json?;
  final parts = <String>[];
  if (picklist != null) {
    final added = (picklist['added'] as List).length;
    final removed = (picklist['removed'] as List).length;
    final moved = (picklist['moved'] as List).length;
    if (added > 0) parts.add('added ${_count(added, 'team')}');
    if (removed > 0) parts.add('removed ${_count(removed, 'team')}');
    if (moved > 0) parts.add('reordered ${_count(moved, 'team')}');
  }
  for (final change in changes) {
    final field = change['field'] as String;
    if (field == 'teams') continue;
    if (field == 'roles' &&
        change['before'] is List &&
        change['after'] is List) {
      final before = (change['before'] as List).cast<String>().toSet();
      final after = (change['after'] as List).cast<String>().toSet();
      String names(Iterable<String> ids) =>
          ids.map((item) => roleNames[item] ?? 'a role').join(', ');
      if (after.difference(before).isNotEmpty) {
        parts.add('gave ${names(after.difference(before))}');
      }
      if (before.difference(after).isNotEmpty) {
        parts.add('removed ${names(before.difference(after))}');
      }
      continue;
    }
    if (field == 'permissions' &&
        change['before'] is List &&
        change['after'] is List) {
      final before = (change['before'] as List).toSet();
      final after = (change['after'] as List).toSet();
      final added = after.difference(before).length;
      final removed = before.difference(after).length;
      if (added > 0) parts.add('granted ${_count(added, 'permission')}');
      if (removed > 0) parts.add('revoked ${_count(removed, 'permission')}');
      continue;
    }
    parts.add('changed ${_humanize(field).toLowerCase()}');
  }
  if (parts.isEmpty) return null;
  final text = parts.join(', ');
  return '${text[0].toUpperCase()}${text.substring(1)}';
}
