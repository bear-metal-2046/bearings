import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:beariscope/widgets/sidebar_compass.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:ui/bearings_icons.dart';

class _TestSensors extends SensorsPlatform {
  final events = StreamController<AccelerometerEvent>.broadcast(sync: true);

  @override
  Stream<AccelerometerEvent> accelerometerEventStream({
    Duration samplingPeriod = SensorInterval.normalInterval,
  }) => events.stream;
}

void main() {
  late _TestSensors sensors;
  setUp(() {
    final previous = SensorsPlatform.instance;
    sensors = _TestSensors();
    SensorsPlatform.instance = sensors;
    addTearDown(() async {
      SensorsPlatform.instance = previous;
      await sensors.events.close();
    });
  });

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
        await tester.pump(const Duration(milliseconds: 9900));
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

  testWidgets(
    'tilt moves a released compass, a throw carries it, and recall stops sensing',
    (tester) async {
      var landings = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SidebarCompass(
            onLand: () => landings++,
            builder: (button) =>
                Align(alignment: Alignment.topLeft, child: button),
          ),
        ),
      );
      final logo = find.byIcon(BearingsIcons.beariscope);
      final home = tester.getCenter(logo);
      expect(sensors.events.hasListener, isFalse);
      for (var i = 0; i < 7; i++) {
        await tester.tapAt(home);
        await tester.pump();
      }
      expect(sensors.events.hasListener, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(sensors.events.hasListener, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(sensors.events.hasListener, isTrue);
      sensors.events.add(AccelerometerEvent(0, 0, 9.81, DateTime.now()));
      await tester.pump(const Duration(milliseconds: 600));
      tester.view.systemGestureInsets = const FakeViewPadding(left: 60);
      tester.view.padding = const FakeViewPadding(top: 90);
      addTearDown(tester.view.resetSystemGestureInsets);
      addTearDown(tester.view.resetPadding);
      await tester.pump();
      const middle = Offset(400, 300);
      final grab = await tester.startGesture(tester.getCenter(logo));
      await grab.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 50));
      final corner = tester.getCenter(logo);
      expect(corner.dx, closeTo(60 / tester.view.devicePixelRatio + 30, .01));
      expect(corner.dy, closeTo(90 / tester.view.devicePixelRatio + 30, .01));
      final grabArea = tester.getRect(
        find.byWidgetPredicate(
          (widget) => widget is GestureDetector && widget.onPanDown != null,
        ),
      );
      expect(grabArea.size, const Size.square(128));
      expect(grabArea.left, closeTo(60 / tester.view.devicePixelRatio, .01));
      expect(grabArea.top, closeTo(90 / tester.view.devicePixelRatio, .01));
      await grab.moveTo(middle);
      await grab.moveBy(const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getCenter(logo), const Offset(401, 300));
      await grab.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getCenter(logo), const Offset(401, 300));
      sensors.events.add(AccelerometerEvent(8, 0, 5, DateTime.now()));
      await tester.pump(const Duration(milliseconds: 350));
      final tilted = tester.getCenter(logo);
      expect(tilted.dx, lessThan(270));
      expect(tilted.dy, closeTo(300, .01));
      sensors.events.add(AccelerometerEvent(0, 0, 9.81, DateTime.now()));
      await tester.flingFrom(
        tilted + const Offset(0, 50),
        const Offset(100, 0),
        1200,
      );
      await tester.pump();
      final released = tester.getCenter(logo);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getCenter(logo).dx, greaterThan(released.dx + 60));
      await tester.pump(const Duration(seconds: 9));
      expect(sensors.events.hasListener, isFalse);
      await tester.pumpAndSettle();
      expect(landings, 1);
      expect(tester.getCenter(logo), home);
    },
  );

  testWidgets(
    'compass rebounds from a camera cutout and curved corners',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final android = defaultTargetPlatform == TargetPlatform.android;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 800),
              padding: const EdgeInsets.only(top: 59, bottom: 34),
              displayCornerRadii: android ? BorderRadius.circular(70) : null,
              displayFeatures: [
                if (android)
                  const DisplayFeature(
                    bounds: Rect.fromLTWH(140, 0, 110, 42),
                    type: DisplayFeatureType.cutout,
                    state: DisplayFeatureState.unknown,
                  ),
              ],
            ),
            child: SidebarCompass(
              onLand: () {},
              builder: (button) => SafeArea(
                child: Align(alignment: Alignment.topLeft, child: button),
              ),
            ),
          ),
        ),
      );
      final logo = find.byIcon(BearingsIcons.beariscope);
      final home = tester.getCenter(logo);
      for (var i = 0; i < 7; i++) {
        await tester.tapAt(home);
        await tester.pump();
      }
      sensors.events.add(AccelerometerEvent(0, 0, 9.81, DateTime.now()));
      await tester.pump(const Duration(milliseconds: 600));
      final grab = await tester.startGesture(tester.getCenter(logo));
      await grab.moveTo(const Offset(90, 0));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getCenter(logo).dy, closeTo(24, .01));
      await grab.moveTo(const Offset(195, 0));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getCenter(logo).dy, closeTo(android ? 66 : 75, .01));
      await grab.moveTo(const Offset(195, 165));
      await grab.cancel();
      sensors.events.add(AccelerometerEvent(0, -9.81, 0, DateTime.now()));
      await tester.pump(const Duration(milliseconds: 260));
      final hit = tester.getCenter(logo);
      expect(hit.dy, inInclusiveRange(66, 100));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getCenter(logo).dy, greaterThan(hit.dy));

      final drag = await tester.startGesture(tester.getCenter(logo));
      await drag.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 50));
      final corner = tester.getCenter(logo);
      expect(corner.dx, closeTo(android ? 37.47 : 34.25, .02));
      expect(corner.dy, closeTo(corner.dx, .01));
      await drag.moveTo(const Offset(80, 80));
      await drag.cancel();
      sensors.events.add(AccelerometerEvent(7, -7, 0, DateTime.now()));
      await tester.pump(const Duration(milliseconds: 220));
      final rebound = tester.getCenter(logo);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getCenter(logo).dx, greaterThan(rebound.dx));
      expect(tester.getCenter(logo).dy, greaterThan(rebound.dy));
      await tester.pumpAndSettle();
      expect(tester.getCenter(logo), home);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
