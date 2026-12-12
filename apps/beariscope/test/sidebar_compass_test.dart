import 'package:beariscope/widgets/sidebar_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/bearings_icons.dart';

void main() {
  testWidgets('compass spins in place, then flies and lands on tap seven', (
    tester,
  ) async {
    var landings = 0;
    var backgroundTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SidebarCompass(
          onLand: () => landings++,
          builder: (button) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => backgroundTaps++,
            child: Align(alignment: Alignment.topLeft, child: button),
          ),
        ),
      ),
    );

    final logo = find.byIcon(BearingsIcons.beariscope);
    final home = tester.getCenter(logo);
    await tester.tapAt(home);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getCenter(logo), home);
    expect(tester.getTopLeft(logo), isNot(home - const Offset(9, 9)));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(logo), home - const Offset(9, 9));
    expect(landings, 0);

    for (var i = 0; i < 6; i++) {
      await tester.tapAt(home);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getCenter(logo), home);
    }
    await tester.pump(const Duration(seconds: 1));
    final airborne = tester.getCenter(logo);
    expect((airborne - home).distance, greaterThan(100));
    await tester.tapAt(airborne);
    expect(backgroundTaps, 1);
    await tester.pumpAndSettle();
    expect(landings, 1);
    expect(tester.getCenter(logo), home);
  });

  testWidgets(
    'flight survives drawer dismissal and lands at the visible target',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.view.padding = const FakeViewPadding(top: 72);
      addTearDown(tester.view.resetPadding);
      final scaffold = GlobalKey<ScaffoldState>();
      var landings = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SidebarCompass(
            onLand: () => landings++,
            builder: (button) => Scaffold(
              key: scaffold,
              drawer: Drawer(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: button,
                  ),
                ),
              ),
              appBar: AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => scaffold.currentState!.openDrawer(),
                ),
              ),
            ),
          ),
        ),
      );
      final menu = find.byIcon(Icons.menu);
      final logo = find.byIcon(BearingsIcons.beariscope);
      final menuCenter = tester.getCenter(menu);
      for (final reopen in [false, true]) {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        final home = tester.getCenter(logo);
        expect(home, isNot(menuCenter));
        for (var i = 0; i < 7; i++) {
          await tester.tapAt(home);
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 800));
        scaffold.currentState!.closeDrawer();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(Drawer), findsNothing);
        expect(logo, findsOneWidget);
        expect((tester.getCenter(logo) - home).distance, greaterThan(100));
        if (reopen) {
          await tester.tap(menu);
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 2260));
        expect(logo, findsOneWidget);
        expect(
          tester.getCenter(logo).dx,
          closeTo((reopen ? home : menuCenter).dx, .01),
        );
        expect(
          tester.getCenter(logo).dy,
          closeTo((reopen ? home : menuCenter).dy, .01),
        );
        await tester.pumpAndSettle();
        expect(landings, reopen ? 1 : 0);
        expect(logo, reopen ? findsOneWidget : findsNothing);
      }
    },
  );
}
