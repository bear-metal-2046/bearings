import 'package:core/core.dart';
import 'package:grove/grove.dart';
import 'package:riverpod/riverpod.dart';

import 'grove_provider.dart';

final eventGamePackBindingProvider = Provider.autoDispose
    .family<AsyncValue<EventGamePack?>, String>((ref, event) {
      final grove = ref.watch(bearingsGroveProvider);
      return ref
          .watch(groveQueryProvider(grove.query<EventGamePack>().byId(event)))
          .whenData(
            (snapshot) => snapshot.requireAvailable().items.singleOrNull,
          );
    });

final gamePackProvider = Provider.autoDispose
    .family<AsyncValue<GamePack>, String>((ref, id) {
      final grove = ref.watch(bearingsGroveProvider);
      return ref
          .watch(groveQueryProvider(grove.query<GamePack>().byId(id)))
          .whenData((snapshot) {
            final gamePack = snapshot.requireAvailable().items.singleOrNull;
            if (gamePack == null) {
              throw const GroveException('not_found', 'GamePack unavailable');
            }
            return gamePack;
          });
    });

final gamePackFixtureProvider = Provider.autoDispose
    .family<AsyncValue<GamePackFixture?>, String>((ref, gamePackId) {
      final grove = ref.watch(bearingsGroveProvider);
      return ref
          .watch(
            groveQueryProvider(grove.query<GamePackFixture>().byId(gamePackId)),
          )
          .whenData(
            (snapshot) => snapshot.requireAvailable().items.singleOrNull,
          );
    });

final eventGamePackProvider = Provider.autoDispose
    .family<AsyncValue<GamePack?>, String>((ref, event) {
      return ref
          .watch(eventGamePackBindingProvider(event))
          .flatMap(
            (binding) => binding?.gamePack == null
                ? const AsyncData(null)
                : ref.watch(gamePackProvider(binding!.gamePack!.id)),
          );
    });

/// Existing installations use the schedule's pack until practice is configured.
final practiceGamePackProvider = Provider.autoDispose
    .family<AsyncValue<GamePack?>, String>((ref, scheduleEvent) {
      return ref
          .watch(eventGamePackBindingProvider(practiceGamePackKey))
          .flatMap(
            (binding) => binding == null
                ? ref.watch(eventGamePackProvider(scheduleEvent))
                : binding.gamePack == null
                ? const AsyncData(null)
                : ref.watch(gamePackProvider(binding.gamePack!.id)),
          );
    });

final eventGamePackHasDataProvider = Provider.autoDispose
    .family<AsyncValue<bool>, String>((ref, event) {
      final grove = ref.watch(bearingsGroveProvider);
      return ref
          .watch(
            groveQueryProvider(
              grove
                  .query<GamePackReport>()
                  .where(GamePackReportFields.event.equals(EntityRef(event)))
                  .limit(1),
            ),
          )
          .whenData((snapshot) => snapshot.requireAvailable().items.isNotEmpty);
    });

final gamePackFormsLockedProvider = Provider.autoDispose
    .family<AsyncValue<bool>, String>((ref, gamePack) {
      final grove = ref.watch(bearingsGroveProvider);
      final direct = ref.watch(
        groveQueryProvider(
          grove
              .query<GamePackReport>()
              .where(GamePackReportFields.gamePack.equals(EntityRef(gamePack)))
              .limit(1),
        ),
      );
      final bindings = ref.watch(
        groveQueryProvider(
          grove.query<EventGamePack>().where(
            EventGamePackFields.gamePack.equals(EntityRef(gamePack)),
          ),
        ),
      );
      return direct.flatMap((directSnapshot) {
        if (directSnapshot.requireAvailable().items.isNotEmpty) {
          return const AsyncData(true);
        }
        return bindings.flatMap((snapshot) {
          final events = snapshot
              .requireAvailable()
              .items
              .map((binding) => binding.id)
              .toSet();
          if (events.isEmpty) return const AsyncData(false);
          for (final event in events) {
            final hasData = ref.watch(eventGamePackHasDataProvider(event));
            if (hasData.hasError) {
              return AsyncError<bool>(hasData.error!, hasData.stackTrace!);
            }
            if (hasData.isLoading && !hasData.hasValue) {
              return const AsyncLoading<bool>();
            }
            if (hasData.value == true) return const AsyncData(true);
          }
          return const AsyncData(false);
        });
      });
    });

final eventTbaRevisionsProvider = Provider.autoDispose
    .family<AsyncValue<QueryResult<TbaMatchRevision>>, String>((ref, event) {
      final grove = ref.watch(bearingsGroveProvider);
      return ref.watch(
        groveQueryProvider(
          grove.query<TbaMatchRevision>().where(
            TbaMatchRevisionFields.event.equals(EntityRef(event)),
          ),
        ),
      );
    });
