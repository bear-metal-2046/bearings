# Bearings Admin Control

Bearings Admin Control gives Exec and Apps leads one place to bring people into Bearings and manage users, roles, and permissions.

## Status

This branch contains the Flutter app scaffold only. It does not manage accounts or change access yet.

## What’s planned

Build the account and role-management workflows against Bearings’ shared identity and authorization system rather than keeping a separate directory.

## Run the scaffold

From the Bearings repo root, with the project's Flutter SDK installed:

```sh
flutter pub get
cd apps/admin_control
flutter devices
flutter run -d <device-id>
```

Replace `<device-id>` with a device listed by Flutter for one of this scaffold’s configured platforms. Running it opens the placeholder app, not the planned features above.
