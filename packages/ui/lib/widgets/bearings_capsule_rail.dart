import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import 'bearings_capsule_bar.dart';
import 'bearings_capsule_selector.dart';
import 'bearings_navigation_motion.dart';

/// A vertical capsule navigation rail matching [BearingsCapsuleBar]'s visual
/// language and spring-driven pill indicator.
class BearingsCapsuleRail<T extends Object> extends StatefulWidget {
  const BearingsCapsuleRail({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onActivated,
    this.width = 64,
    this.itemHeight = 64,
    this.inset = 5,
    this.elevated = true,
  }) : assert(destinations.length > 0);

  final List<BearingsCapsuleDestination<T>> destinations;
  final T selected;
  final ValueChanged<T>? onActivated;
  final double width;
  final double itemHeight;
  final double inset;
  final bool elevated;

  @override
  State<BearingsCapsuleRail<T>> createState() => _BearingsCapsuleRailState<T>();
}

class _BearingsCapsuleRailState<T extends Object>
    extends State<BearingsCapsuleRail<T>>
    with SingleTickerProviderStateMixin {
  int get _selectedIndex {
    final index = widget.destinations.indexWhere(
      (d) => d.value == widget.selected,
    );
    assert(index >= 0, 'The selected value must be a destination.');
    return index < 0 ? 0 : index;
  }

  late final _indicator = SingleMotionController(
    vsync: this,
    motion: navigationSpring,
    initialValue: _selectedIndex.toDouble(),
  );
  double? _dragOffset;

  bool get _enabled => widget.onActivated != null;

  @override
  void didUpdateWidget(BearingsCapsuleRail<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected ||
        widget.destinations.length != oldWidget.destinations.length ||
        (!_enabled && _dragOffset != null)) {
      _dragOffset = null;
      _settle();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _indicator.isAnimating) {
      _indicator.value = _selectedIndex.toDouble();
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  void _settle() {
    final target = _selectedIndex.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _indicator.value = target;
    } else {
      _indicator.animateTo(target);
    }
  }

  void _activate(int index) {
    HapticFeedback.selectionClick();
    widget.onActivated?.call(widget.destinations[index].value);
  }

  void _startDrag(double y, double step) {
    _indicator.stop(canceled: true);
    final offset = _indicator.value - (y / step - .5);
    _dragOffset = offset.abs() <= .5 ? offset : 0;
  }

  void _updateDrag(double y, double step) {
    if (_dragOffset case final offset?) {
      final last = widget.destinations.length - 1;
      _indicator.value = (y / step - .5 + offset).clamp(-.2, last + .2);
    }
  }

  void _finishDrag({required bool canceled}) {
    if (_dragOffset == null) return;
    _dragOffset = null;
    final index = _indicator.value.round().clamp(
      0,
      widget.destinations.length - 1,
    );
    _settle();
    if (!canceled && index != _selectedIndex) _activate(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final disabled = !_enabled;
    final scale = (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(
      1.0,
      1.6,
    );
    final step = widget.itemHeight + (scale - 1) * 14;
    final innerWidth = widget.width;
    final innerHeight = step * widget.destinations.length;
    final innerRadius = math.min(innerWidth, step) / 2;
    final outerRadius = innerRadius + widget.inset;
    final outerShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(outerRadius),
      side: BorderSide(color: colors.outlineVariant),
    );
    final innerShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(innerRadius),
    );

    return AnimatedOpacity(
      opacity: disabled ? 0.52 : 1.0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.surfaceContainerHigh,
          shape: outerShape,
          shadows: [
            if (widget.elevated && !disabled)
              BoxShadow(
                color: colors.shadow.withValues(alpha: .14),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
          ],
        ),
        child: ClipPath(
          key: const ValueKey('bearings-capsule-rail-clip'),
          clipper: ShapeBorderClipper(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(outerRadius),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(widget.inset),
            child: SizedBox(
              width: innerWidth,
              height: innerHeight,
              child: Listener(
                onPointerCancel: (_) => _finishDrag(canceled: true),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragStart: _enabled && step > 0
                      ? (details) => _startDrag(details.localPosition.dy, step)
                      : null,
                  onVerticalDragUpdate: _enabled && step > 0
                      ? (details) => _updateDrag(details.localPosition.dy, step)
                      : null,
                  onVerticalDragEnd: _enabled
                      ? (_) => _finishDrag(canceled: false)
                      : null,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedBuilder(
                        animation: _indicator,
                        builder: (_, child) => Positioned(
                          left: 0,
                          right: 0,
                          top: _indicator.value * step,
                          height: step,
                          child: child!,
                        ),
                        child: DecoratedBox(
                          key: const ValueKey(
                            'bearings-capsule-rail-indicator',
                          ),
                          decoration: ShapeDecoration(
                            color: disabled
                                ? colors.surfaceContainerHighest
                                : colors.primaryContainer,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(innerRadius),
                              side: BorderSide(
                                color:
                                    (disabled ? colors.outline : colors.primary)
                                        .withValues(alpha: .28),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Column(
                        children: [
                          for (final (index, destination)
                              in widget.destinations.indexed)
                            SizedBox(
                              height: step,
                              width: innerWidth,
                              child: BearingsCapsuleTarget(
                                selected: index == _selectedIndex,
                                expanded: destination.expanded,
                                shape: innerShape,
                                onTap: _enabled ? () => _activate(index) : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    spacing: 4,
                                    children: [
                                      if (destination.icon != null)
                                        Icon(destination.icon, size: 19),
                                      Text(
                                        destination.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
