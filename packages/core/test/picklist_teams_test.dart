import 'package:core/core.dart';
import 'package:test/test.dart';

GrovePicklist _picklist(
  DateTime at, {
  Map<String, String> changes = const {},
}) => GrovePicklist(
  id: 'picklist',
  eventKey: '2026demo',
  title: 'Alliance selection',
  emoji: '📋',
  createdAt: at,
  updatedAt: at,
  teamChanges: changes,
);

void main() {
  test('team list stays unique through a long editing session', () {
    final at = DateTime.utc(2026, 3, 1);
    var picklist = _picklist(at);
    for (var edit = 0; edit < 40; edit++) {
      picklist = picklist.replaceTeams([
        'frc1',
        'frc2',
        'frc3',
        'frc1',
        'frc2',
      ], at: at);
      expect(
        picklist.teamKeys,
        hasLength(picklist.teamKeys.toSet().length),
        reason: 'edit $edit added a duplicate team',
      );
      picklist = picklist.replaceTeams(['frc3', 'frc1', 'frc2'], at: at);
      expect(picklist.teamKeys, ['frc3', 'frc1', 'frc2']);
    }
  });

  test('two devices adding the same team show it once', () {
    final at = DateTime.utc(2026, 3, 1);
    final base = _picklist(at).replaceTeams(['frc1'], at: at);
    final laptop = base.replaceTeams(['frc1', 'frc2'], at: at);
    final tablet = base.replaceTeams(['frc1', 'frc2'], at: at);

    final merged = _picklist(
      at,
      changes: {...laptop.teamChanges, ...tablet.teamChanges},
    );

    expect(merged.teamKeys, ['frc1', 'frc2']);
  });

  test('two devices editing at once keep one copy of each team', () {
    final at = DateTime.utc(2026, 3, 1);
    final base = _picklist(at).replaceTeams(['frc1', 'frc2'], at: at);
    final laptop = base.replaceTeams(['frc1', 'frc2', 'frc3'], at: at);
    final tablet = base.replaceTeams(['frc2', 'frc1', 'frc4'], at: at);

    final merged = _picklist(
      at,
      changes: {...laptop.teamChanges, ...tablet.teamChanges},
    );

    expect(merged.teamKeys, hasLength(merged.teamKeys.toSet().length));
    expect(merged.teamKeys.toSet(), {'frc1', 'frc2', 'frc3', 'frc4'});
  });
}
