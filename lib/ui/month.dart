import 'package:flutter/material.dart';

import '../main.dart';
import '../model/reminder.dart';
import 'look.dart';
import 'parts.dart';

/// Months to scroll through. Darker days have more on them. Daily habits aren't counted, or every day would look busy.
class MonthPage extends StatelessWidget {
  const MonthPage({super.key, required this.start, this.choosing = false});
  final DateTime start;

  /// Picking a date for a reminder, so days that have gone can't be chosen.
  final bool choosing;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final store = Kit.of(context).store;
    final now = store.clock();
    final back = choosing ? 0 : 12;
    final center = GlobalKey();
    final startAt = (start.year - now.year) * 12 + start.month - now.month;
    Widget month(int offset) => _Month(first: DateTime(now.year, now.month + offset), now: now, selected: start, choosing: choosing);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 6),
            child: Row(children: [
              RoundButton(Icons.close_rounded, label: 'Close', onTap: () => Navigator.pop(context)),
              const SizedBox(width: 6),
              Expanded(child: Semantics(header: true, child: Text(choosing ? 'Pick a date' : 'Calendar', style: Type.title.copyWith(fontSize: 26, color: g.ink)))),
              if (!choosing) TextLink('Today', onTap: () => Navigator.pop(context, dayOf(now))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [for (final d in weekdayNames) Expanded(child: Text(d.substring(0, 1), semanticsLabel: d, textAlign: TextAlign.center, style: Type.small.copyWith(color: g.faint)))]),
          ),
          Expanded(
            child: CustomScrollView(
              center: center,
              slivers: [
                SliverList.builder(itemCount: startAt + back < 0 ? 0 : startAt + back, itemBuilder: (_, i) => month(startAt - 1 - i)),
                SliverList.builder(key: center, itemCount: 36, itemBuilder: (_, i) => month(startAt + i)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _Month extends StatelessWidget {
  const _Month({required this.first, required this.now, required this.selected, required this.choosing});
  final DateTime first;
  final DateTime now;
  final DateTime selected;
  final bool choosing;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final store = Kit.of(context).store;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final blanks = first.weekday - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Text('${monthNames[first.month - 1]}${first.year == now.year ? '' : ' ${first.year}'}', style: Type.heading.copyWith(color: g.ink)),
        ),
        for (var week = 0; week * 7 < blanks + days; week++)
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Builder(builder: (context) {
                  final n = week * 7 + i - blanks + 1;
                  if (n < 1 || n > days) return const SizedBox(height: 54);
                  final day = DateTime(first.year, first.month, n);
                  final gone = day.isBefore(dayOf(now));
                  final count = gone
                      ? store.all.fold(0, (sum, r) => r.deleted ? sum : sum + r.done.where((d) => sameDay(d, day)).length)
                      : store.open.where((r) => !r.routine && r.on(day).isNotEmpty).length;
                  final on = sameDay(day, selected);
                  final off = choosing && gone;
                  final fill = on ? g.ink : Color.lerp(g.base, g.ink, count == 0 ? 0 : 0.07 + 0.05 * count.clamp(1, 4))!;
                  return Press(
                    onTap: off ? null : () => Navigator.pop(context, day),
                    selected: on,
                    label: '$n ${monthNames[first.month - 1]}, $count ${gone ? 'done' : count == 1 ? 'reminder' : 'reminders'}',
                    child: Container(
                      height: 50,
                      margin: const EdgeInsets.all(2),
                      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(12), border: sameDay(day, now) && !on ? Border.all(color: g.ink, width: 2) : null),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('$n', style: Type.strong.copyWith(height: 1.1, color: on ? g.base : gone ? g.faint : g.ink)),
                        if (count > 0) Text('$count', style: Type.small.copyWith(fontSize: 11.5, height: 1.2, color: on ? g.base : g.faint)),
                      ]),
                    ),
                  );
                }),
              ),
          ]),
      ]),
    );
  }
}
