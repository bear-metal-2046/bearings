import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/ui.dart';

void main() {
  const destinations = [
    BearingsCapsuleDestination<int>(
      value: 0,
      label: 'Roles',
      icon: LucideIcons.shield,
    ),
    BearingsCapsuleDestination<int>(
      value: 1,
      label: 'Users',
      icon: LucideIcons.users,
    ),
  ];

  testWidgets('uses bottom capsule bar on narrow widths and switches selection', (
    tester,
  ) async {
    var selected = 0;
    bool? observedDesktop;

    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => BearingsAppShell<int>(
            destinations: destinations,
            selected: selected,
            onSelected: (value) => setState(() => selected = value),
            body: Builder(
              builder: (context) {
                observedDesktop = BearingsAppShellScope.isDesktopOf(context);
                return Center(child: Text('Tab $selected'));
              },
            ),
          ),
        ),
      ),
    );

    expect(observedDesktop, isFalse);
    expect(find.byType(BearingsCapsuleBar<int>), findsOneWidget);
    expect(find.byType(BearingsCapsuleRail<int>), findsNothing);
    expect(find.text('Tab 0'), findsOneWidget);

    await tester.tap(find.text('Users'));
    await tester.pumpAndSettle();

    expect(selected, 1);
    expect(find.text('Tab 1'), findsOneWidget);
  });

  testWidgets('uses capsule rail on wide widths with leading and trailing', (
    tester,
  ) async {
    var selected = 0;
    bool? observedDesktop;

    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => BearingsAppShell<int>(
            destinations: destinations,
            selected: selected,
            onSelected: (value) => setState(() => selected = value),
            leading: const Icon(LucideIcons.shieldCheck),
            railTrailing: const [Icon(LucideIcons.settings)],
            body: Builder(
              builder: (context) {
                observedDesktop = BearingsAppShellScope.isDesktopOf(context);
                return Center(child: Text('Tab $selected'));
              },
            ),
          ),
        ),
      ),
    );

    expect(observedDesktop, isTrue);
    expect(find.byType(BearingsCapsuleRail<int>), findsOneWidget);
    expect(find.byType(BearingsCapsuleBar<int>), findsNothing);
    expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);
    expect(find.byIcon(LucideIcons.settings), findsOneWidget);

    await tester.tap(find.text('Users'));
    await tester.pumpAndSettle();

    expect(selected, 1);
    expect(find.text('Tab 1'), findsOneWidget);
  });

  testWidgets('hides bottom bar on narrow widths when showBottomBar is false', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: BearingsAppShell<int>(
          destinations: destinations,
          selected: 0,
          onSelected: (_) {},
          showBottomBar: false,
          body: const Center(child: Text('Detail')),
        ),
      ),
    );

    expect(find.byType(BearingsCapsuleBar<int>), findsNothing);
    expect(find.text('Detail'), findsOneWidget);
  });
}
