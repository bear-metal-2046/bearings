import 'dart:io';

import 'package:core/core.dart';
import 'package:dart_frog/dart_frog.dart';
import 'package:grove/grove.dart';
import 'package:honeycomb/honeycomb.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  test(
    'stores library GamePacks, fixtures, assignments, and reports over Grove',
    () async {
      final registry = bearingsEntityRegistry();
      final store = EntityStore(sqlite3.openInMemory(), registry);
      addTearDown(store.close);
      const event = CompetitionEvent(
        id: '2026pilot',
        season: 2026,
        name: 'Pilot Event',
        code: 'pilot',
        location: CompetitionLocation(),
      );
      const match = CompetitionMatch(
        id: '2026pilot_qm1',
        season: 2026,
        event: EntityRef('2026pilot'),
        level: 'qm',
        setNumber: 1,
        matchNumber: 1,
        practice: false,
        red: CompetitionAlliance(
          teams: [EntityRef('frc2046')],
          gameBreakdown: {
            'hubScore': {'autoCount': 20},
          },
        ),
      );
      EntityRecord record<T>(T entity) {
        final descriptor = registry.descriptor<T>();
        final data = descriptor.encode(entity);
        return EntityRecord(
          type: descriptor.type,
          id: data['id'] as String,
          version: descriptor.version,
          data: data,
        );
      }

      store.replaceExternalDataset('pilot', [
        record(event),
        record(
          const CompetitionEvent(
            id: '2025demo',
            season: 2025,
            name: 'Practice schedule',
            code: 'demo',
            location: CompetitionLocation(),
          ),
        ),
        record(match),
        record(
          const CompetitionTeam(
            id: 'frc2046',
            number: 2046,
            location: CompetitionLocation(),
          ),
        ),
      ], checkpoint: () {});
      final service = EntityService(
        store: store,
        bootstrapSubject: 'publisher',
        authenticate: (token) async => AuthenticatedActor(
          token,
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        ),
      );
      final server = await serve(
        service.handler,
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));

      Grove connect(Future<String> Function() token, {GroveCache? cache}) {
        final grove = Grove(
          registry: registry,
          cache: cache,
          transport: WebSocketGroveTransport(
            uri: Uri.parse('ws://127.0.0.1:${server.port}'),
            accessToken: token,
            reconnectDelay: const Duration(seconds: 30),
            requestTimeout: const Duration(seconds: 3),
          ),
        );
        addTearDown(grove.close);
        return grove;
      }

      final publisher = connect(() async => 'publisher');
      final cache = MemoryGroveCache();
      final onlineTablet = connect(() async => 'tablet', cache: cache);
      await onlineTablet.query<GroveAccess>().byId('tablet').one();
      await publisher.create(
        GroveRole(
          id: 'collector',
          name: 'Collector',
          permissions: [
            gamePackReadPermission,
            gamePackSubmitPermission,
            competitionReadPermission,
          ],
        ),
      );
      await publisher.update<GroveUser>(
        'tablet',
        (user) => user.copyWith(roles: [const EntityRef('collector')]),
      );

      final malformed = GamePack(
        id: 'malformed',
        document: {'name': 'Problem pack', 'unexpected': true},
      );
      await publisher.create(malformed);
      final visibleMalformed = await onlineTablet
          .query<GamePack>()
          .byId('malformed')
          .one();
      expect(visibleMalformed.name, 'Problem pack');
      expect(visibleMalformed.document, containsPair('unexpected', true));
      await publisher.update<GamePack>(
        'malformed',
        (pack) => GamePack(
          id: pack.id,
          document: {...pack.document as Json, 'name': 'Edited pack'},
        ),
      );
      expect(
        (await publisher.query<GamePack>().byId('malformed').one()).name,
        'Edited pack',
      );

      GamePackDefinition pack(String field, String label) =>
          GamePackDefinition.typed(
            name: 'Scouting test',
            season: 2026,
            fields: [
              GamePackField(field, label),
              const GamePackField(
                'notes',
                'Notes',
                type: GamePackType.text,
              ),
            ],
            forms: [
              GamePackForm(
                id: 'match',
                label: 'Match scouting',
                kind: GamePackFormKind.match,
                pages: [
                  GamePackFormPage.scrolling(
                    id: 'match',
                    label: 'Match',
                    sections: [
                      GamePackSection.controls(
                        id: 'scores',
                        label: 'Scores',
                        controls: [
                          GamePackControl(
                            field: field,
                            type: GamePackControlType.number,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              GamePackForm(
                id: 'notes',
                label: 'Field notes',
                kind: GamePackFormKind.notes,
                pages: [
                  GamePackFormPage.scrolling(
                    id: 'note',
                    label: 'Field note',
                    sections: [
                      GamePackSection.controls(
                        id: 'notes',
                        label: 'Notes',
                        controls: const [
                          GamePackControl(
                            field: 'notes',
                            type: GamePackControlType.multiline,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              GamePackForm(
                id: 'pit',
                label: 'Pit scouting',
                kind: GamePackFormKind.pit,
                pages: [
                  GamePackFormPage.scrolling(
                    id: 'pit',
                    label: 'Pit',
                    sections: [
                      GamePackSection.controls(
                        id: 'pit_notes',
                        label: 'Pit Notes',
                        controls: const [
                          GamePackControl(
                            field: 'notes',
                            type: GamePackControlType.multiline,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
      final definition = pack('count', 'Scouted count');
      final gamePack = GamePack(
        id: 'gamepack-a',
        document: definition.toJson(),
      );
      final alternate = GamePack(
        id: 'alternate',
        document: pack('count', 'Alternate count').toJson(),
      );
      await expectLater(
        onlineTablet.create(gamePack),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
      await publisher.create(gamePack);
      await publisher.create(alternate);
      await publisher.create(
        GamePackFixture(
          id: alternate.id,
          gamePack: EntityRef(alternate.id),
          data: const {'reports': <dynamic>[]},
        ),
      );
      expect(
        (await publisher.query<GamePackFixture>().byId(alternate.id).one())
            .data,
        {'reports': <dynamic>[]},
      );
      await expectLater(
        onlineTablet.query<GamePackFixture>().many(),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
      const practice = EventGamePack(
        id: practiceGamePackKey,
        gamePack: EntityRef('gamepack-a'),
        practiceEvent: EntityRef('2025demo'),
      );
      await publisher.create(practice);
      final tabletPractice = await onlineTablet
          .query<EventGamePack>()
          .byId(practiceGamePackKey)
          .one();
      expect(tabletPractice.practiceEvent?.id, '2025demo');
      expect(tabletPractice.gamePack?.id, gamePack.id);
      await publisher.update<EventGamePack>(
        practiceGamePackKey,
        (_) => const EventGamePack(
          id: practiceGamePackKey,
          gamePack: EntityRef('alternate'),
          practiceEvent: EntityRef('2026pilot'),
        ),
      );
      final swappedPractice = await onlineTablet
          .query<EventGamePack>()
          .byId(practiceGamePackKey)
          .one();
      expect(swappedPractice.practiceEvent?.id, event.id);
      expect(swappedPractice.gamePack?.id, alternate.id);

      await publisher.create(
        const EventGamePack(id: '2026pilot', gamePack: EntityRef('gamepack-a')),
      );
      await expectLater(
        publisher.delete<GamePack>(gamePack.id),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'conflict'),
        ),
      );
      await publisher.update<EventGamePack>(
        event.id,
        (_) => const EventGamePack(
          id: '2026pilot',
          gamePack: EntityRef('alternate'),
        ),
      );
      expect(
        (await publisher.query<EventGamePack>().byId(event.id).one())
            .gamePack!
            .id,
        alternate.id,
      );
      await publisher.update<EventGamePack>(
        event.id,
        (_) => const EventGamePack(id: '2026pilot', gamePack: null),
      );
      final unassigned = await publisher
          .query<EventGamePack>()
          .byId(event.id)
          .one();
      expect(unassigned.gamePack, isNull);
      await publisher.update<EventGamePack>(
        event.id,
        (_) => const EventGamePack(
          id: '2026pilot',
          gamePack: EntityRef('gamepack-a'),
        ),
      );
      await publisher.delete<GamePack>(malformed.id);
      final binding = await onlineTablet
          .query<EventGamePack>()
          .byId(event.id)
          .one();
      await onlineTablet.query<GamePack>().byId(binding.gamePack!.id).one();
      await onlineTablet.query<CompetitionMatch>().byId(match.id).one();
      await onlineTablet.close();

      var connected = false;
      final tablet = connect(() async {
        if (!connected) throw const GroveOffline();
        return 'tablet';
      }, cache: cache);
      final cachedGamePack = await tablet
          .query<GamePack>()
          .byId(gamePack.id)
          .result();
      expect(cachedGamePack.offline, isTrue);
      expect(
        cachedGamePack.items.single.definition.fieldById['count']?.label,
        'Scouted count',
      );
      expect(
        (await tablet.query<CompetitionMatch>().byId(match.id).result())
            .items
            .single
            .id,
        match.id,
      );
      GamePackReport report({
        String id = 'report-a',
        String team = 'frc2046',
        num count = 12,
      }) => GamePackReport(
        id: id,
        event: const EntityRef('2026pilot'),
        match: const EntityRef('2026pilot_qm1'),
        team: EntityRef(team),
        gamePack: const EntityRef('gamepack-a'),
        station: 0,
        capturedAt: DateTime.utc(2026, 3),
        answers: {'count': count},
        author: 'untrusted client value',
      );
      await tablet.stageCreate(report());
      await tablet.stageCreate(report());
      expect(await tablet.pendingMutationCount, 1);
      await expectLater(
        tablet.stageCreate(report(count: 18)),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'conflict'),
        ),
      );

      final results = publisher.query<GamePackReport>().where(
        GamePackReportFields.event.equals(const EntityRef('2026pilot')),
      );
      final delivered = publisher
          .watch(results)
          .firstWhere((value) => value.items.isNotEmpty);
      connected = true;
      await (tablet.transport as WebSocketGroveTransport).connect();
      await tablet.synchronize();
      final accepted = (await delivered.timeout(const Duration(seconds: 3)))
          .items
          .single;
      expect(accepted.author, 'tablet');
      expect(accepted.answers, {'count': 12});

      await expectLater(
        publisher.update<EventGamePack>(
          event.id,
          (_) => const EventGamePack(
            id: '2026pilot',
            gamePack: EntityRef('alternate'),
          ),
        ),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'conflict',
          ),
        ),
      );
      await expectLater(
        publisher.update<EventGamePack>(
          event.id,
          (_) => const EventGamePack(id: '2026pilot', gamePack: null),
        ),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'conflict',
          ),
        ),
      );
      await publisher.update<GamePack>(
        gamePack.id,
        (saved) => GamePack(
          id: saved.id,
          document: {...saved.document as Json, 'name': 'Edited after data'},
        ),
      );
      expect(
        (await publisher.query<GamePack>().byId(gamePack.id).one()).name,
        'Edited after data',
      );
      await expectLater(
        publisher.update<GamePack>(
          gamePack.id,
          (_) => GamePack(
            id: gamePack.id,
            document: pack('other', 'Other').toJson(),
          ),
        ),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'conflict',
          ),
        ),
      );

      // Replaying an acknowledged submission cannot append another report.
      await tablet.stageCreate(report());
      await tablet.synchronize();
      expect(
        store.history(gamePackReportEntity.type, accepted.id),
        hasLength(1),
      );
      await expectLater(
        tablet.create(
          report(id: 'wrong-team', team: 'frc1678'),
          allowOffline: false,
        ),
        throwsA(
          isA<GroveException>().having(
            (e) => e.code,
            'code',
            'invalid_request',
          ),
        ),
      );
      await expectLater(
        publisher.delete<GamePackReport>(accepted.id),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
      expect(await results.many(), hasLength(1));

      GamePackReport revision(
        String id,
        GamePackReport parent, {
        bool retract = false,
      }) => GamePackReport(
        id: id,
        event: parent.event,
        match: parent.match,
        team: parent.team,
        gamePack: parent.gamePack,
        station: parent.station,
        capturedAt: parent.capturedAt,
        form: parent.formId,
        supersedes: EntityRef(parent.id),
        retracted: retract,
        reason: retract ? 'Wrong encounter' : 'Reviewed video',
        answers: retract ? {} : {'count': 14},
      );
      await expectLater(
        tablet.create(
          revision('unprivileged', accepted, retract: true),
          allowOffline: false,
        ),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'forbidden',
          ),
        ),
      );
      await expectLater(
        tablet.query<GamePackReport>().many(),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
      final ownRows = await tablet
          .query<GamePackReport>()
          .where(GamePackReportFields.author.equals('tablet'))
          .many();
      expect(ownRows.single.id, accepted.id);
      final corrected = await tablet.create(
        revision('corrected', accepted),
        allowOffline: false,
      );
      await expectLater(
        publisher.create(revision('stale-correction', accepted)),
        throwsA(
          isA<GroveException>().having(
            (error) => error.code,
            'code',
            'conflict',
          ),
        ),
      );
      expect(activeGamePackReports(await results.many()).single.answers, {
        'count': 14,
      });
      await publisher.create(revision('withdrawn', corrected, retract: true));
      final history = await results.many();
      expect(history, hasLength(3));
      expect(activeGamePackReports(history), isEmpty);
      expect(history.firstWhere((record) => record.id == accepted.id).answers, {
        'count': 12,
      });
      // Retracted reports cannot be superseded.
      await expectLater(
        publisher.create(revision('after-retract', corrected)),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'conflict'),
        ),
      );

      // Deleting an unused GamePack tombstones its fixture and supports retry.
      final disposable = GamePack(
        id: 'disposable',
        document: pack('count', 'Disposable').toJson(),
      );
      await publisher.create(disposable);
      await publisher.create(
        GamePackFixture(
          id: disposable.id,
          gamePack: EntityRef(disposable.id),
          data: const {'reports': <dynamic>[]},
        ),
      );
      await publisher.delete<GamePack>(disposable.id);
      expect(
        await publisher
            .query<GamePackFixture>()
            .byId(disposable.id)
            .oneOrNull(),
        isNull,
      );

      final fixtureAudit =
          await (publisher.transport as WebSocketGroveTransport).audit({
            'entityId': disposable.id,
            'type': gamePackFixtureEntity.type,
          });
      final fixtureEvents = (fixtureAudit['entries'] as List).cast<Json>();
      expect(fixtureEvents.map((event) => event['action']), [
        'delete',
        'create',
      ]);
      expect(fixtureEvents.first['actor'], 'publisher');

      // Pit scouts can supersede another user's pit report without reason.
      final pitInitial = await publisher.create(
        GamePackReport(
          id: 'pit-initial',
          event: const EntityRef('2026pilot'),
          team: const EntityRef('frc2046'),
          gamePack: const EntityRef('gamepack-a'),
          capturedAt: DateTime.utc(2026, 3),
          form: 'pit',
          answers: const {'notes': 'Initial pit visit'},
        ),
      );
      final pitUpdated = await tablet.create(
        GamePackReport(
          id: 'pit-updated',
          event: pitInitial.event,
          team: pitInitial.team,
          gamePack: pitInitial.gamePack,
          capturedAt: DateTime.utc(2026, 3),
          form: 'pit',
          supersedes: EntityRef(pitInitial.id),
          answers: const {'notes': 'Updated drivetrain notes'},
        ),
        allowOffline: false,
      );
      expect(pitUpdated.answers, {'notes': 'Updated drivetrain notes'});
      expect(pitUpdated.reason, 'Pit scouting update');

      // M2M @clients accounts cannot read reports by author.
      await publisher.create(
        GroveUser(
          id: 'device@clients',
          roles: [const EntityRef('collector')],
        ),
        allowOffline: false,
      );
      final device = connect(() async => 'device@clients');
      await expectLater(
        device
            .query<GamePackReport>()
            .where(GamePackReportFields.author.equals('device@clients'))
            .many(),
        throwsA(
          isA<GroveException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );

      GamePackReport teamNote(
        String id, {
        String? matchId,
        String team = 'frc2046',
        int? station,
      }) => GamePackReport(
        id: id,
        event: const EntityRef('2026pilot'),
        match: matchId == null ? null : EntityRef(matchId),
        team: EntityRef(team),
        gamePack: const EntityRef('gamepack-a'),
        station: station,
        capturedAt: DateTime.utc(2026, 3),
        form: 'notes',
        answers: {'notes': id},
      );

      final general = await tablet.create(teamNote('general'));
      final linked = await tablet.create(
        teamNote('at-match', matchId: match.id),
      );
      expect(general.formId, linked.formId);
      expect(general.team?.id, linked.team?.id);
      expect(general.match, isNull);
      expect(linked.match?.id, match.id);
      for (final invalid in [
        teamNote('wrong-match-team', matchId: match.id, team: 'frc1678'),
        teamNote('with-station', matchId: match.id, station: 0),
      ]) {
        await expectLater(
          tablet.create(invalid, allowOffline: false),
          throwsA(
            isA<GroveException>().having(
              (error) => error.code,
              'code',
              'invalid_request',
            ),
          ),
        );
      }
    },
  );
}
