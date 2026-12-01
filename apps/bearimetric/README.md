# Bearimetric

Bearimetric is Bear Metal's FRC scouting app.

## Working on Bearimetric

From the monorepo root:

1. Run `dart pub get`
2. Run `melos run generate` if generated files are stale
3. Start the app with `cd apps/bearimetric && flutter run` or by using melos's IntelliJ run configs

## Tablet data recovery

Fleet exports (`bearimetric_fleet.py`) include `bearimetric_matches.hive` (working drafts and completed forms) and `grove_v2.hive` (Grove delivery state). Export both when recovering a tablet.
