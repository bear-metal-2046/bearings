# App icon sources

Run `melos run icons` from the repository root after changing an icon, review the
results visually, and commit the generated files. The generator uses Flutter's
bundled headless renderer through `flutter_svg`; no external graphics tools are
required. The Flutter runner is used only to provide rendering, not as a CI check.
You can also run `flutter test --no-pub tool/generate_icons.dart` directly.

Each app has a directory under `tool/app_icons` matching its project name under
`apps`. The generator discovers these directories and writes icons only for
platforms present in the app project.

The SVG masters are the source of truth for artwork:

- `<app>/foreground.svg`: the combined artwork for Android and raster icons.
- `common/desktop_background.svg`: the rounded white background for regular
  raster icons. Web maskable icons use an opaque white square with inset artwork.
- `<app>/*-Top.svg` and `<app>/*-Bottom.svg`: the face and sidewalls of the
  same 3D symbol, ordered front to back in Icon Composer.

Android artwork must use a `0 0 1024 1024` view box and filled paths. Individual
path translations and even-odd fills are supported. In the combined SVG,
draw the sidewalls first with `id="Bottom"` so Android themed icons render them
at 65% opacity, then draw the face with `id="Top"`. Convert shapes and strokes
to paths before exporting. Unsupported elements and paint effects produce an error.

Each app's `AppIcon.icon` bundle holds its Apple Icon Composer settings.
Light uses layer-colored shadows. Dark and Mono use neutral shadows. Mono
uses `#F2F2F2` faces and `#999999` sidewalls at 65% group opacity.
Edit these source bundles in Icon Composer. Each image name in `icon.json` maps
to a master SVG with the same filename in the app's source directory, falling
back to `common`. The generator refreshes the bundle's `Assets` from those
masters and copies the complete icon into the iOS and macOS projects.

To add an app, create its source directory and `foreground.svg`. For Apple
platforms, also add an `AppIcon.icon/icon.json` and its referenced SVG masters.
Register `AppIcon` in the new Xcode projects as usual; the generator only manages
assets. Android launchers use `@mipmap/launcher_icon`. Linux runners load the
installed `icons/icon.png` beside the executable.

When Beariscope's primary icon changes, export the 1024 px Default and Dark
renders to `apps/beariscope/assets/icon/ios_previews/default_{light,dark}.png`.

Alternate icons and their settings preview images are maintained separately and
are outside this generator's scope.
