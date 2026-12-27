import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'look.dart';

const _sky = <(double, Color, Color)>[
  (0, Color(0xFF060A1E), Color(0xFF1A2452)),
  (4.8, Color(0xFF10173F), Color(0xFF4A3B72)),
  (6, Color(0xFF454C88), Color(0xFFF0936B)),
  (7, Color(0xFF93B5DE), Color(0xFFFFD0A0)),
  (9, Color(0xFF8AC3F5), Color(0xFFD6EDFF)),
  (13, Color(0xFF72B8F7), Color(0xFFC8E8FF)),
  (15, Color(0xFF7AB8F2), Color(0xFFDDECF8)),
  (16.2, Color(0xFF93B4E2), Color(0xFFFFDDB4)),
  (17, Color(0xFFA9A0D0), Color(0xFFFFC080)),
  (18, Color(0xFF55398A), Color(0xFFFF7A4F)),
  (19, Color(0xFF33256A), Color(0xFFD9566A)),
  (20.2, Color(0xFF1B1A4E), Color(0xFF6B3F7C)),
  (21.5, Color(0xFF0C1233), Color(0xFF2A2A5E)),
  (24, Color(0xFF060A1E), Color(0xFF1A2452)),
];

/// The colour at the top and bottom of the sky at an hour of the day.
(Color, Color) skyAt(double hour) {
  final h = hour.clamp(0.0, 24.0);
  for (var i = 1; i < _sky.length; i++) {
    final (to, top, bottom) = _sky[i];
    if (h > to) continue;
    final (from, top0, bottom0) = _sky[i - 1];
    final t = (h - from) / (to - from);
    return (Color.lerp(top0, top, t)!, Color.lerp(bottom0, bottom, t)!);
  }
  return (_sky.last.$2, _sky.last.$3);
}

/// Text on the sky: whichever of near-black or white reads better there.
Color inkOnSky(double hour) {
  final (top, bottom) = skyAt(hour);
  return Color.lerp(top, bottom, 0.25)!.computeLuminance() > 0.19 ? const Color(0xFF0B1020) : Colors.white;
}

bool isDark(double hour) => hour < 6 || hour > 18.1;
double hourOf(DateTime t) => t.hour + t.minute / 60 + t.second / 3600;

/// A reminder's mark on the path.
class Mark {
  const Mark(this.hour, {this.done = false, this.late = false, this.important = false});
  final double hour;
  final bool done;
  final bool late;
  final bool important;
}

/// Where the day's line runs inside a given size.
class SunPath {
  SunPath(this.size, {required this.top, required this.depth, this.margin = 26});
  final Size size;

  /// Space kept clear above the noon point.
  final double top;

  /// Height of the ground below the horizon.
  final double depth;
  final double margin;

  double get horizon => size.height - depth;
  double x(double hour) => margin + hour / 24 * (size.width - 2 * margin);
  double hoursFor(double dx) => dx / (size.width - 2 * margin) * 24;
  Offset at(double hour) {
    final height = max(1.0, min(horizon - top, size.width * 0.42));
    final low = max(1.0, depth - 26);
    final rise = sin((hour - 6) / 12 * pi) * height;
    // Below the horizon the curve levels off, leaving at the same slope so there's no kink.
    return Offset(x(hour), horizon - (rise > 0 ? rise : low * (exp(rise / low) - 1)));
  }
}

class SkyPainter extends CustomPainter {
  SkyPainter({
    required this.hour,
    required this.ground,
    required this.top,
    this.depth = 74,
    this.now,
    this.marks = const [],
    this.line = 1,
    this.pulse = 0,
    this.sunVisible = true,
    this.labels = const ['6 am', 'Noon', '6 pm'],
  });

  final double hour;
  final Color ground;
  final double top;
  final double depth;

  /// The real time, shown as a small tick when the sun has been moved away from it.
  final double? now;
  final List<Mark> marks;

  /// How visible the path is, from 0 to 1.
  final double line;

  /// How loud the voice is, from 0 to 1. The sun swells with it.
  final double pulse;
  final bool sunVisible;
  final List<String> labels;

  static final _stars = () {
    final random = Random(7);
    return [for (var i = 0; i < 70; i++) (random.nextDouble(), random.nextDouble(), 0.4 + random.nextDouble() * 1.1)];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final path = SunPath(size, top: top, depth: depth);
    final (skyTop, skyBottom) = skyAt(hour);
    final area = Offset.zero & size;
    canvas.clipRect(area);
    canvas.drawRect(area, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, path.horizon + 10), [skyTop, skyBottom]));

    final night = hour < 12 ? (1 - (hour - 4.5) / 1.5).clamp(0.0, 1.0) : ((hour - 19) / 1.8).clamp(0.0, 1.0);
    if (night > 0) {
      for (final (x, y, r) in _stars) {
        canvas.drawCircle(Offset(x * size.width, y * path.horizon), r, Paint()..color = Colors.white.withValues(alpha: night * (1 - y * 0.7) * 0.85));
      }
    }

    final sun = path.at(hour);
    final up = ((path.horizon - sun.dy) / 26 + 1.1).clamp(0.0, 1.0);
    if (sunVisible) {
      final reach = 130.0 + pulse * 70;
      final glow = Color.lerp(const Color(0xFF8FA5FF), const Color(0xFFFFE2A0), up)!;
      canvas.drawCircle(sun, reach, Paint()..shader = ui.Gradient.radial(sun, reach, [glow.withValues(alpha: 0.25 + 0.4 * up), glow.withValues(alpha: 0)]));
    }

    _hill(canvas, size, path.horizon - 13, 9, 1.9, 0.6, Color.lerp(skyBottom, ground, 0.55)!);
    _hill(canvas, size, path.horizon, 5, 1.3, 3.4, ground);

    if (line > 0) {
      final light = ground.computeLuminance() > 0.4;
      final below = light ? const Color(0xFF0B1020) : Colors.white;
      final above = inkOnSky(hour);
      for (final behind in [true, false]) {
        final curve = Path();
        final from = behind ? 0.0 : hour;
        final to = behind ? hour : 24.0;
        for (var h = from; h <= to; h += 0.1) {
          final p = path.at(h);
          h == from ? curve.moveTo(p.dx, p.dy) : curve.lineTo(p.dx, p.dy);
        }
        final alpha = (behind ? 0.75 : 0.28) * line;
        canvas.drawPath(
          curve,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round
            ..shader = ui.Gradient.linear(Offset(0, path.horizon - 6), Offset(0, path.horizon + 6), [above.withValues(alpha: alpha), below.withValues(alpha: alpha)]),
        );
      }

      for (final (i, h) in [6.0, 12.0, 18.0].indexed) {
        final text = TextPainter(
          text: TextSpan(text: labels[i], style: Type.small.copyWith(fontSize: 12.5, color: below.withValues(alpha: 0.68 * line))),
          textDirection: TextDirection.ltr,
        )..layout();
        final dx = switch (i) { 0 => 14.0, 1 => -text.width / 2, _ => -text.width - 14 };
        text.paint(canvas, Offset(path.x(h) + dx, path.horizon + 14));
      }

      if (now != null) {
        final p = path.at(now!);
        canvas.drawCircle(p, 6, Paint()..color = (p.dy > path.horizon ? below : above).withValues(alpha: line * 0.9)..style = PaintingStyle.stroke..strokeWidth = 2);
      }

      final used = <int, int>{};
      for (final m in marks) {
        final slot = (m.hour * 3).round();
        final stack = used.update(slot, (n) => n + 1, ifAbsent: () => 0);
        final p = path.at(m.hour).translate(0, -stack * 13.0);
        final under = p.dy > path.horizon;
        final base = under ? below : above;
        if (m.done) {
          canvas.drawCircle(p, 4, Paint()..color = base.withValues(alpha: 0.45 * line));
          continue;
        }
        if (m.late) canvas.drawCircle(p, 9.5, Paint()..color = base.withValues(alpha: line));
        canvas.drawCircle(p, 8.5, Paint()..color = (under ? ground : Color.lerp(skyTop, skyBottom, p.dy / path.horizon)!).withValues(alpha: line));
        canvas.drawCircle(p, m.important ? 7 : 5.5, Paint()..color = (m.late ? (light && under ? Ground.day.late : const Color(0xFFE5402A)) : base).withValues(alpha: line));
      }
    }

    if (sunVisible) {
      final r = 19.0 + pulse * 9;
      final disc = Color.lerp(const Color(0xFFE9EDFF), sunColor, up)!;
      canvas.drawCircle(sun, r + 5, Paint()..color = disc.withValues(alpha: 0.28));
      canvas.drawCircle(sun, r, Paint()..color = disc);
      if (up < 1) {
        // Below the horizon the disc turns into a moon.
        final craters = Paint()..color = const Color(0xFFB7C0E6).withValues(alpha: 1 - up);
        canvas.drawCircle(sun.translate(-6, -4), 4.5, craters);
        canvas.drawCircle(sun.translate(5, 6), 3.2, craters);
        canvas.drawCircle(sun.translate(7, -6), 2, craters);
      }
    }
  }

  void _hill(Canvas canvas, Size size, double y, double height, double waves, double shift, Color color) {
    final hill = Path()..moveTo(0, size.height + 1);
    for (var x = 0.0; x <= size.width + 6; x += 6) {
      hill.lineTo(x, y + sin(x / size.width * waves * 2 * pi + shift) * height);
    }
    hill.lineTo(size.width + 6, size.height + 1);
    canvas.drawPath(hill..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(SkyPainter old) =>
      old.hour != hour || old.ground != ground || old.line != line || old.pulse != pulse || old.marks != marks || old.now != now || old.top != top || old.depth != depth || old.sunVisible != sunVisible;
}

List<String> skyLabels(BuildContext context) =>
    MediaQuery.alwaysUse24HourFormatOf(context) ? const ['06:00', '12:00', '18:00'] : const ['6 am', 'Noon', '6 pm'];

/// Drag anywhere to move the sun, in five-minute steps you can feel. Tap to send it somewhere.
class SunDrag extends StatefulWidget {
  const SunDrag({super.key, required this.hour, required this.onChanged, this.onStart, this.onEnd, required this.child});

  final double hour;
  final ValueChanged<double> onChanged;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;
  final Widget child;

  @override
  State<SunDrag> createState() => _SunDragState();
}

class _SunDragState extends State<SunDrag> {
  double _exact = 0;
  int _step = 0;

  void _move(double to) {
    _exact = to.clamp(0.0, 23 + 55 / 60);
    final step = (_exact * 12).round();
    if (step == _step) return;
    // A light tick for each step and a firmer one on the hour.
    if (step ~/ 12 != _step ~/ 12) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    _step = step;
    widget.onChanged(step / 12);
  }

  @override
  Widget build(BuildContext context) {
    String say(double h) => clock(context, DateTime(2000, 1, 1, 0, (h.clamp(0, 23.99) * 60).round()));
    return LayoutBuilder(builder: (context, box) {
      final path = SunPath(box.biggest, top: 0, depth: 0);
      return Semantics(
        slider: true,
        label: 'Time of day',
        value: say(widget.hour),
        increasedValue: say(widget.hour + 0.25),
        decreasedValue: say(widget.hour - 0.25),
        onIncrease: () => widget.onChanged(min(23.75, ((widget.hour * 4).floor() + 1) / 4)),
        onDecrease: () => widget.onChanged(max(0, ((widget.hour * 4).ceil() - 1) / 4)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (_) {
            _exact = widget.hour;
            _step = (_exact * 12).round();
            widget.onStart?.call();
          },
          onHorizontalDragUpdate: (d) => _move(_exact + path.hoursFor(d.delta.dx)),
          onHorizontalDragEnd: (_) => widget.onEnd?.call(),
          onTapUp: (d) {
            widget.onStart?.call();
            _step = -1;
            _move(path.hoursFor(d.localPosition.dx - path.margin));
            widget.onEnd?.call();
          },
          child: widget.child,
        ),
      );
    });
  }
}
