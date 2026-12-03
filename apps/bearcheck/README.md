# Bearcheck

Bearcheck is a proposed replacement for paper technician checklists. It connects inspection findings to problems that Hardware or the responsible subteam can track and resolve.

## Status

This branch contains the Flutter app scaffold only. Checklists, issue tracking, and inspection history are not implemented.

## What’s planned

The intended flow is to start an inspection, complete sections, flag a problem from the relevant check, and retain the finding and resolution in inspection history. Mobile and web are planned.

## Run the scaffold

From the Bearings repo root, with the project's Flutter SDK installed:

```sh
flutter pub get
cd apps/bearcheck
flutter devices
flutter run -d <device-id>
```

Replace `<device-id>` with a device listed by Flutter for one of this scaffold’s configured platforms. Running it opens the placeholder app, not the planned features above.
