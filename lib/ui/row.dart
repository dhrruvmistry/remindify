import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../model/reminder.dart';
import 'look.dart';
import 'parts.dart';

/// One reminder. Tap the circle or swipe right to finish it, swipe left to move it, tap to change it.
class ReminderRow extends StatefulWidget {
  const ReminderRow({super.key, required this.reminder, required this.now, this.at, this.showDay = false, required this.onDone, required this.onLater, required this.onOpen});
  final Reminder reminder;
  final DateTime? at;
  final DateTime now;
  final bool showDay;
  final VoidCallback onDone;
  final VoidCallback onLater;
  final VoidCallback onOpen;

  @override
  State<ReminderRow> createState() => _ReminderRowState();
}

class _ReminderRowState extends State<ReminderRow> with SingleTickerProviderStateMixin {
  late final _tick = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_tick.isAnimating) return;
    HapticFeedback.lightImpact();
    if (!MediaQuery.disableAnimationsOf(context)) await _tick.forward(from: 0);
    if (!mounted) return;
    widget.onDone();
    _tick.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final r = widget.reminder;
    final late = widget.at != null && widget.at!.isBefore(widget.now);
    final left = r.steps.where((s) => !s.done).length;
    final details = [
      if (r.snoozedTo != null && widget.at == r.snoozedTo) 'Snoozed',
      if (r.repeat != null) r.repeat!.label,
      if (r.place != null) r.place!.label,
      if (r.steps.isNotEmpty) left == 0 ? 'All steps done' : '$left ${left == 1 ? 'step' : 'steps'} left',
      if (r.list != null) r.list!,
    ].join(', ');
    final time = widget.at == null ? null : clock(context, widget.at!);
    final day = widget.at == null || !widget.showDay || sameDay(widget.at!, widget.now) ? null : dayName(widget.at!, widget.now);

    Widget behind(Color color, Color ink, IconData icon, String text, Alignment side) => Container(
          color: color,
          alignment: side,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: ink), const SizedBox(width: 8), Text(text, style: Type.strong.copyWith(color: ink))]),
        );

    return Dismissible(
      key: ValueKey('swipe${widget.key}'),
      background: behind(const Color(0xFF14714A), Colors.white, Icons.check_rounded, 'Done', Alignment.centerLeft),
      secondaryBackground: behind(sunColor, Ground.day.ink, Icons.snooze_rounded, 'Later', Alignment.centerRight),
      dismissThresholds: const {DismissDirection.startToEnd: 0.3, DismissDirection.endToStart: 0.25},
      confirmDismiss: (way) async {
        // The row stays put; the change itself moves or removes it.
        way == DismissDirection.startToEnd ? _finish() : widget.onLater();
        return false;
      },
      child: ColoredBox(
        color: g.base,
        child: Semantics(
          button: true,
          label: [r.title, if (r.important) 'important', ?day, ?time, if (late) 'late', if (details.isNotEmpty) details].join(', '),
          onTap: widget.onOpen,
          customSemanticsActions: {
            const CustomSemanticsAction(label: 'Done'): _finish,
            const CustomSemanticsAction(label: 'Later'): widget.onLater,
          },
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpen,
              onLongPress: widget.onLater,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 20),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _finish,
                    child: SizedBox(
                      width: 52,
                      height: 56,
                      child: AnimatedBuilder(
                        animation: _tick,
                        builder: (context, _) => CustomPaint(painter: _CirclePainter(_tick.value, late ? g.late : g.ink, g.base, r.important)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        AnimatedBuilder(
                          animation: _tick,
                          builder: (context, _) => Text(r.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: Type.strong.copyWith(color: Color.lerp(g.ink, g.faint, _tick.value), decoration: _tick.value > 0.5 ? TextDecoration.lineThrough : null)),
                        ),
                        if (details.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(details, maxLines: 2, overflow: TextOverflow.ellipsis, style: Type.small.copyWith(color: g.faint))),
                        if (r.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(r.note, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.small.copyWith(color: g.faint))),
                      ]),
                    ),
                  ),
                  if (time != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16, left: 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(time, style: Type.strong.copyWith(color: late ? g.late : g.ink)),
                        if (day != null) Text(day, style: Type.small.copyWith(color: late ? g.late : g.faint)),
                      ]),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The circle fills like a small sun, then the tick draws itself.
class _CirclePainter extends CustomPainter {
  _CirclePainter(this.t, this.color, this.base, this.important);
  final double t;
  final Color color;
  final Color base;
  final bool important;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, 27);
    const r = 12.0;
    if (important) canvas.drawCircle(c, r, Paint()..color = sunColor.withValues(alpha: 0.45));
    canvas.drawCircle(c, r, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2.2);
    if (t == 0) return;
    canvas.drawCircle(c, r * Curves.easeOutBack.transform((t / 0.55).clamp(0, 1)), Paint()..color = color);
    final draw = ((t - 0.4) / 0.45).clamp(0.0, 1.0);
    if (draw == 0) return;
    final tick = Path()..moveTo(c.dx - 5.2, c.dy + 0.3)..lineTo(c.dx - 1.5, c.dy + 4)..lineTo(c.dx + 5.4, c.dy - 3.8);
    final metric = tick.computeMetrics().first;
    canvas.drawPath(metric.extractPath(0, metric.length * draw), Paint()..color = base..style = PaintingStyle.stroke..strokeWidth = 2.6..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_CirclePainter old) => old.t != t || old.color != color || old.base != base || old.important != important;
}

class DoneRow extends StatelessWidget {
  const DoneRow({super.key, required this.title, required this.at, this.onUndo});
  final String title;
  final DateTime at;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Row(children: [
        Icon(Icons.check_rounded, color: g.faint, size: 22),
        const SizedBox(width: 18),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.body.copyWith(color: g.faint))),
        if (onUndo != null)
          Press(
            onTap: onUndo,
            label: 'Put back $title',
            child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.undo_rounded, size: 21, color: g.ink)),
          )
        else
          const SizedBox(height: 44),
        Text(clock(context, at), style: Type.small.copyWith(color: g.faint)),
      ]),
    );
  }
}

/// Ready-made times to move something to.
Future<DateTime?> pickSnooze(BuildContext context, Reminder r, DateTime now) {
  DateTime on(int days, int hour) => DateTime(now.year, now.month, now.day + days, hour);
  DateTime after(int minutes) {
    final t = now.add(Duration(minutes: minutes));
    return DateTime(t.year, t.month, t.day, t.hour, t.minute);
  }

  final options = <(String, IconData, DateTime)>[
    ('In 10 minutes', Icons.timer_outlined, after(10)),
    ('In an hour', Icons.hourglass_bottom_rounded, after(60)),
    if (now.hour < 17) ('This evening', Icons.wb_twilight_rounded, on(0, 18)),
    ('Tomorrow morning', Icons.wb_sunny_outlined, on(1, 9)),
    if (now.weekday < 5) ('Saturday', Icons.weekend_outlined, on(6 - now.weekday, 10)),
    if (now.weekday != 7) ('Monday', Icons.work_outline_rounded, on(8 - now.weekday, 9)),
  ];
  return openSheet<DateTime>(
    context,
    title: 'Move to later',
    builder: (context) => Column(children: [
      for (final (name, icon, time) in options)
        SheetRow(name, icon: icon, trailing: Text(sameDay(time, now) ? clock(context, time) : '${weekdayNames[time.weekday - 1].substring(0, 3)} ${clock(context, time)}', style: Type.small.copyWith(color: Ground.of(context).faint)), onTap: () => Navigator.pop(context, time)),
    ]),
  );
}
