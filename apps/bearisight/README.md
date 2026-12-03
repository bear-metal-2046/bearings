# Bearisight

Bearisight is a computer-vision project for reconstructing autonomous robot paths from FRC match video. Strategy can use the results to compare routines, and Programming can use them to review robot movement.

## Status

This branch contains the Flutter app scaffold only. Video ingestion, calibration, path reconstruction, and export are not wired into it. The app’s target platforms are still to be decided.

## What’s planned

Validate tracking accuracy on real match footage and decide how to store paths and heatmaps by match and team. The plan is to surface results in Beariscope; how they’ll appear in the path editor is still open.

## Run the scaffold

From the Bearings repo root, with the project's Flutter SDK installed:

```sh
flutter pub get
cd apps/bearisight
flutter devices
flutter run -d <device-id>
```

Replace `<device-id>` with a device listed by Flutter for one of this scaffold’s configured platforms. Running it opens the placeholder app, not the planned features above.
