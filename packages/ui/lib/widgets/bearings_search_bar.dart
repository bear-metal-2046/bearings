import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// A search field with a clear action and swipe-down keyboard dismissal.
class BearingsSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final double elevation;

  const BearingsSearchBar({
    super.key,
    required this.controller,
    this.focusNode,
    required this.hintText,
    this.elevation = 8.0,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 0) {
          FocusScope.of(context).unfocus();
        }
      },
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          return SearchBar(
            focusNode: focusNode,
            controller: controller,
            hintText: hintText,
            elevation: WidgetStateProperty.all(elevation),
            padding: const WidgetStatePropertyAll<EdgeInsets>(
              EdgeInsets.symmetric(horizontal: 16.0),
            ),
            leading: const Icon(LucideIcons.search),
            trailing: value.text.isNotEmpty
                ? [
                    IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(LucideIcons.x),
                      onPressed: controller.clear,
                    ),
                  ]
                : null,
          );
        },
      ),
    );
  }
}
