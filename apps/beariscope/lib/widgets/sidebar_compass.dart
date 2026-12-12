import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:ui/bearings_app_colors.dart';
import 'package:ui/bearings_icons.dart';

const _launch = .3;
const _recall = _launch + 10;
const _land = _recall + .85;
const _duration = _land + .35;
const _gold = BearingsAppColors.beariscope;
const _logo = Icon(BearingsIcons.beariscope, size: 18, color: _gold);

class SidebarCompass extends StatefulWidget {
  const SidebarCompass({
    super.key,
    required this.onLand,
    required this.builder,
  });

  final VoidCallback onLand;
  final Widget Function(Widget button) builder;

  @override
  State<SidebarCompass> createState() => _SidebarCompassState();
}

class _SidebarCompassState extends State<SidebarCompass>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _buttonKey = GlobalKey();
  late Offset _home;
  final _taps = <Duration>[];
  final _clock = Stopwatch()..start();
  late final _spin = AnimationController(vsync: this)..addListener(_tick);
  double _start = 0;
  double _end = 0;
  double _speed = 0;
  final _random = math.Random();
  _Flight? _flight;
  StreamSubscription<AccelerometerEvent>? _motion;
  double _elapsed = 0;
  Offset? _grab;
  Offset _menu = Offset.zero;
  Rect _bounds = Rect.zero;

  bool get _flying => _taps.length == 7;

  bool get _mobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _listen() {
    if (!_mobile || _motion != null || !_flying || _elapsed >= _recall) return;
    _motion =
        accelerometerEventStream(
          samplingPeriod: SensorInterval.gameInterval,
        ).listen(
          (event) {
            // The accelerometer includes gravity. A quick flick also gives the
            // compass inertia in the opposite direction to the phone's motion.
            final force = Offset(-event.x, event.y);
            _flight?.gravity = force.distance < .35 ? Offset.zero : force * 175;
          },
          onError: (Object error) {
            _flight?.gravity = _Flight.fallback;
          },
          cancelOnError: true,
        );
  }

  void _stopMotion() {
    _motion?.cancel();
    _motion = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _listen();
    } else {
      _stopMotion();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _spin.isAnimating) {
      if (_flying) WidgetsBinding.instance.removeObserver(this);
      _spin.stop();
      _stopMotion();
      _flight = null;
      _grab = null;
      _taps.clear();
    }
  }

  void _tick() {
    final flight = _flight;
    if (flight == null) return;
    final previous = _elapsed;
    _elapsed = _spin.value * _duration;
    if (_elapsed < _launch) return;
    if (previous < _launch && _mobile) HapticFeedback.heavyImpact();
    if (previous < _recall && _elapsed >= _recall) {
      _stopMotion();
      _grab = null;
    }
    final open = _buttonKey.currentContext != null;
    final landed = flight.landed;
    final impact = flight.advance(
      _elapsed,
      _bounds,
      open ? _home : _menu,
      _grab != null,
    );
    if (!landed && flight.landed) {
      if (open) widget.onLand();
      if (_mobile) HapticFeedback.mediumImpact();
    } else if (_mobile && impact > 200) {
      if (impact > 1100) {
        HapticFeedback.heavyImpact();
      } else if (impact > 600) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    }
  }

  double _turns(double t) {
    // A cubic with the incoming spin velocity at the start and zero at rest.
    final coast = t * (1 - t) * (1 - t);
    final turns =
        _start + _speed * coast + (_end - _start) * t * t * (3 - 2 * t);
    return _speed == 0 ? turns - .12 * math.sin(2 * math.pi * t) : turns;
  }

  Future<void> _tap() async {
    if (_flying) return;
    if (_mobile) HapticFeedback.selectionClick();
    final t = _spin.value;
    final turns = _turns(t);
    // Carry the slope of the interrupted spin into the next tap.
    var velocity =
        _speed * (1 - t) * (1 - 3 * t) + (_end - _start) * 6 * t * (1 - t);
    if (_speed == 0) {
      velocity -= .24 * math.pi * math.cos(2 * math.pi * t);
    }
    final now = _clock.elapsed;
    _taps.removeWhere((tap) => now - tap > const Duration(seconds: 3));
    _taps.add(now);
    _start = _spin.isAnimating ? turns : 0;
    _speed = _spin.isAnimating ? (velocity + 1.5).clamp(1.5, 5.5) : 0;
    _end = _start.roundToDouble() + 1 + (_speed / 3).floor();
    _spin.duration = _flying
        ? Duration(milliseconds: (_duration * 1000).round())
        : const Duration(milliseconds: 720);
    final button = _buttonKey.currentContext!.findRenderObject()! as RenderBox;
    _home = button.localToGlobal(
      button.size.center(Offset.zero),
      ancestor: context.findRenderObject(),
    );
    if (_flying) {
      _elapsed = 0;
      final speed = 650 + 95 * _speed;
      _flight = _Flight(
        _home,
        Offset.fromDirection(.15 + _random.nextDouble() * .95, speed),
        _start,
      );
      WidgetsBinding.instance.addObserver(this);
      _listen();
    }
    final spin = _spin.forward(from: 0);
    setState(() {});
    await spin;
    if (_flying) {
      WidgetsBinding.instance.removeObserver(this);
      _flight = null;
      _taps.clear();
    }
    setState(() {});
  }

  @override
  void dispose() {
    if (_flying) WidgetsBinding.instance.removeObserver(this);
    _stopMotion();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final active = _spin.isAnimating && !reducedMotion;
    final button = GestureDetector(
      key: _buttonKey,
      behavior: HitTestBehavior.opaque,
      onTap: reducedMotion ? null : _tap,
      child: SizedBox.square(
        dimension: 42,
        child: Center(child: active ? null : _logo),
      ),
    );

    // The drawer removes its children when dismissed. Keep the flight above it.
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.builder(button),
        if (active)
          ExcludeSemantics(child: LayoutBuilder(builder: _buildFlight)),
      ],
    );
  }

  Widget _buildFlight(BuildContext context, BoxConstraints constraints) {
    final size = constraints.biggest;
    final padding = MediaQuery.paddingOf(context);
    final bar = AppBarTheme.of(context);
    _menu = Offset(
      padding.left + (bar.leadingWidth ?? kToolbarHeight) / 2,
      padding.top + (bar.toolbarHeight ?? kToolbarHeight) / 2,
    );
    _bounds = Rect.fromLTRB(
      padding.left,
      padding.top,
      size.width - padding.right,
      size.height - padding.bottom,
    ).deflate(23);
    return AnimatedBuilder(
      animation: _spin,
      child: _logo,
      builder: (context, child) {
        final flight = _flight;
        final center = flight?.position ?? _home;
        final heat = (_taps.length - 1) / 6 * (1 - _spin.value);
        final loose =
            flight != null && _elapsed >= _launch && _elapsed < _recall;
        final scale =
            flight?.scale(_elapsed, _buttonKey.currentContext == null) ??
            const Offset(1, 1);
        final turns = flight == null
            ? _turns(_spin.value)
            : flight.turns + 2 * math.min(1.0, _elapsed / _launch);
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: CustomPaint(
                painter: _Trail(flight, center, heat),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Transform(
                    transform:
                        Matrix4.translationValues(center.dx, center.dy, 0)
                          ..scaleByDouble(scale.dx, scale.dy, 1, 1)
                          ..rotateZ(turns * 2 * math.pi)
                          ..translateByDouble(-9, -9, 0, 1),
                    child: child,
                  ),
                ),
              ),
            ),
            if (loose)
              Positioned.fromRect(
                rect: Rect.fromCenter(center: center, width: 128, height: 128),
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  dragStartBehavior: DragStartBehavior.down,
                  onPanDown: (details) {
                    _grab = details.globalPosition - flight.position;
                    flight.velocity = Offset.zero;
                  },
                  onPanUpdate: (details) {
                    if (_grab != null) {
                      flight.move(details.globalPosition - _grab!, _bounds);
                    }
                  },
                  onPanEnd: (details) {
                    _grab = null;
                    flight.velocity = details.velocity.pixelsPerSecond;
                  },
                  onPanCancel: () => _grab = null,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Flight {
  _Flight(this.position, this.velocity, this.turns) : impactPoint = position;

  static const fallback = Offset(0, 1650);
  Offset gravity = fallback;
  Offset position;
  Offset velocity;
  double turns;
  double _spin = 5;
  double _time = _launch;
  double impactTime = _launch;
  Offset impactPoint;
  double _squash = 0;
  bool landed = false;
  final trail = <Offset>[];

  void move(Offset point, Rect bounds) {
    position = Offset(
      point.dx.clamp(bounds.left, bounds.right),
      point.dy.clamp(bounds.top, bounds.bottom),
    );
  }

  double advance(double elapsed, Rect bounds, Offset target, bool held) {
    var impact = 0.0;
    // Fixed substeps keep fast throws and the return spring stable on slow frames.
    const dt = 1 / 120;
    while (_time + dt <= elapsed) {
      _time += dt;
      trail.add(position);
      if (trail.length > 20) trail.removeAt(0);
      if (_time >= _recall) {
        final delta = target - position;
        velocity += (delta * 235 - velocity * 24) * dt;
        position += velocity * dt;
        turns += (turns.roundToDouble() - turns) * 12 * dt;
        if (_time >= _land - dt / 2) {
          position = target;
          turns = turns.roundToDouble();
        }
        if (!landed && (target - position).distance < 10) {
          landed = true;
          impactTime = _time;
          impactPoint = target;
          _squash = .22;
        }
        continue;
      }
      if (held) continue;
      velocity += (gravity - velocity * .55) * dt;
      if (velocity.distance > 3000) {
        velocity = Offset.fromDirection(velocity.direction, 3000);
      }
      final next = position + velocity * dt;
      move(next, bounds);
      final hitX = next.dx != position.dx;
      final hitY = next.dy != position.dy;
      if (hitX || hitY) {
        final speed = math.max(
          hitX ? velocity.dx.abs() : 0.0,
          hitY ? velocity.dy.abs() : 0.0,
        );
        if (speed > 200) {
          impact = math.max(impact, speed);
          impactTime = _time;
          impactPoint = position;
          _squash = hitX ? -.25 : .25;
          _spin = _spin * -.7 + (hitX ? velocity.dy : -velocity.dx) / 700;
        }
        final rebound = speed < 70 ? 0.0 : -.78;
        velocity = Offset(
          hitX ? velocity.dx * rebound : velocity.dx,
          hitY ? velocity.dy * rebound : velocity.dy,
        );
      }
      _spin *= 1 - dt * .45;
      turns += _spin * dt;
    }
    return impact;
  }

  Offset scale(double t, bool closed) {
    if (t <= _launch) {
      final squeeze = math.sin(math.pi * t / _launch);
      return Offset(1 + .22 * squeeze, 1 - .32 * squeeze);
    }
    final grow = ((t - _launch) / .2).clamp(0.0, 1.0);
    final shrink = (1 - (t - _recall) / .28).clamp(0.0, 1.0);
    final size = 1 + 1.65 * Curves.easeOut.transform(grow) * shrink;
    final squash = _squash * (1 - (t - impactTime) / .14).clamp(0.0, 1.0);
    final dive = closed
        ? ((_duration - t) / (_duration - _land)).clamp(0.0, 1.0)
        : 1.0;
    return Offset(size * (1 + squash), size * (1 - squash)) * dive;
  }
}

class _Trail extends CustomPainter {
  const _Trail(this.flight, this.center, this.heat);

  final _Flight? flight;
  final Offset center;
  final double heat;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    final path = flight;
    if (path != null) {
      final trail = path.trail;
      for (var i = 0; i < trail.length; i++) {
        final strength = (i + 1) / trail.length;
        final next = i + 1 == trail.length ? center : trail[i + 1];
        if ((trail[i] - next).distance < .5) continue;
        paint.color = _gold.withValues(alpha: .16 * strength);
        paint.strokeWidth = 18 * strength;
        canvas.drawLine(trail[i], next, paint);
        paint.color = _gold.withValues(alpha: .82 * strength);
        paint.strokeWidth = 5 * strength;
        canvas.drawLine(trail[i], next, paint);
      }
    }
    if (heat <= 0) return;
    paint.color = _gold.withValues(alpha: heat * .45);
    paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawCircle(center, path != null ? 22 : 14, paint);
    paint.maskFilter = null;
    paint.strokeWidth = 2;
    if (path != null && path._time > _launch) {
      final age = (path._time - path.impactTime) / .36;
      if (age >= 1) return;
      for (var i = 0; i < 16; i++) {
        final ray = Offset.fromDirection(i * 2.4, 32 + 11.0 * (i % 5));
        final tip =
            path.impactPoint +
            ray * (age * (2 - age)) +
            Offset(0, 32 * age * age);
        paint.color = _gold.withValues(alpha: 1 - age);
        canvas.drawLine(tip, tip - ray * (.18 * (1 - age)), paint);
      }
      return;
    }
    for (var i = 0; i < 10; i++) {
      final phase = (i * .37 + (1 - heat) * 3) % 1;
      paint.color = _gold.withValues(alpha: heat * (1 - phase));
      canvas.drawCircle(
        center + Offset.fromDirection(i * 2.4, 10 + 22 * phase),
        1.6,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Trail oldDelegate) => true;
}
