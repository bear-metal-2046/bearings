import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:test/test.dart';

void main() {
  test('GamePack memoizes definition lazily and throws only on access', () {
    final bad = GamePack(id: 'bad', document: 'invalid');
    expect(bad.name, 'Unnamed GamePack');
    expect(() => bad.definition, throwsFormatException);

    final def = GamePackDefinition.typed(
      name: 'Valid Pack',
      fields: const [GamePackField('pts', 'Points')],
      forms: [
        GamePackForm(
          id: 'match',
          label: 'Match',
          kind: GamePackFormKind.match,
          pages: [
            GamePackFormPage.scrolling(
              id: 'p1',
              label: 'P1',
              sections: [
                GamePackSection.controls(
                  id: 's1',
                  label: 'S1',
                  controls: const [
                    GamePackControl(
                      field: 'pts',
                      type: GamePackControlType.number,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    final pack = GamePack(id: 'good', document: def.toJson());
    expect(identical(pack.definition, pack.definition), isTrue);
  });

  test('activeGamePackReports skips retracted and superseded reports', () {
    final now = DateTime.utc(2026);
    final r1 = GamePackReport(
      id: 'r1',
      event: const EntityRef('2026demo'),
      gamePack: const EntityRef('pack1'),
      capturedAt: now,
      answers: const {'pts': 1},
    );
    final r2 = GamePackReport(
      id: 'r2',
      event: const EntityRef('2026demo'),
      gamePack: const EntityRef('pack1'),
      capturedAt: now.add(const Duration(seconds: 1)),
      answers: const {'pts': 2},
      supersedes: const EntityRef('r1'),
      reason: 'Fixed',
    );
    final r3 = GamePackReport(
      id: 'r3',
      event: const EntityRef('2026demo'),
      gamePack: const EntityRef('pack1'),
      capturedAt: now.add(const Duration(seconds: 2)),
      answers: const {},
      supersedes: const EntityRef('r2'),
      retracted: true,
      reason: 'Duplicate',
    );
    expect(activeGamePackReports([r1, r2]).map((r) => r.id), ['r2']);
    expect(activeGamePackReports([r1, r2, r3]), isEmpty);
  });

  test('parseNexusMatchLabel handles qualifiers and playoffs', () {
    final parsed = parseNexusMatchLabel('Qualification 12')!;
    expect(parsed.compLevel, 'qm');
    expect(parsed.matchNumber, 12);
    expect(matchKeyForNexusRef('2026demo', parsed), '2026demo_qm12');
  });
}
