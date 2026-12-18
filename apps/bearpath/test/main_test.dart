import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearpath/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:undo/undo.dart';

import 'fakes.dart';

void main() {
  testWidgets('Full app test', (widgetTester) async {
    var fs = MemoryFileSystem();
    var undoStack = ChangeStack();
    var telemetry = FakePPLibTelemetry(
      connected: true,
      connectionStatuses: Stream.value(true),
    );
    var updateChecker = FakeUpdateChecker(false);

    SharedPreferences.setMockInitialValues({});
    var prefs = await SharedPreferences.getInstance();

    await widgetTester.pumpWidget(
      PathPlanner(
        appVersion: '2077.1.0',
        fs: fs,
        prefs: prefs,
        undoStack: undoStack,
        telemetry: telemetry,
        updateChecker: updateChecker,
      ),
    );
    await widgetTester.pumpAndSettle();
  });
}
