part of '../bearings_modal.dart';

class _IosModalHeader extends StatelessWidget {
  const _IosModalHeader({
    required this.title,
    required this.actions,
    required this.primaryAction,
    required this.onClose,
    required this.showGrabber,
  });

  // iOS sheet toolbar. These values are independent of the other headers.
  static const _padding = EdgeInsets.fromLTRB(16, 0, 16, 8);
  static const _titleGap = 8.0;
  static const _grabberWidth = 32.0;
  static const _grabberHeight = 4.0;
  static const _grabberPadding = EdgeInsets.only(top: 8, bottom: 4);

  final String title;
  final List<BearingsModalAction> actions;
  final BearingsModalPrimaryAction? primaryAction;
  final VoidCallback? onClose;
  final bool showGrabber;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showGrabber)
          Padding(
            padding: _grabberPadding,
            child: Container(
              key: const ValueKey('bearings-modal-grabber'),
              width: _grabberWidth,
              height: _grabberHeight,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(_grabberHeight / 2),
              ),
            ),
          ),
        Padding(
          padding: _padding,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Close',
                onPressed: onClose,
                icon: const Icon(LucideIcons.x),
              ),
              const SizedBox(width: _titleGap),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.start,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (actions.isNotEmpty || primaryAction != null)
                const SizedBox(width: _titleGap),
              for (final action in actions)
                IconButton(
                  tooltip: action.label,
                  onPressed: action.enabled ? action.onPressed : null,
                  icon: Icon(action.icon),
                ),
              if (actions.isNotEmpty && primaryAction != null)
                const SizedBox(width: _titleGap),
              if (primaryAction case final action?)
                IconButton(
                  tooltip: action.label,
                  onPressed: action.enabled && !action.loading
                      ? action.onPressed
                      : null,
                  style: IconButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                  ),
                  icon: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Retain the themed icon's footprint while the spinner is visible.
                      Opacity(
                        opacity: action.loading ? 0 : 1,
                        child: Icon(action.icon),
                      ),
                      if (action.loading)
                        const Positioned.fill(
                          child: Center(
                            child: SizedBox.square(
                              dimension: 18,
                              child: BearingsSpinner(
                                strokeWidth: 2,
                                useForegroundColor: true,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
