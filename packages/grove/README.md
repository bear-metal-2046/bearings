# Grove

Pure Dart client for typed Bearings entities shared in `core`. Grove owns queries, mutations, local snapshots, and reconnects; Riverpod observes the client.

## Querying

```dart
final grove = ref.watch(bearingsGroveProvider);
final query = grove.query<GamePackReport>()
    .where(GamePackReportFields.event.equals(EntityRef<CompetitionEvent>(eventKey)));
final reports = ref.watch(groveQueryProvider(query));
```

- `byId(id).one()`, `oneOrNull()`, and `many()` require complete results.
- Use `result()` or `groveQueryProvider(query)` to inspect `items`, `offline`, and `updateRequired` when partial/cached results are acceptable.

## Mutating

```dart
await grove.create(Scout.create('John'));
await grove.update<Scout>(id, (scout) => Scout(uuid: scout.uuid, name: 'John S.'));
await grove.delete<Scout>(id);
```

- `update` sends field-level patches (lists are replaced as a unit). Pass `basedOn` when saving from an older snapshot so unrelated remote edits aren't overwritten.
- Mutations wait for server commit unless the entity opts into offline staging (`stage`), which queues writes locally and reports delivery via `watchSyncStatus()`.

## Defining an entity

Add `grove_generator` as a dev dependency, annotate the model, run `melos run generate`, and register the generated descriptor in the shared registry:

```dart
part 'event_note.g.dart';

@GroveEntity('scouting.event_note', version: 1)
class EventNote {
  const EventNote({required this.id, required this.eventKey, required this.text});

  final String id;
  final String eventKey;
  final String text;
}
```

Use `idField` when the ID field isn't named `id`, and static `groveMigrations` / `groveFieldVersions` maps for schema evolution.

For testing, use `MemoryGroveTransport` and `MemoryGroveCache`. See [Honeycomb](../../backend/honeycomb/README.md) for backend setup.
