import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

ThemeData createBearingsTheme(ColorScheme colorScheme) {
  final brightness = colorScheme.brightness;

  final baseTheme = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: colorScheme,
    splashFactory: NoSplash.splashFactory,
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.chevronLeft),
      closeButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.x),
      drawerButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.menu),
      endDrawerButtonIconBuilder: (BuildContext context) =>
          const Icon(LucideIcons.ellipsisVertical),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(iconSize: 20),
    ),
    iconTheme: IconThemeData(
      weight: 600,
      size: 22,
      color: colorScheme.onSurface,
    ),
    textTheme: _outfitTextTheme(
      ThemeData(brightness: brightness, colorScheme: colorScheme).textTheme,
    ),
  );

  return baseTheme.copyWith(
    appBarTheme: baseTheme.appBarTheme.copyWith(
      centerTitle: false,
      actionsPadding: const EdgeInsets.symmetric(horizontal: 8),
      scrolledUnderElevation: 1,
    ),
  );
}

// TEMP STUFF UNTIL GOOGLE_FONTS UPDATES TO BE COMPATIBLE WITH MATERIAL_UI
TextTheme _outfitTextTheme(TextTheme textTheme) {
  return TextTheme(
    displayLarge: GoogleFonts.outfit(textStyle: textTheme.displayLarge),
    displayMedium: GoogleFonts.outfit(textStyle: textTheme.displayMedium),
    displaySmall: GoogleFonts.outfit(textStyle: textTheme.displaySmall),
    headlineLarge: GoogleFonts.outfit(textStyle: textTheme.headlineLarge),
    headlineMedium: GoogleFonts.outfit(textStyle: textTheme.headlineMedium),
    headlineSmall: GoogleFonts.outfit(textStyle: textTheme.headlineSmall),
    titleLarge: GoogleFonts.outfit(textStyle: textTheme.titleLarge),
    titleMedium: GoogleFonts.outfit(textStyle: textTheme.titleMedium),
    titleSmall: GoogleFonts.outfit(textStyle: textTheme.titleSmall),
    bodyLarge: GoogleFonts.outfit(textStyle: textTheme.bodyLarge),
    bodyMedium: GoogleFonts.outfit(textStyle: textTheme.bodyMedium),
    bodySmall: GoogleFonts.outfit(textStyle: textTheme.bodySmall),
    labelLarge: GoogleFonts.outfit(textStyle: textTheme.labelLarge),
    labelMedium: GoogleFonts.outfit(textStyle: textTheme.labelMedium),
    labelSmall: GoogleFonts.outfit(textStyle: textTheme.labelSmall),
  );
}
