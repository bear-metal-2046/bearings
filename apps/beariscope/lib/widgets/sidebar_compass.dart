import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:ui/bearings_app_colors.dart';
import 'package:ui/bearings_icons.dart';

const _launch = .075;
const _bounces = [.22, .32, .47, .59, .73];
const _land = .89;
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
    with SingleTickerProviderStateMixin {
  final _buttonKey = GlobalKey();
  late Offset _home;
  final _taps = <Duration>[];
  final _clock = Stopwatch()..start();
  late final _spin = AnimationController(vsync: this)
    ..addListener(_checkImpacts);
  double _start = 0;
  double _end = 0;
  double _speed = 0;
  final _random = math.Random();
  List<Alignment> _route = const [];
  Alignment? _secondWall;
  double _previousFlight = 0;

  bool get _flying => _taps.length == 7;

  bool get _mobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _checkImpacts() {
    if (!_flying) return;
    final previous = _previousFlight;
    final now = _spin.value;
    _previousFlight = now;
    if (MediaQuery.disableAnimationsOf(context)) return;

    // Only play the latest impact if a frame skips multiple contacts.
    bool crossed(double time) => previous < time && time <= now;
    if (crossed(_land)) {
      if (_buttonKey.currentContext != null) widget.onLand();
      if (_mobile) HapticFeedback.mediumImpact();
    } else if (_mobile && _bounces.any(crossed)) {
      HapticFeedback.lightImpact();
    } else if (_mobile && crossed(_launch)) {
      HapticFeedback.heavyImpact();
    }
  }

  double _turns(double t) {
    if (_flying) {
      final u = (t / _land).clamp(0.0, 1.0);
      return _start +
          (_end - _start) * (u + .12 * math.sin(math.pi * u)) +
          .18 * math.sin(6 * math.pi * u) +
          .12 * _rebound(t);
    }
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
    _end = _start.roundToDouble() + (_flying ? 16 : 1 + (_speed / 3).floor());
    if (_flying) {
      // Pick the route once so resizing or closing the drawer keeps the same flight.
      _route = _nextRoute();
      _previousFlight = 0;
    }
    _spin.duration = Duration(milliseconds: _flying ? 4000 : 720);
    final button = _buttonKey.currentContext!.findRenderObject()! as RenderBox;
    _home = button.localToGlobal(
      button.size.center(Offset.zero),
      ancestor: context.findRenderObject(),
    );
    final spin = _spin.forward(from: 0);
    setState(() {});
    await spin;
    if (_flying) {
      _taps.clear();
    }
    setState(() {});
  }

  List<Alignment> _nextRoute() {
    const farWalls = [Alignment.centerRight, Alignment.bottomCenter];
    const walls = [...farWalls, Alignment.centerLeft, Alignment.topCenter];
    final route = <Alignment>[];
    Alignment? previous;
    for (var i = 0; i < _bounces.length; i++) {
      final outerLeg = i == 0 || i == _bounces.length - 1;
      final choices = (outerLeg ? farWalls : walls).toList()..remove(previous);
      // Change the opening sequence and keep rebounds clear of the home corner.
      if (i == 1) choices.remove(_secondWall);
      final wall = choices[_random.nextInt(choices.length)];
      if (i == 1) _secondWall = wall;
      final along = farWalls.contains(wall)
          ? _random.nextDouble() * 1.2 - .6
          : _random.nextDouble() * .8 - .2;
      route.add(
        wall.x == 0 ? Alignment(along, wall.y) : Alignment(wall.x, along),
      );
      previous = wall;
    }
    return route;
  }

  @override
  void dispose() {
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
          IgnorePointer(
            child: ExcludeSemantics(
              child: LayoutBuilder(builder: _buildFlight),
            ),
          ),
      ],
    );
  }

  Widget _buildFlight(BuildContext context, BoxConstraints constraints) {
    final size = constraints.biggest;
    final padding = MediaQuery.paddingOf(context);
    final bar = AppBarTheme.of(context);
    final menu = Offset(
      padding.left + (bar.leadingWidth ?? kToolbarHeight) / 2,
      padding.top + (bar.toolbarHeight ?? kToolbarHeight) / 2,
    );
    final openPath = _Flight(_home, size, _route, _home);
    final closedPath = _Flight(_home, size, _route, menu);
    return AnimatedBuilder(
      animation: _spin,
      builder: (context, child) {
        final t = _spin.value;
        final flight = _flying ? t : 0.0;
        final closed = _buttonKey.currentContext == null;
        final path = closed ? closedPath : openPath;
        final heat = (_taps.length - 1) / 6 * (1 - t);
        final center = path.position(flight);
        final dive = closed
            ? const Interval(_land, 1, curve: Curves.easeIn).transform(flight)
            : 0.0;
        final scale = path.scale(flight) * (1 - dive);
        return CustomPaint(
          painter: _Trail(path, center, flight, heat),
          child: Align(
            alignment: Alignment.topLeft,
            child: Transform(
              transform: Matrix4.translationValues(center.dx, center.dy, 0)
                ..scaleByDouble(scale.dx, scale.dy, 1, 1)
                ..rotateZ(_turns(t) * 2 * math.pi)
                ..translateByDouble(-9, -9, 0, 1),
              child: child,
            ),
          ),
        );
      },
      child: _logo,
    );
  }
}

// One shared timeline keeps the trail, impacts and icon together at any frame rate.
double _rebound(double t) {
  final u = ((t - _land) / (1 - _land)).clamp(0.0, 1.0);
  return math.sin(u * 4 * math.pi) * math.pow(1 - u, 3);
}

class _Flight {
  _Flight(this.home, Size size, this.route, this.target) {
    final bounds = (Offset.zero & size).deflate(22);
    stops = [
      (_launch, home),
      for (final (i, hit) in route.indexed)
        (_bounces[i], hit.withinRect(bounds)),
      (_land, target),
    ];
  }

  final List<Alignment> route;
  final Offset home;
  final Offset target;
  late final List<(double, Offset)> stops;

  Offset position(double t) {
    if (t <= _launch) return home;
    if (t >= _land) return target - const Offset(13, 7) * _rebound(t);
    for (var i = 1; i < stops.length; i++) {
      final (end, to) = stops[i];
      if (t > end) continue;
      final (start, from) = stops[i - 1];
      var u = (t - start) / (end - start);
      if (i == 1) u += .4 * u * (1 - u);
      if (end == _land) u = u * u * (2.7 - 1.7 * u);
      // Bend each leg under gravity. The last turn sweeps up toward the logo.
      final bend = end == _land
          ? Offset(-(from.dx - target.dx) * .18, (from.dy - target.dy) * .19)
          : Offset(0, -(to.dy - from.dy).abs() * .2);
      return Offset.lerp(from, to, u)! + bend * (4 * u * (1 - u));
    }
    return home;
  }

  Offset scale(double t) {
    if (t <= _launch) {
      final squeeze = math.sin(math.pi * t / _launch);
      return Offset(1 + .22 * squeeze, 1 - .32 * squeeze);
    }
    final grow = ((t - _launch) / .09).clamp(0.0, 1.0);
    final shrink = ((_land - t) / .15).clamp(0.0, 1.0);
    final size = 1 + 1.65 * Curves.easeOut.transform(grow) * shrink;
    var squash = .28 * _rebound(t);
    for (var i = 1; i < stops.length - 1; i++) {
      final distance = (t - stops[i].$1).abs() / .024;
      if (distance < 1) {
        final sideWall = route[i - 1].x.abs() == 1;
        squash = (sideWall ? -.27 : .27) * (1 - distance) * (1 - distance);
      }
    }
    return Offset(size * (1 + squash), size * (1 - squash));
  }
}

class _Trail extends CustomPainter {
  const _Trail(this.path, this.center, this.flight, this.heat);

  final _Flight path;
  final Offset center;
  final double flight;
  final double heat;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    if (flight > _launch && flight < _land + .04) {
      var previous = path.position(flight - .04);
      for (var i = 1; i <= 32; i++) {
        final strength =
            i / 32 * ((_land + .04 - flight) / .04).clamp(0.0, 1.0);
        final point = path.position(flight - .04 + i * .04 / 32);
        paint.color = _gold.withValues(alpha: .16 * strength);
        paint.strokeWidth = 18 * strength;
        canvas.drawLine(previous, point, paint);
        paint.color = _gold.withValues(alpha: .82 * strength);
        paint.strokeWidth = 5 * strength;
        canvas.drawLine(previous, point, paint);
        previous = point;
      }
    }
    if (heat <= 0) return;
    paint.color = _gold.withValues(alpha: heat * .45);
    paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawCircle(center, flight > _launch ? 22 : 14, paint);
    paint.maskFilter = null;
    paint.strokeWidth = 2;
    for (final (time, origin) in path.stops) {
      final age = (flight - time) / .09;
      if (age < 0 || age >= 1) continue;
      for (var i = 0; i < 16; i++) {
        final ray = Offset.fromDirection(i * 2.4, 32 + 11.0 * (i % 5));
        final tip =
            origin + ray * (age * (2 - age)) + Offset(0, 32 * age * age);
        paint.color = _gold.withValues(alpha: 1 - age);
        canvas.drawLine(tip, tip - ray * (.18 * (1 - age)), paint);
      }
    }
    if (flight > _launch) return;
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
