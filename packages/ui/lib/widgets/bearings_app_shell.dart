import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'bearings_capsule_bar.dart';
import 'bearings_capsule_rail.dart';

/// Exposes whether the enclosing [BearingsAppShell] is currently showing the
/// desktop rail layout or the compact bottom dock layout.
class BearingsAppShellScope extends InheritedWidget {
  const BearingsAppShellScope({
    super.key,
    required this.isDesktop,
    required super.child,
  });

  final bool isDesktop;

  static BearingsAppShellScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BearingsAppShellScope>();

  static bool isDesktopOf(BuildContext context) =>
      maybeOf(context)?.isDesktop ?? false;

  @override
  bool updateShouldNotify(BearingsAppShellScope oldWidget) =>
      isDesktop != oldWidget.isDesktop;
}

/// Shared adaptive app shell for Bearings apps.
///
/// - On narrow viewports (`< [breakpoint]`), floats a [BearingsCapsuleBar]
///   dock at the bottom of the screen.
/// - On wide viewports (`>= [breakpoint]`), renders a matching vertical
///   [BearingsCapsuleRail] on the left alongside optional [leading] branding
///   and [railTrailing] actions.
class BearingsAppShell<T extends Object> extends StatelessWidget {
  const BearingsAppShell({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.body,
    this.leading,
    this.railTrailing = const [],
    this.breakpoint = 700.0,
    this.showBottomBar = true,
  }) : assert(destinations.length > 0);

  final List<BearingsCapsuleDestination<T>> destinations;
  final T selected;
  final ValueChanged<T> onSelected;
  final Widget body;

  /// Optional branding widget shown at the top of the desktop rail.
  final Widget? leading;

  /// Optional footer actions shown at the bottom of the desktop rail.
  final List<Widget> railTrailing;

  /// Width threshold at which the shell switches from bottom dock to side rail.
  final double breakpoint;

  /// Whether to display the bottom capsule dock on compact widths (for example,
  /// set to `false` when pushed into a nested detail route).
  final bool showBottomBar;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= breakpoint;

        if (isDesktop) {
          final colors = Theme.of(context).colorScheme;
          return BearingsAppShellScope(
            isDesktop: true,
            child: Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: SafeArea(
                      right: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 16,
                          horizontal: 8,
                        ),
                        child: Column(
                          children: [
                            if (leading != null) ...[
                              leading!,
                              const SizedBox(height: 20),
                            ],
                            BearingsCapsuleRail<T>(
                              destinations: destinations,
                              selected: selected,
                              onActivated: onSelected,
                            ),
                            const Spacer(),
                            if (railTrailing.isNotEmpty)
                              DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: colors.surfaceContainerHigh,
                                  shape: StadiumBorder(
                                    side: BorderSide(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 4,
                                    children: railTrailing,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          );
        }

        final media = MediaQuery.of(context);
        final scale = (media.textScaler.scale(12) / 12).clamp(1.0, 2.0);
        final dockHeight = 54 + (scale - 1) * 14 + 10; // height + 2 * inset
        final dockReserve = showBottomBar ? dockHeight + 24 : 0.0;

        return BearingsAppShellScope(
          isDesktop: false,
          child: Scaffold(
            body: Stack(
              children: [
                MediaQuery(
                  data: media.copyWith(
                    padding: media.padding.copyWith(
                      bottom: math.max(
                        media.padding.bottom,
                        media.padding.bottom + dockReserve,
                      ),
                    ),
                  ),
                  child: body,
                ),
                if (showBottomBar)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 12,
                    child: SafeArea(
                      top: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: BearingsCapsuleBar<T>(
                            destinations: destinations,
                            selected: selected,
                            onActivated: onSelected,
                            variant: BearingsCapsuleBarVariant.dock,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
