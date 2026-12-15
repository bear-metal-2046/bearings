import 'package:material_ui/material_ui.dart';
import 'package:bearpath/commands/path_command.dart';
import 'package:bearpath/widgets/conditional_widget.dart';
import 'package:bearpath/widgets/editor/tree_widgets/commands/duplicate_command_button.dart';
import 'package:undo/undo.dart';
import 'package:ui/widgets/bearings_select.dart';

class PathCommandWidget extends StatelessWidget {
  final PathCommand command;
  final List<String> allPathNames;
  final VoidCallback? onUpdated;
  final VoidCallback? onRemoved;
  final ChangeStack undoStack;
  final VoidCallback? onDuplicateCommand;
  final Function(String?)? onEditPathPressed;
  final bool showEditButton;

  const PathCommandWidget({
    super.key,
    required this.command,
    required this.allPathNames,
    this.onUpdated,
    this.onRemoved,
    required this.undoStack,
    this.onDuplicateCommand,
    this.onEditPathPressed,
    this.showEditButton = true,
  });

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: BearingsSelect<String>(
            hint: const Text('Path Name'),
            value: command.pathName,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
            ),
            searchHint: 'Search...',
            items: [
              for (final name in allPathNames)
                BearingsSelectItem(
                  value: name,
                  child: Tooltip(
                    message: name,
                    child: Text(name, overflow: TextOverflow.ellipsis),
                  ),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              undoStack.add(
                Change(
                  command.pathName,
                  () {
                    command.pathName = value;
                    onUpdated?.call();
                  },
                  (oldValue) {
                    command.pathName = oldValue;
                    onUpdated?.call();
                  },
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        ConditionalWidget(
          condition: command.pathName == null,
          trueChild: Tooltip(
            message: 'Missing path name',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                Icons.warning_amber_rounded,
                color: Colors.orange[300]!,
                size: 32,
              ),
            ),
          ),
          falseChild: Visibility(
            visible: showEditButton,
            child: Tooltip(
              message: 'Edit Path',
              child: IconButton(
                onPressed: () => onEditPathPressed?.call(command.pathName),
                icon: const Icon(Icons.edit),
              ),
            ),
          ),
        ),
        DuplicateCommandButton(onPressed: onDuplicateCommand),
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
    );
  }
}
