# Beariscribe

Beariscribe aims to make robot logs easy for Programming to find and open in AdvantageScope without manually copying files after each run.

## Status

This branch contains the desktop Flutter app scaffold. The uploader, sync service, and log browser are not implemented here.

## What’s planned

The planned setup pairs a desktop app with a headless Linux uploader. The uploader collects new logs; the desktop app browses or syncs them and opens them in AdvantageScope. Collection at competitions and log retention are still open decisions.

## Run the scaffold

From the Bearings repo root, with the project's Flutter SDK installed:

```sh
flutter pub get
cd apps/beariscribe
flutter devices
flutter run -d <device-id>
```

Replace `<device-id>` with a device listed by Flutter for one of this scaffold’s configured platforms. Running it opens the placeholder app, not the planned features above.
