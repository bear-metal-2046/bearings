import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'bearings_popup_menu.dart';

class BearingsSelectItem<T> {
  const BearingsSelectItem({required this.value, required this.child});

  final T? value;
  final Widget child;
}

/// A controlled, labeled single selection using the shared anchored menu.
class BearingsSelect<T> extends StatefulWidget {
  const BearingsSelect({
    super.key,
    this.value,
    required this.items,
    required this.onChanged,
    this.decoration = const InputDecoration(),
    this.hint,
    this.searchHint,
    this.onCreate,
  }) : assert(onCreate == null || searchHint != null);

  final T? value;
  final List<BearingsSelectItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final InputDecoration decoration;
  final Widget? hint;

  /// Adds a case-insensitive prefix search over the item values.
  final String? searchHint;

  /// Receives nonempty search text submitted with the keyboard.
  final ValueChanged<String>? onCreate;

  @override
  State<BearingsSelect<T>> createState() => _BearingsSelectState<T>();
}

class _BearingsSelectState<T> extends State<BearingsSelect<T>> {
  final _controller = MenuController();

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final selected = items
        .where((item) => item.value == widget.value)
        .firstOrNull;
    final onChanged = widget.onChanged;
    final onCreate = widget.onCreate;
    final searchHint = widget.searchHint;
    final enabled = onChanged != null && (items.isNotEmpty || onCreate != null);
    final decoration = widget.decoration;

    List<Widget> menuItems(String query) => [
      for (final item in items)
        if (query.isEmpty || '${item.value}'.toLowerCase().startsWith(query))
          BearingsMenuItem(
            selected: identical(selected, item),
            onPressed: onChanged == null ? null : () => onChanged(item.value),
            child: item.child,
          ),
    ];

    return BearingsPopupMenu(
      controller: _controller,
      menuChildren: searchHint == null || !enabled
          ? menuItems('')
          : [
              _BearingsSelectSearch(
                hint: searchHint,
                menuItems: menuItems,
                onSubmitted: onCreate == null
                    ? null
                    : (text) {
                        if (text.isEmpty) return;
                        _controller.close();
                        onCreate(text);
                      },
              ),
            ],
      triggerBuilder: (context, controller, focusNode) => Semantics(
        container: true,
        button: true,
        enabled: enabled,
        label: decoration.labelText ?? decoration.hintText,
        child: ListenableBuilder(
          listenable: focusNode,
          builder: (context, _) => InkWell(
            focusNode: focusNode,
            borderRadius: BorderRadius.circular(8),
            onTap: enabled
                ? () =>
                      controller.isOpen ? controller.close() : controller.open()
                : null,
            child: InputDecorator(
              decoration: decoration.copyWith(enabled: enabled),
              isFocused: focusNode.hasFocus || controller.isOpen,
              isEmpty: selected == null && widget.hint == null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 24),
                child: Row(
                  children: [
                    Expanded(
                      child:
                          selected?.child ??
                          widget.hint ??
                          const SizedBox.shrink(),
                    ),
                    const SizedBox(width: 8),
                    const Icon(LucideIcons.chevronDown, size: 16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BearingsSelectSearch extends StatefulWidget {
  const _BearingsSelectSearch({
    required this.hint,
    required this.menuItems,
    this.onSubmitted,
  });

  final String hint;
  final List<Widget> Function(String) menuItems;
  final ValueChanged<String>? onSubmitted;

  @override
  State<_BearingsSelectSearch> createState() => _BearingsSelectSearchState();
}

class _BearingsSelectSearchState extends State<_BearingsSelectSearch> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: 220,
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(hintText: widget.hint, isDense: true),
              onChanged: (text) => setState(() => _query = text.toLowerCase()),
              onSubmitted: widget.onSubmitted,
            ),
          ),
        ),
        ...widget.menuItems(_query),
      ],
    );
  }
}
