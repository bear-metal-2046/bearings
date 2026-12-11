import 'package:file/memory.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearpath/path/choreo_path.dart';
import 'package:bearpath/path/pathplanner_path.dart';
import 'package:bearpath/trajectory/trajectory.dart';
import 'package:bearpath/util/wpimath/geometry.dart';
import 'package:bearpath/util/wpimath/kinematics.dart';
import 'package:bearpath/widgets/field_image.dart';
import 'package:bearpath/widgets/mini_path_preview.dart';

void main() {
  MemoryFileSystem fs = MemoryFileSystem();
  PathPlannerPath path = PathPlannerPath.defaultPath(pathDir: '/paths', fs: fs);
  ChoreoPath path2 = ChoreoPath(
    name: 'test',
    trajectory: PathPlannerTrajectory.fromStates([
      TrajectoryState.pregen(
        0.0,
        const ChassisSpeeds(),
        const Pose2d(Translation2d(), Rotation2d()),
      ),
      TrajectoryState.pregen(
        1.0,
        const ChassisSpeeds(),
        const Pose2d(Translation2d(), Rotation2d()),
      ),
    ]),
    fs: fs,
    choreoDir: '/choreo',
    eventMarkerTimes: [0.5],
  );

  testWidgets('mini preview w/ small image', (widgetTester) async {
    var fieldImage = FieldImage.official(OfficialField.chargedUp);

    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MiniPathsPreview(
            paths: [path.pathPositions, path2.pathPositions],
            fieldImage: fieldImage,
          ),
        ),
      ),
    );

    expect(find.byType(PathPreviewPainter), findsOneWidget);
    expect(find.image(fieldImage.image.image), findsOneWidget);
  });

  testWidgets('mini preview w/o small image', (widgetTester) async {
    var fieldImage = FieldImage.official(OfficialField.rapidReact);

    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MiniPathsPreview(
            paths: [path.pathPositions, path2.pathPositions],
            fieldImage: fieldImage,
          ),
        ),
      ),
    );

    expect(find.byType(PathPreviewPainter), findsOneWidget);
    expect(find.image(fieldImage.image.image), findsOneWidget);
  });
}
