import 'package:ui/widgets/bearings_select.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearpath/commands/named_command.dart';
import 'package:bearpath/pages/project/project_page.dart';
import 'package:bearpath/widgets/editor/tree_widgets/commands/named_command_widget.dart';
import 'package:undo/undo.dart';

void main() {
  late NamedCommand cmd;
  late ChangeStack undoStack;
  late bool removed;
  // late bool updated;

  setUp(() {
    ProjectPage.events
      ..clear()
      ..addAll(['test1', 'test2']);
    cmd = NamedCommand();
    undoStack = ChangeStack();
    removed = false;
    // updated = false;
  });

  testWidgets('name dropdown', (widgetTester) async {
    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NamedCommandWidget(
            command: cmd,
            undoStack: undoStack,
            onRemoved: () => removed = true,
            // onUpdated: () => updated = true,
          ),
        ),
      ),
    );

    final dropdown = find.byType(BearingsSelect<String>);

    expect(dropdown, findsOneWidget);

    await widgetTester.tap(dropdown);
    await widgetTester.pumpAndSettle();

    expect(find.text('test1'), findsWidgets);
    expect(find.text('test2'), findsWidgets);

    await widgetTester.enterText(find.byType(TextField), 'TEST2');
    await widgetTester.pumpAndSettle();

    expect(find.text('test1'), findsNothing);
    await widgetTester.tap(find.text('test2'));
    await widgetTester.pumpAndSettle();

    expect(cmd.name, 'test2');
    undoStack.undo();
    expect(cmd.name, isNull);
  });

  testWidgets('creates a command name when no events exist', (tester) async {
    ProjectPage.events.clear();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NamedCommandWidget(command: cmd, undoStack: undoStack),
        ),
      ),
    );

    await tester.tap(find.byType(BearingsSelect<String>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New command');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(cmd.name, 'New command');
    expect(ProjectPage.events, contains('New command'));
    expect(find.byType(TextField), findsNothing);
    undoStack.undo();
    expect(cmd.name, isNull);
  });

  testWidgets('remove button', (widgetTester) async {
    await widgetTester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NamedCommandWidget(
            command: cmd,
            undoStack: undoStack,
            onRemoved: () => removed = true,
            // onUpdated: () => updated = true,
          ),
        ),
      ),
    );

    final removeButton = find.byTooltip('Remove Command');

    expect(removeButton, findsOneWidget);

    await widgetTester.tap(removeButton);
    await widgetTester.pump();

    expect(removed, true);
  });
}
