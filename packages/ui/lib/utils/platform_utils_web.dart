import 'package:material_ui/material_ui.dart';

class PlatformUtils {
  static bool isMobile() => false;

  static bool isDesktop() => false;

  static bool isWeb() => true;

  static bool useDesktopUI(dynamic context) {
    try {
      if (context != null && context is BuildContext) {
        return MediaQuery.of(context).size.width >= 600 &&
            MediaQuery.of(context).size.height >= 400;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
