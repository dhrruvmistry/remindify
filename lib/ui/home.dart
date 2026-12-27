import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../main.dart';
import '../model/reminder.dart';
import 'compose.dart';
import 'look.dart';
import 'month.dart';
import 'parts.dart';
import 'row.dart';
import 'search.dart';
import 'sky.dart';
import 'you.dart';

/// A day: the sky above, its reminders on the ground below.
class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => HomeState();
}

class HomeState extends State<Home> with SingleTickerProviderStateMixin {
  late final Store _store = Kit.of(context).store;
  late DateTime _now = _store.clock();
  late DateTime _day = dayOf(_now);
  late final Timer _timer;

  /// Where the sun has been dragged to. Null while it follows the clock.
  final _moved = ValueNotifier<double?>(null);
  final _dark = ValueNotifier<bool?>(null);
  late final _travel = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  double _from = 0;
  double? _to;
  String? _list;
  bool _showDone = false;
  bool _started = false;

  bool get _isToday => sameDay(_day, _now);
  double get _rest => _isToday ? hourOf(_now) : 9;

  double get _hour {
    if (_travel.isAnimating) return _from + ((_to ?? _rest) - _from) * Curves.easeInOutCubic.transform(_travel.value);
    return _moved.value ?? _rest;
  }

  @override
  void initState() {
    super.initState();
    _travel.addListener(_shade);
    _moved.addListener(_shade);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _tickClock());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Opening the app: the sun travels from midnight to now.
    _run(0);
  }

  @override
  void dispose() {
    _timer.cancel();
    _travel.dispose();
    _moved.dispose();
    _dark.dispose();
    super.dispose();
  }

  void _shade() => _dark.value = isDark(_hour);

  void _tickClock() {
    final now = _store.clock();
    if (now.minute == _now.minute && sameDay(now, _now)) return;
    setState(() {
      // Left open past midnight: move on to the new day.
      if (_isToday) _day = dayOf(now);
      _now = now;
    });
    _shade();
  }

  void _run(double from, {double? to}) {
    if (MediaQuery.disableAnimationsOf(context)) return _shade();
    _from = from;
    _to = to;
    _travel.forward(from: 0).then((_) => _shade());
  }

  void _backToNow() {
    HapticFeedback.lightImpact();
    final from = _hour;
    _moved.value = null;
    _run(from);
  }

  void _show(DateTime day) {
    if (sameDay(day, _day)) return;
    HapticFeedback.selectionClick();
    final from = _hour;
    setState(() {
      _day = dayOf(day);
      _moved.value = null;
      _showDone = false;
    });
    _run(from);
  }

  DateTime? get _movedTime {
    final h = _moved.value;
    return h == null ? null : DateTime(_day.year, _day.month, _day.day, 0, (h * 60).round());
  }

  Future<void> compose({Reminder? edit, bool listen = false}) async {
    DateTime? due = _movedTime;
    if (edit == null && due == null && !_isToday) due = DateTime(_day.year, _day.month, _day.day, 9);
    final saved = await Navigator.of(context).push<Reminder>(composeRoute(Compose(edit: edit, due: due, list: _list, listen: listen)));
    if (saved == null || !mounted) return;
    if (_moved.value != null) _backToNow();
    if (saved.deleted) {
      toast(context, 'Deleted ${saved.title}', undo: () => _store.put(edit!));
    } else if (edit == null) {
      final at = saved.due;
      toast(context, at != null ? 'Set for ${whenText(context, at, _store.clock())}' : saved.place != null ? 'Set for ${saved.place!.leaving ? 'leaving' : 'arriving at'} ${saved.place!.name}' : 'Saved', undo: () => _store.delete(saved));
    }
  }

  void openReminder(String id) {
    final r = _store.find(id);
    if (r == null || r.deleted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    compose(edit: r);
  }

  void _ticked(Reminder r) {
    HapticFeedback.mediumImpact();
    _store.tick(r);
    final next = _store.find(r.id)!;
    toast(context, next.open && next.due != null ? 'Done. Back ${whenText(context, next.due!, _now)}' : 'Done: ${r.title}', undo: () => _store.put(r));
  }

  Future<void> _later(Reminder r) async {
    final to = await pickSnooze(context, r, _store.clock());
    if (to == null || !mounted) return;
    _store.snooze(r, to);
    toast(context, 'Moved to ${whenText(context, to, _store.clock())}', undo: () => _store.put(r));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _store,
        builder: (context, _) => ValueListenableBuilder(
          valueListenable: _dark,
          builder: (context, dark, _) => AnimatedTheme(
            duration: const Duration(milliseconds: 380),
            data: themeFor((dark ?? isDark(_hour)) ? Ground.night : Ground.day),
            child: Builder(builder: _page),
          ),
        ),
      );

  Widget _page(BuildContext context) {
    final g = Ground.of(context);
    final pad = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    bool wanted(Reminder r) => _list == null || r.list == _list;
    final open = _store.open.where(wanted).toList();

    final today = <(DateTime, Reminder)>[];
    final late = <Reminder>[];
    for (final r in open) {
      if (_isToday && r.rings != null && r.rings!.isBefore(_now)) {
        late.add(r);
        // A late repeat can also have a time still to come today.
        for (final t in r.on(_day)) {
          if (t.isAfter(_now)) today.add((t, r));
        }
        continue;
      }
      for (final t in r.on(_day)) {
        today.add((t, r));
      }
    }
    today.sort((a, b) => a.$1.compareTo(b.$1));
    late.sort((a, b) => a.rings!.compareTo(b.rings!));
    final done = [
      for (final r in _store.all.where((r) => !r.deleted && wanted(r)))
        for (final d in r.done) if (sameDay(d, _day)) (d, r),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final places = _isToday ? [for (final r in open) if (r.due == null && r.place != null) r] : <Reminder>[];
    final anytime = _isToday ? [for (final r in open) if (r.due == null && r.place == null) r] : <Reminder>[];
    final soon = <(DateTime, Reminder)>[];
    if (_isToday) {
      for (var i = 1; i <= 7; i++) {
        final day = DateTime(_day.year, _day.month, _day.day + i);
        // Daily habits would drown everything else, so they stay on their own day.
        for (final r in open.where((r) => !r.routine)) {
          final times = r.on(day);
          if (times.isNotEmpty) soon.add((times.first, r));
        }
      }
      soon.sort((a, b) => a.$1.compareTo(b.$1));
    }
    final stale = _store.overdueBefore(_now).where(wanted).toList();
    final marks = [
      for (final (d, _) in done) Mark(hourOf(d), done: true),
      for (final r in late) if (sameDay(r.rings!, _day)) Mark(hourOf(r.rings!), late: true, important: r.important),
      for (final (t, r) in today) Mark(hourOf(t), important: r.important),
    ];

    Widget heading(String text, {Widget? action}) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 2),
          child: Row(children: [Expanded(child: Semantics(header: true, child: Text(text, style: Type.heading.copyWith(color: g.ink)))), ?action]),
        );
    Widget row(Reminder r, {DateTime? at, bool day = false, String group = ''}) => ReminderRow(
          key: ValueKey('$group${r.id}${at?.toIso8601String()}'),
          reminder: r,
          at: at,
          now: _now,
          showDay: day,
          onDone: () => _ticked(r),
          onLater: () => _later(r),
          onOpen: () => compose(edit: r),
        );
    final nothing = today.isEmpty && late.isEmpty && places.isEmpty && anytime.isEmpty;
    final lists = _store.lists;

    return ValueListenableBuilder(
      valueListenable: _moved,
      builder: (context, moved, content) => AnnotatedRegion(
        value: (inkOnSky(_hour) == Colors.white ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark),
        child: Scaffold(
          body: content,
          bottomNavigationBar: _bottom(context, g, pad),
        ),
      ),
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _SkyHeader(
              tall: pad.top + (max(330, size.height * 0.43) + (scale - 1) * 90).roundToDouble(),
              short: pad.top + 62,
              builder: (context, shrink) => _skyArea(context, shrink, pad.top, marks, today, late, scale),
            ),
          ),
          SliverToBoxAdapter(child: WeekStrip(store: _store, day: _day, today: _now, onPick: _show)),
          if (lists.isNotEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44 * max(1, scale * 0.9) + 14,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  children: [
                    Pill('All', on: _list == null, onTap: () => setState(() => _list = null)),
                    for (final l in {...lists, ?_list}) ...[const SizedBox(width: 8), Pill(l, on: _list == l, onTap: () => setState(() => _list = _list == l ? null : l))],
                  ],
                ),
              ),
            ),
          if (late.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: heading(
                'Late',
                action: stale.isEmpty
                    ? null
                    : TextLink('Move to today', onTap: () {
                        _store.moveToToday(stale);
                        HapticFeedback.mediumImpact();
                        toast(context, stale.length == 1 ? 'Moved to today' : 'Moved ${stale.length} to today', undo: () => _store.putAll(stale));
                      }),
              ),
            ),
            SliverList.list(children: [for (final r in late) row(r, at: r.rings, day: true, group: 'late')]),
          ],
          if (today.isNotEmpty) ...[
            SliverToBoxAdapter(child: heading(late.isNotEmpty ? 'Still to come' : _isToday ? 'Today' : dayName(_day, _now))),
            SliverList.list(children: [for (final (t, r) in today) row(r, at: t, group: 'day')]),
          ],
          if (nothing) SliverToBoxAdapter(child: _empty(g, done.isNotEmpty)),
          if (places.isNotEmpty) ...[
            SliverToBoxAdapter(child: heading('When you get there')),
            SliverList.list(children: [for (final r in places) row(r, group: 'place')]),
          ],
          if (anytime.isNotEmpty) ...[
            SliverToBoxAdapter(child: heading('Any time')),
            SliverList.list(children: [for (final r in anytime) row(r, group: 'any')]),
          ],
          if (soon.isNotEmpty) ...[
            SliverToBoxAdapter(child: heading('Next 7 days')),
            SliverList.list(children: [for (final (t, r) in soon) row(r, at: t, day: true, group: 'soon')]),
          ],
          if (done.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Press(
                onTap: () => setState(() => _showDone = !_showDone),
                child: heading('${done.length} done', action: AnimatedRotation(turns: _showDone ? 0.5 : 0, duration: const Duration(milliseconds: 200), child: Icon(Icons.expand_more_rounded, color: g.ink))),
              ),
            ),
            if (_showDone)
              SliverList.list(children: [
                for (final (t, r) in done)
                  DoneRow(title: r.title, at: t, onUndo: () => _store.put(r.copyWith(finished: false, done: [...r.done]..remove(t)))),
              ]),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  Widget _skyArea(BuildContext context, double shrink, double padTop, List<Mark> marks, List<(DateTime, Reminder)> today, List<Reminder> late, double scale) {
    return AnimatedBuilder(
      animation: Listenable.merge([_travel, _moved]),
      builder: (context, _) {
        final hour = _hour;
        final ink = inkOnSky(hour);
        final dragging = _moved.value != null;
        final at = _movedTime;
        final show = (1 - shrink * 2.2).clamp(0.0, 1.0);

        String under;
        if (dragging) {
          final near = [for (final (t, r) in today) if (t.difference(at!).inMinutes.abs() <= 25) (t, r)];
          under = near.isEmpty ? 'Nothing here yet' : near.map((n) => n.$2.title).join(', ');
        } else if (_isToday) {
          final next = today.isEmpty ? null : today.first;
          if (next != null) {
            final wait = next.$1.difference(_now) + const Duration(seconds: 59);
            under = '${next.$2.title} ${wait.inMinutes <= 90 ? until(wait) : 'at ${clock(context, next.$1)}'}';
          } else {
            under = late.isNotEmpty ? '${late.length} late, nothing else today' : 'Nothing left today';
          }
        } else {
          under = today.isEmpty ? 'Nothing planned' : '${today.length} ${today.length == 1 ? 'reminder' : 'reminders'}';
        }

        return SunDrag(
          hour: hour,
          onStart: () => _travel.stop(),
          onChanged: (h) => _moved.value = h,
          child: Stack(fit: StackFit.expand, children: [
            CustomPaint(
              painter: SkyPainter(
                hour: hour,
                ground: Ground.of(context).base,
                top: padTop + 134 + (scale - 1) * 80,
                depth: 74 * show + 6,
                now: dragging && _isToday ? hourOf(_now) : null,
                marks: marks,
                line: show,
                sunVisible: show > 0,
                labels: skyLabels(context),
              ),
            ),
            Positioned(
              left: 20,
              right: 8,
              top: padTop + 8,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(dragging ? clock(context, at!) : dayName(_day, _now), maxLines: 1, style: Type.display.copyWith(fontSize: 44 - 16 * shrink, color: ink)),
                    ),
                  ),
                ),
                RoundButton(Icons.search_rounded, label: 'Search', color: ink, onTap: () => _open(SearchPage(onEdit: (r) => compose(edit: r)))),
                RoundButton(Icons.calendar_today_rounded, label: 'Calendar', color: ink, onTap: () async {
                  final day = await Navigator.of(context).push<DateTime>(MaterialPageRoute(builder: (_) => MonthPage(start: _day), fullscreenDialog: true));
                  if (day != null && mounted) _show(day);
                }),
                RoundButton(Icons.person_rounded, label: 'You and settings', color: ink, onTap: () => _open(const YouPage())),
                ]),
                if (show > 0)
                  Opacity(
                    opacity: show,
                    child: Padding(padding: const EdgeInsets.only(top: 4, right: 12), child: Text(under, maxLines: 2, overflow: TextOverflow.ellipsis, style: Type.strong.copyWith(color: ink))),
                  ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  void _open(Widget page) => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Widget _bottom(BuildContext context, Ground g, EdgeInsets pad) {
    final at = _movedTime;
    final past = at != null && at.isBefore(_now);
    return Container(
      color: g.base,
      padding: EdgeInsets.fromLTRB(16, 10, 16, max(pad.bottom, 12)),
      child: Row(children: [
        Expanded(
          child: BigButton(
            at == null ? 'New reminder' : past ? 'That time has passed' : 'New at ${clock(context, at)}',
            onTap: past ? null : compose,
          ),
        ),
        const SizedBox(width: 10),
        Press(
          onTap: at == null ? () => compose(listen: true) : _backToNow,
          label: at == null ? 'Speak a reminder' : _isToday ? 'Back to now' : 'Put the sun back',
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(color: g.raised, borderRadius: BorderRadius.circular(14)),
            child: Icon(at == null ? Icons.mic_rounded : Icons.replay_rounded, color: g.ink, size: 26),
          ),
        ),
      ]),
    );
  }

  Widget _empty(Ground g, bool finished) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 30, 40, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(finished ? 'All done' : _isToday ? 'A clear day' : 'Nothing planned', style: Type.heading.copyWith(color: g.ink)),
          const SizedBox(height: 6),
          Text(
            finished ? 'Everything for ${_isToday ? 'today' : 'this day'} is finished.' : 'Drag the sun to a time, or tap New reminder and type something like “Call mum at 6pm”.',
            style: Type.body.copyWith(color: g.faint),
          ),
        ]),
      );
}

class _SkyHeader extends SliverPersistentHeaderDelegate {
  _SkyHeader({required this.tall, required this.short, required this.builder});
  final double tall;
  final double short;
  final Widget Function(BuildContext, double shrink) builder;

  @override
  double get maxExtent => tall;
  @override
  double get minExtent => short;
  @override
  bool shouldRebuild(_SkyHeader old) => true;
  @override
  Widget build(BuildContext context, double offset, bool overlaps) => builder(context, (offset / (tall - short)).clamp(0.0, 1.0));
}

/// Seven days to move between, with a dot under each that has something on it.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key, required this.store, required this.day, required this.today, required this.onPick});
  final Store store;
  final DateTime day;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    // Starts today, unless another week is being looked at.
    final ahead = daysBetween(today, day);
    final start = ahead >= 0 && ahead < 7 ? dayOf(today) : DateTime(day.year, day.month, day.day - 3);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(builder: (context) {
              final d = DateTime(start.year, start.month, start.day + i);
              final on = sameDay(d, day);
              final busy = store.open.any((r) => !r.routine && r.on(d).isNotEmpty);
              return Press(
                onTap: () => onPick(d),
                selected: on,
                label: '${dayName(d, today)}${busy ? ', has reminders' : ''}',
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(color: on ? g.ink : g.base.withValues(alpha: 0), borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    Text(weekdayNames[d.weekday - 1].substring(0, 3), maxLines: 1, style: Type.small.copyWith(fontSize: 12.5, color: on ? g.base : g.faint)),
                    const SizedBox(height: 2),
                    Text('${d.day}', style: Type.heading.copyWith(fontSize: 19, color: on ? g.base : g.ink)),
                    const SizedBox(height: 4),
                    Container(width: 5, height: 5, decoration: BoxDecoration(shape: BoxShape.circle, color: busy ? (on ? sunColor : g.ink) : Colors.transparent)),
                  ]),
                ),
              );
            }),
          ),
      ]),
    );
  }
}
