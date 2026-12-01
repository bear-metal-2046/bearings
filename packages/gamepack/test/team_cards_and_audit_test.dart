import 'dart:convert';
import 'dart:io';

import 'package:gamepack/gamepack.dart';
import 'package:test/test.dart';

import '../tool/build_rebuilt_pack.dart';

const _event = '2028demo';

void main() {
  test('example_rebuilt_gamepack.json matches build_rebuilt_pack output', () {
    final matchLayout = jsonDecode(
      File('tool/fixtures/match_layout.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final pitLayout = jsonDecode(
      File('tool/fixtures/pit_layout.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final generated = buildRebuiltPack(matchLayout, pitLayout).toJson();
    final fixture = jsonDecode(
      File('test/fixtures/example_rebuilt_gamepack.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(fixture, generated);
    expect(GamePackDefinition.fromJson(fixture).toJson(), fixture);
  });

  test(
    'auto-rollups do not dilute percentages across unplayed scheduled matches',
    () {
      final flagRef = gamePackFieldRef('breakdown');
      final yesPctRef = gamePackRollupRef(
        'breakdown',
        GamePackRollup.yesPercent,
      );
      final pack = GamePackDefinition.typed(
        name: 'Rollup test',
        fields: const [
          GamePackField('stopped', 'Stopped', type: GamePackType.boolean),
        ],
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
                        field: 'stopped',
                        type: GamePackControlType.toggle,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
        calculations: [
          GamePackCalculation.recipe(
            id: 'breakdown',
            label: 'Breakdown',
            operation: GamePackRecipe.any,
            grain: GamePackGrain.teamMatch,
            inputs: {'value': gamePackFieldRef('match.stopped')},
            missingAsZero: true,
          ),
          GamePackCalculation.recipe(
            id: 'breakdown_pct',
            label: 'Breakdown %',
            operation: GamePackRecipe.add,
            grain: GamePackGrain.team,
            inputs: {'value': yesPctRef},
            missingAsZero: true,
          ),
        ],
        outputs: GamePackOutputs(
          sorts: [
            GamePackTeamSort(
              id: 'bd',
              label: 'Breakdown %',
              output: flagRef.graph == gamePackFieldNamespace
                  ? yesPctRef
                  : flagRef,
            ),
          ],
        ),
      );

      final session = GamePackAnalysisSession(
        analysis: pack.analysis,
        event: _event,
        schedule: {
          for (var i = 1; i <= 10; i++)
            '${_event}_qm$i': GamePackValue.of({
              'comp_level': 'qm',
              'match_number': i,
              'alliances': {
                'red': {
                  'team_keys': ['frc2046', 'frc2', 'frc3'],
                },
                'blue': {
                  'team_keys': ['frc4', 'frc5', 'frc6'],
                },
              },
            }),
        },
        sources: {
          'observations': GamePackValue.list([
            GamePackValue.of({
              'id': 'r1',
              'event': _event,
              'match': '${_event}_qm1',
              'team': 'frc2046',
              'form': 'match',
              'kind': 'match',
              'alliance': 'red',
              'station': 0,
              'captured_at': 1,
              'answers': {'stopped': true},
            }),
            GamePackValue.of({
              'id': 'r2',
              'event': _event,
              'match': '${_event}_qm2',
              'team': 'frc2046',
              'form': 'match',
              'kind': 'match',
              'alliance': 'red',
              'station': 0,
              'captured_at': 2,
              'answers': {'stopped': false},
            }),
          ]),
        },
      );

      expect(
        session
            .evaluate(
              yesPctRef,
              scope: const GamePackScope(event: _event, team: 'frc2046'),
            )
            .result
            .data,
        50,
      );
    },
  );

  test('scaleMinDeviation, scaleMaxScalar, compareThresholdOverride, and scoutNames work generically', () {
    final pack = GamePackDefinition.typed(
      name: 'Audit & Export',
      fields: const [
        GamePackField('pieces', 'Pieces', type: GamePackType.integer),
      ],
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
                      field: 'pieces',
                      type: GamePackControlType.stepper,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
      tbaFields: [
        GamePackTbaField(
          id: 'official_pieces',
          label: 'Official Pieces',
          grain: GamePackGrain.allianceMatch,
          type: GamePackType.number,
          paths: ['score_breakdown.{alliance}.pieces'],
        ),
      ],
      calculations: [
        GamePackCalculation.recipe(
          id: 'scaled_pieces',
          label: 'Scaled Pieces',
          operation: GamePackRecipe.scale,
          grain: GamePackGrain.teamMatch,
          inputs: {
            'scouted': gamePackFieldRef('match.pieces'),
            'official': gamePackFieldRef('official_pieces'),
          },
        ),
        GamePackCalculation.recipe(
          id: 'discrepancies',
          label: 'Discrepancies',
          operation: GamePackRecipe.compare,
          grain: GamePackGrain.event,
          inputs: {
            'scouted': gamePackFieldRef('match.pieces'),
            'official': gamePackFieldRef('official_pieces'),
          },
          threshold: 0.4,
          minimumReports: 1,
          qualificationsOnly: true,
          flaggedOnly: true,
        ),
      ],
      outputs: GamePackOutputs(
        layouts: [
          GamePackTeamCardLayout(
            kind: GamePackTeamCardKind.compact,
            sections: [
              GamePackCardSection(
                id: 'main',
                blocks: [
                  GamePackCardBlock(
                    id: 'stats',
                    kind: GamePackCardBlockKind.metrics,
                    metrics: [
                      GamePackCardMetric(
                        label: 'Scaled',
                        output: gamePackRollupRef(
                          'scaled_pieces',
                          GamePackRollup.average,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
        sheets: [
          GamePackWorksheet(
            id: 'reports',
            name: 'Reports',
            rows: GamePackSheetRows.reports,
            form: 'match',
            columns: const [
              GamePackWorksheetColumn(
                id: 'match',
                heading: 'Match',
                info: GamePackColumnInfo.match,
              ),
              GamePackWorksheetColumn(
                id: 'scout',
                heading: 'Scout',
                info: GamePackColumnInfo.scout,
              ),
            ],
          ),
        ],
      ),
    );

    expect(pack.analysis.scaleCalculations.map((c) => c.calculationId), [
      'scaled_pieces',
    ]);
    expect(pack.analysis.compareCalculations.map((c) => c.calculationId), [
      'discrepancies',
    ]);

    final sources = {
      'observations': GamePackValue.list([
        GamePackValue.of({
          'id': 'r1',
          'event': _event,
          'match': '${_event}_qm1',
          'team': 'frc2046',
          'form': 'match',
          'kind': 'match',
          'alliance': 'red',
          'station': 0,
          'scout': 'scout_uuid_1',
          'captured_at': 1,
          'answers': {'pieces': 10},
        }),
      ]),
      'tba': GamePackValue.list([
        GamePackValue.of({
          'event': _event,
          'match': '${_event}_qm1',
          'payload': {
            'comp_level': 'qm',
            'match_number': 1,
            'alliances': {
              'red': {
                'team_keys': ['frc2046'],
              },
              'blue': {
                'team_keys': ['frc1'],
              },
            },
            'score_breakdown': {
              'red': {'pieces': 100},
            },
          },
        }),
      ]),
    };

    // Capped at maxScalar: 2.0 -> 10 * 2.0 = 20
    final cappedSession = GamePackAnalysisSession(
      analysis: pack.analysis,
      event: _event,
      sources: sources,
      scaleMaxScalar: 2.0,
      compareThresholdOverride: 0.1,
      compareIncludeUnflagged: true,
    );
    const scope = GamePackScope(
      event: _event,
      match: '${_event}_qm1',
      team: 'frc2046',
      alliance: 'red',
    );
    expect(
      cappedSession
          .evaluate(gamePackFieldRef('scaled_pieces'), scope: scope)
          .result
          .data,
      20,
    );
    expect(cappedSession.scaleInfo('scaled_pieces', scope)?.scaled, isTrue);
    expect(cappedSession.scaleInfo('scaled_pieces', scope)?.factor, 2.0);

    // Deadband minDeviation: 10.0 ignores 100/10 = 10x? No, 100/10 - 1 = 9.0,
    // test with threshold > 9.0 to verify deadband skips scaling.
    final deadbandSession = GamePackAnalysisSession(
      analysis: pack.analysis,
      event: _event,
      sources: sources,
      scaleMinDeviation: 10.0,
    );
    expect(
      deadbandSession
          .evaluate(gamePackFieldRef('scaled_pieces'), scope: scope)
          .result
          .data,
      10,
    );
    expect(deadbandSession.scaleInfo('scaled_pieces', scope)?.scaled, isFalse);

    // Scout name resolution and human-readable match label on reports sheet.
    final rows = pack.outputs.sheets.single
        .values(
          cappedSession,
          includeScout: true,
          scoutNames: {'scout_uuid_1': 'Alice'},
        )
        .map((r) => r.map((c) => c.plainValue).toList())
        .toList();
    expect(rows, [
      ['1', 'Alice'],
    ]);
  });

  test('form validation caps scalar text, freezes list defaults, and handles visibility cycles', () {
    final pack = GamePackDefinition.typed(
      name: 'Validation',
      fields: [
        GamePackField(
          'note',
          'Note',
          type: GamePackType.text,
          isRequired: true,
        ),
        GamePackField(
          'choices',
          'Choices',
          type: const GamePackType.list(GamePackType.text),
          choices: const ['a', 'b'],
          defaultValue: List<Object?>.unmodifiable(['a']),
        ),
      ],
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
                      field: 'note',
                      type: GamePackControlType.text,
                    ),
                    GamePackControl(
                      field: 'choices',
                      type: GamePackControlType.multiChoice,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );

    final roundTripped = GamePackDefinition.fromJson(pack.toJson());
    expect(roundTripped.fieldById['choices']!.defaultValue, isA<List>());
    expect(
      () => (roundTripped.fieldById['choices']!.defaultValue as List).add('b'),
      throwsUnsupportedError,
    );
    expect(() => pack.validateAnswers({'note': '   '}), throwsFormatException);
    expect(
      () => pack.validateAnswers({'note': 'x' * 4001}),
      throwsFormatException,
    );

    // Unvalidated draft form with cyclic visibility must not StackOverflow.
    final cyclic = GamePackForm(
      id: 'draft',
      label: 'Draft',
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
                  field: 'a',
                  type: GamePackControlType.toggle,
                  visibleWhen: GamePackVisibility('b', true),
                ),
                GamePackControl(
                  field: 'b',
                  type: GamePackControlType.toggle,
                  visibleWhen: GamePackVisibility('a', true),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    expect(cyclic.visibleFields({'a': true, 'b': true}), isEmpty);
  });
}
