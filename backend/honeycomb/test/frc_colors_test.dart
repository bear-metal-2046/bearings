import 'dart:convert';

import 'package:core/core.dart';
import 'package:honeycomb/honeycomb.dart';
import 'package:honeycomb/src/tba_importer.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  test('FrcColorsClient batches, parses, and caches team colors', () async {
    final requests = <List<String>>[];
    final client = FrcColorsClient(
      batchSize: 2,
      client: MockClient((request) async {
        expect(request.url.host, 'api.frc-colors.com');
        expect(request.url.path, '/v1/team');
        final teams = request.url.queryParametersAll['team'] ?? const [];
        requests.add(teams);
        return http.Response(
          jsonEncode({
            'teams': {
              if (teams.contains('2046'))
                '2046': {
                  'teamNumber': 2046,
                  'colors': {
                    'primaryHex': '#161c21',
                    'secondaryHex': '#fff120',
                    'verified': true,
                  },
                },
              if (teams.contains('254'))
                '254': {
                  'teamNumber': 254,
                  'colors': {'primaryHex': '0070ff', 'verified': false},
                },
              if (teams.contains('9999'))
                '9999': {'teamNumber': 9999, 'colors': null},
            },
          }),
          200,
        );
      }),
    );
    addTearDown(client.close);

    final first = await client.fetchTeams([2046, 254, 9999, 2046]);
    expect(requests, [
      ['2046', '254'],
      ['9999'],
    ]);
    expect(first[2046]?.primaryHex, '#161c21');
    expect(first[2046]?.secondaryHex, '#fff120');
    expect(first[2046]?.verified, isTrue);
    expect(first[254]?.primaryHex, '#0070ff');
    expect(first[254]?.secondaryHex, isNull);
    expect(first.containsKey(9999), isFalse);

    // Second call is served from cache (including the 9999 miss).
    final second = await client.fetchTeams([2046, 9999]);
    expect(requests.length, 2);
    expect(second[2046]?.primaryHex, '#161c21');
  });

  test('FrcColorsClient degrades gracefully on upstream errors', () async {
    final client = FrcColorsClient(
      client: MockClient((_) async => http.Response('unavailable', 503)),
    );
    addTearDown(client.close);

    expect(await client.fetchTeams([2046]), isEmpty);
  });

  test(
    'TbaImporter attaches FRC colors to CompetitionTeam and EventTeam',
    () async {
      final store = EntityStore(
        sqlite3.openInMemory(),
        bearingsEntityRegistry(),
      );
      addTearDown(store.close);

      final colorsClient = FrcColorsClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'teams': {
                '2046': {
                  'teamNumber': 2046,
                  'colors': {
                    'primaryHex': '#161c21',
                    'secondaryHex': '#fff120',
                    'verified': true,
                  },
                },
              },
            }),
            200,
          ),
        ),
      );
      addTearDown(colorsClient.close);

      final importer = TbaImporter(
        store: store,
        apiKey: 'test-key',
        frcColors: colorsClient,
        now: () => DateTime.utc(2026, 3, 12),
        client: MockClient(
          (request) async => switch (request.url.path) {
            '/api/v3/status' => http.Response(
              '{"max_season":2026,"max_team_page":0}',
              200,
            ),
            '/api/v3/events/2026' => http.Response(
              '[{"key":"2026wabon"}]',
              200,
            ),
            '/api/v3/event/2026wabon/teams' => http.Response(
              jsonEncode([
                {
                  'key': 'frc2046',
                  'team_number': 2046,
                  'nickname': 'Bear Metal',
                },
              ]),
              200,
            ),
            _ => http.Response('', 404),
          },
        ),
      );
      addTearDown(importer.close);

      for (var i = 0; i < 30; i++) {
        if (!await importer.syncNext()) break;
        if (store.get(eventTeamEntity.type, '2026wabon:frc2046') != null) break;
      }

      final teamRecord = store.get(competitionTeamEntity.type, 'frc2046');
      expect(teamRecord, isNotNull);
      final team = competitionTeamEntity.read(teamRecord!);
      expect(team.colors?.primaryHex, '#161c21');
      expect(team.colors?.secondaryHex, '#fff120');

      final eventTeamRecord = store.get(
        eventTeamEntity.type,
        '2026wabon:frc2046',
      );
      expect(eventTeamRecord, isNotNull);
      final eventTeam = eventTeamEntity.read(eventTeamRecord!);
      expect(eventTeam.profile.colors?.secondaryHex, '#fff120');
    },
  );

  test(
    'CompetitionSources enriches historical event teams with colors',
    () async {
      final store = EntityStore(
        sqlite3.openInMemory(),
        bearingsEntityRegistry(),
      );
      addTearDown(store.close);

      final colorsClient = FrcColorsClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'teams': {
                '2046': {
                  'teamNumber': 2046,
                  'colors': {
                    'primaryHex': '#161c21',
                    'secondaryHex': '#fff120',
                    'verified': true,
                  },
                },
              },
            }),
            200,
          ),
        ),
      );
      addTearDown(colorsClient.close);

      final sources = CompetitionSources(
        store: store,
        tbaKey: 'test-key',
        frcColors: colorsClient,
        client: MockClient(
          (request) async => http.Response(
            jsonEncode([
              {'key': 'frc2046', 'team_number': 2046, 'nickname': 'Bear Metal'},
            ]),
            200,
          ),
        ),
      );
      addTearDown(sources.close);

      final result = await sources.load('teams', {'event': '2025wabon'});
      final list = result! as List;
      final first = list.single as Map;
      expect(first['colors'], {
        'primaryHex': '#161c21',
        'secondaryHex': '#fff120',
        'verified': true,
      });
      final parsed = TbaApi.team(Map<String, dynamic>.from(first));
      expect(parsed.colors?.primaryHex, '#161c21');
      expect(parsed.colors?.secondaryHex, '#fff120');
    },
  );
}
