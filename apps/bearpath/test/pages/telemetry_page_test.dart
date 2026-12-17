import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearpath/pages/telemetry_page.dart';
import 'package:bearpath/util/wpimath/geometry.dart';
import 'package:bearpath/widgets/field_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets('loading when not connected', (widgetTester) async {
    final connectionStatusController = StreamController<bool>();
    final telemetry = FakePPLibTelemetry(
      connectionStatuses: connectionStatusController.stream,
    );

    connectionStatusController.add(false);
    addTearDown(connectionStatusController.close);

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TelemetryPage(
            fieldImage: FieldImage.defaultField,
            telemetry: telemetry,
            prefs: prefs,
          ),
        ),
      ),
    );

    await widgetTester.pump(const Duration(seconds: 1));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Attempting to connect to simulator...'), findsOneWidget);
    expect(find.text('Current Server Address: localhost:5811'), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets('displays data when connected', (widgetTester) async {
    final connectionStatusController = StreamController<bool>();
    final velocitiesController = StreamController<List<num>>();
    final currentPoseController = StreamController<Pose2d?>();
    final targetPoseController = StreamController<Pose2d?>();
    final currentPathController = StreamController<List<Pose2d>?>();

    addTearDown(() {
      connectionStatusController.close();
      velocitiesController.close();
      currentPoseController.close();
      targetPoseController.close();
      currentPathController.close();
    });

    final telemetry = FakePPLibTelemetry(
      connectionStatuses: connectionStatusController.stream,
      velocities: velocitiesController.stream,
      currentPoses: currentPoseController.stream,
      targetPoses: targetPoseController.stream,
      currentPaths: currentPathController.stream,
    );

    connectionStatusController.add(true);

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TelemetryPage(
            fieldImage: FieldImage.defaultField,
            telemetry: telemetry,
            prefs: prefs,
          ),
        ),
      ),
    );

    // Add some data to the streams
    velocitiesController.add([1.0, 2.0, 0.5, 1.5]);
    currentPoseController.add(
      Pose2d(const Translation2d(2.1, 2.1), Rotation2d.fromDegrees(20)),
    );
    targetPoseController.add(const Pose2d(Translation2d(2, 2), Rotation2d()));
    currentPathController.add([
      const Pose2d(Translation2d(1, 5), Rotation2d()),
      const Pose2d(Translation2d(2, 4), Rotation2d()),
      const Pose2d(Translation2d(3, 5), Rotation2d()),
    ]);

    // Allow time for the streams to emit some values
    await widgetTester.pump(const Duration(milliseconds: 100));
    await widgetTester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(LineChart), findsNWidgets(3)); // Expect 3 LineCharts
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Robot Velocity'), findsOneWidget);
    expect(find.text('Angular Velocity'), findsOneWidget);
    expect(find.text('Path Following Error'), findsOneWidget);
  });

  testWidgets('TelemetryPage handles connection status changes', (
    WidgetTester tester,
  ) async {
    final connectionStatusController = StreamController<bool>.broadcast();
    final velocitiesController = StreamController<List<num>>();
    final currentPoseController = StreamController<Pose2d?>();
    final targetPoseController = StreamController<Pose2d?>();
    final currentPathController = StreamController<List<Pose2d>?>();

    addTearDown(() {
      connectionStatusController.close();
      velocitiesController.close();
      currentPoseController.close();
      targetPoseController.close();
      currentPathController.close();
    });

    final telemetry = FakePPLibTelemetry(
      connectionStatuses: connectionStatusController.stream,
      velocities: velocitiesController.stream,
      currentPoses: currentPoseController.stream,
      targetPoses: targetPoseController.stream,
      currentPaths: currentPathController.stream,
    );

    await tester.binding.setSurfaceSize(const Size(1280, 720));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TelemetryPage(
            fieldImage: FieldImage.defaultField,
            telemetry: telemetry,
            prefs: prefs,
          ),
        ),
      ),
    );

    // Initially disconnected
    connectionStatusController.add(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Attempting to connect to simulator...'), findsOneWidget);

    // Connect
    connectionStatusController.add(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(LineChart), findsNWidgets(3));

    // Disconnect again
    connectionStatusController.add(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Attempting to connect to simulator...'), findsOneWidget);
  });

  testWidgets('sim/robot selection', (widgetTester) async {
    final connectionStatusController = StreamController<bool>();
    final telemetry = FakePPLibTelemetry(
      serverAddress: '127.0.0.1',
      connectionStatuses: connectionStatusController.stream,
    );

    connectionStatusController.add(false);
    addTearDown(connectionStatusController.close);

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TelemetryPage(
            fieldImage: FieldImage.defaultField,
            telemetry: telemetry,
            prefs: prefs,
          ),
        ),
      ),
    );

    await widgetTester.pump(const Duration(seconds: 1));

    expect(find.byType(SegmentedButton<bool>), findsOneWidget);
    expect(find.text('Attempting to connect to simulator...'), findsOneWidget);

    await widgetTester.tap(find.text('Robot'));
    await widgetTester.pump();

    expect(find.text('Attempting to connect to robot...'), findsOneWidget);
  });
}
