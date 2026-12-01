import 'package:auto_size_text/auto_size_text.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'form_style.dart';

class BoolButton extends StatefulWidget {
  const BoolButton({
    super.key,
    this.initialValue,
    required this.dataName,
    required this.width,
    required this.height,
    // The default scale factor is 1
    this.scale = 1,
    required this.onChanged,
  });

  final String dataName;
  final double width;
  final double height;
  final double scale;
  final ValueChanged<bool> onChanged;
  final bool? initialValue;

  @override
  State<BoolButton> createState() => _BoolButtonState();
}

class _BoolButtonState extends State<BoolButton> {
  late bool _boolButtonState = widget.initialValue ?? false;

  @override
  void didUpdateWidget(covariant BoolButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue &&
        widget.initialValue != null) {
      _boolButtonState = widget.initialValue!;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEnabled = _boolButtonState;
    final backgroundColor = isEnabled
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.errorContainer;
    final foregroundColor = isEnabled
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onErrorContainer;

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: ElevatedButton(
        style: FormWidgetStyle.elevatedButtonStyle(
          context,
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          padding: FormWidgetStyle.compactPadding,
        ),
        onPressed: () {
          setState(() => _boolButtonState = !_boolButtonState);
          widget.onChanged(_boolButtonState);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Flexible(
              child: AutoSizeText(
                widget.dataName,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
                maxLines: 2,
                minFontSize: 10,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            AnimatedSwitcher(
              duration: FormWidgetStyle.motionFast,
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeOut,
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: Icon(
                isEnabled ? LucideIcons.check : LucideIcons.x,
                key: ValueKey(isEnabled),
                // The size of the X/check is multiplied by the scale factor which makes it bigger or smaller
                size: 18 * widget.scale,
                color: foregroundColor,
                semanticLabel: isEnabled ? 'Checked' : 'Not checked',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
