import 'package:material_ui/material_ui.dart';
import 'package:bearpath/commands/named_command.dart';
import 'package:bearpath/pages/project/project_page.dart';
import 'package:bearpath/widgets/editor/tree_widgets/commands/duplicate_command_button.dart';
import 'package:undo/undo.dart';
import 'package:ui/widgets/bearings_select.dart';

class NamedCommandWidget extends StatelessWidget {
  final NamedCommand command;
  final VoidCallback? onUpdated;
  final VoidCallback? onRemoved;
  final ChangeStack undoStack;
  final VoidCallback? onDuplicateCommand;

  const NamedCommandWidget({
    super.key,
    required this.command,
    this.onUpdated,
    this.onRemoved,
    required this.undoStack,
    this.onDuplicateCommand,
  });

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    void updateName(String? value) {
      if (value == null) return;
      undoStack.add(
        Change(
          command.name,
          () {
            command.name = value;
            onUpdated?.call();
          },
          (oldValue) {
            command.name = oldValue;
            onUpdated?.call();
          },
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: BearingsSelect<String>(
                hint: const Text('Command Name'),
                value: command.name,
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                searchHint: 'Search or add new...',
                items: [
                  for (final name in ProjectPage.events)
                    if (name.isNotEmpty)
                      BearingsSelectItem(value: name, child: Text(name)),
                ],
                onChanged: updateName,
                onCreate: (name) {
                  ProjectPage.events.add(name);
                  updateName(name);
                },
              ),
            ),
            const SizedBox(width: 12),
            Visibility(
              visible: command.name == null,
              child: Tooltip(
                message: 'Missing command name',
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange[300]!,
                  size: 24,
                ),
              ),
            ),
            Visibility(
              visible: onDuplicateCommand != null,
              child: DuplicateCommandButton(onPressed: onDuplicateCommand),
            ),
            Tooltip(
              message: 'Remove Command',
              waitDuration: const Duration(milliseconds: 500),
              child: IconButton(
                onPressed: onRemoved,
                visualDensity: const VisualDensity(
                  horizontal: VisualDensity.minimumDensity,
                  vertical: VisualDensity.minimumDensity,
                ),
                icon: Icon(Icons.delete, color: colorScheme.error),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
