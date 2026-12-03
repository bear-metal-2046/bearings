# Bear Parts

Bear Parts helps Design, Fabrication, and Hardware track parts from an approved design through manufacturing, quality control, and assembly. It’s intended to replace separate fabrication and print priority sheets.

## Status

This branch contains the Flutter app scaffold only. There’s no parts database, Perforce integration, or shop-floor workflow here yet.

## What’s planned

Keep a design separate from its manufacturing jobs, and pin each job to the exact approved Perforce revision. Planned ways to use the app include mobile, web, and a shared shop display.

## Run the scaffold

From the Bearings repo root, with the project's Flutter SDK installed:

```sh
flutter pub get
cd apps/bear_parts
flutter devices
flutter run -d <device-id>
```

Replace `<device-id>` with a device listed by Flutter for one of this scaffold’s configured platforms. Running it opens the placeholder app, not the planned features above.
