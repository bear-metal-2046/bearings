import 'package:file/memory.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearpath/widgets/pplib_update_card.dart';

import '../fakes.dart';
import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pplib update card', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    var updateChecker = FakeUpdateChecker(true);

    var fs = MemoryFileSystem();

    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PPLibUpdateCard(
            projectDir: fs.directory('/project'),
            fs: fs,
            updateChecker: updateChecker,
          ),
        ),
      ),
    );

    // Card initially hidden
    expect(find.text('PathPlannerLib update available!'), findsNothing);

    await widgetTester.pumpAndSettle();

    expect(find.text('PathPlannerLib update available!'), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);

    await widgetTester.tap(find.text('Dismiss'));
    await widgetTester.pumpAndSettle();

    expect(find.text('PathPlannerLib update available!'), findsNothing);
  });
}
