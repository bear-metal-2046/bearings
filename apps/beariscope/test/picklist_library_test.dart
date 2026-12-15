import 'package:beariscope/pages/picklists/picklist_model.dart';
import 'package:beariscope/pages/picklists/picklist_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Picklist _item(
  String id,
  String event,
  DateTime at, {
  String title = 'List',
  PicklistMode mode = PicklistMode.offline,
}) => Picklist(
  id: id,
  eventKey: event,
  title: title,
  emoji: '📋',
  teamKeys: const ['frc2046'],
  createdAt: at,
  updatedAt: at,
  mode: mode,
);

void main() {
  test('loading an old picklist drops repeated teams', () {
    final picklist = Picklist.fromJson({
      'id': 'old',
      'eventKey': 'evt',
      'title': 'Old list',
      'emoji': '📋',
      'teamKeys': ['frc1', 'frc2', 'frc1', 'frc3', 'frc2'],
      'createdAt': DateTime.utc(2026, 1, 1).toIso8601String(),
      'updatedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
    });

    expect(picklist.teamKeys, ['frc1', 'frc2', 'frc3']);
  });

  test('merge shows each picklist once and prefers the shared copy', () {
    final old = DateTime.utc(2026, 1, 1);
    final newer = DateTime.utc(2026, 1, 2);
    final localOnly = _item('local', 'evt', old);
    final duplicateLocal = _item('dup', 'evt', old, title: 'Old copy');
    final duplicateShared = _item(
      'dup',
      'evt',
      newer,
      title: 'Shared copy',
      mode: PicklistMode.multiplayer,
    );
    final otherEvent = _item('other', 'other-event', old);

    final merged = mergePicklistCopies(
      local: [localOnly, duplicateLocal, otherEvent],
      shared: [duplicateShared],
      eventKey: 'evt',
    );

    expect(merged.map((picklist) => picklist.id), ['dup', 'local']);
    expect(merged.first.title, 'Shared copy');
    expect(merged.any((picklist) => picklist.id == 'other'), isFalse);
  });
}
