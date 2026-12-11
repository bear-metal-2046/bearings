# Bearings

### FRC scouting, strategy, and autonomous planning

Bearings is Team 2046's suite of apps that makes our day-to-day team operations easier. Everything is written in Dart and lives in one monorepo so we can share code across apps and the backend.

---

## Apps

### [Beariscope](apps/beariscope)

Our competition strategy app that compiles data into easy to read statistics.

### [Bearimetric](apps/bearimetric)

Our competition scouting app that runs on team-issued tablets.

### [Bearpath](apps/bearpath)

Our desktop app for drawing paths and building autonomous routines for FRC robots.

### [Honeycomb](backend/honeycomb)

Our backend (also in Dart!). It keeps scouting data synced over WebSockets, stores everything in SQLite, and pulls in match data from TBA and Nexus.

### Shared packages

- [`core`](packages/core) - Models and utilities shared by everything, no Flutter allowed.
- [`gamepack`](packages/gamepack) - Everything that powers season-specific scouting forms, calculations, and outputs.
- [`grove`](packages/grove) - Our offline-friendly sync and query layer between the apps and Honeycomb.
- [`grove_generator`](packages/grove_generator) - Codegen for Grove models so we don't have to write boilerplate by hand.
- [`services`](packages/services) - Auth0, Grove setup, permissions, secure storage, and other Flutter services.
- [`ui`](packages/ui) - Reusable Flutter widgets that drive both apps.

---

## Getting started

First, make sure you're on the latest Flutter:

```shell
flutter upgrade
```
We use [Melos](https://melos.invertase.dev/) to make managing the monorepo a tad bit easier. To set it up, you'll need to install the global package, then bootstrap to get set up:

```shell
dart pub global activate melos
melos bootstrap
```

Day-to-day commands are through Melos:

- `melos run format` / `melos run format:check` – format code (or check without editing)
- `melos run analyze` – run static analysis across every package
- `melos run generate` – run `build_runner` where codegen is used
- `melos run test` – run all Dart and Flutter tests
- `melos run ci` – run the same stuff CI uses to check PRs

---

## Commit messages

We use [Conventional Commits](https://www.conventionalcommits.org/) so changelogs and release notes generate themselves:

```text
<type>(<scope>): <description>
```
Keep it lowercase, with the scope in parentheses and a colon + space before the description.

- **Types:** `feat`, `fix`, and `chore` (repo busywork). Add `!` after the type for a breaking change.
- **Scopes:** `beariscope`, `bearimetric`, `honeycomb`, `core`, `gamepack`, `grove`, `grove_generator`, `services`, `ui`, `repo`, `workspace`, `ci`, `release`, `deps`, `docs`.

Examples:

- `feat(beariscope): add pit map refresh`
- `fix(services): retry secure storage read`
- `chore!(ci): add a 1% chance to delete pull requests when tests fail`
