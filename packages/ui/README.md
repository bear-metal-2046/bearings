# ui

Shared Flutter widgets for the apps.

Keep cross-app visual components here so we don't duplicate UI code.

Use `BearingsIcons` anywhere Flutter accepts an `IconData`. The icon font uses
the surrounding `IconTheme` by default. Pass a color from `BearingsAppColors`
when an icon should use an app's brand color.

```dart
import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart';

const appIcon = Icon(BearingsIcons.beariscope, color: BearingsAppColors.beariscope);
const serviceIcon = Icon(BearingsIcons.nexus);
```

The font's source artwork is the 24 × 24 frames in the Bearings App Icons Figma
file. When updating the font, keep existing glyph code points so their Dart
constants still refer to the same icons.
