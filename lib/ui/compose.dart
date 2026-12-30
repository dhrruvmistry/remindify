import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Step;
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/native.dart';
import '../data/store.dart';
import '../logic/parser.dart';
import '../main.dart';
import '../model/reminder.dart';
import 'look.dart';
import 'month.dart';
import 'parts.dart';
import 'place.dart';
import 'sky.dart';

Route<Reminder> composeRoute(Widget page) => PageRouteBuilder<Reminder>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (context, motion, _, child) => MediaQuery.disableAnimationsOf(context)
          ? FadeTransition(opacity: motion, child: child)
          : SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: motion, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)), child: child),
    );

/// Underlines the words that were understood as a time, repeat, place or list.
class _WordsController extends TextEditingController {
  _WordsController(String text) : super(text: text);
  List<(int, int)> spans = const [];

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (spans.isEmpty || spans.last.$2 > text.length) return TextSpan(text: text, style: style);
    final mark = style!.copyWith(decoration: TextDecoration.underline, decorationThickness: 1.6, decorationColor: style.color!.withValues(alpha: 0.6));
    final parts = <TextSpan>[];
    var from = 0;
    for (final (start, end) in spans) {
      parts.add(TextSpan(text: text.substring(from, start)));
      parts.add(TextSpan(text: text.substring(start, end), style: mark));
      from = end;
    }
    parts.add(TextSpan(text: text.substring(from)));
    return TextSpan(style: style, children: parts);
  }
}

/// New reminder, or changing one. Type or say it, or drag the sun; both set the same time.
class Compose extends StatefulWidget {
  const Compose({super.key, this.edit, this.due, this.list, this.listen = false});
  final Reminder? edit;
  final DateTime? due;
  final String? list;
  final bool listen;

  @override
  State<Compose> createState() => _ComposeState();
}

class _ComposeState extends State<Compose> {
  late final Store _store = Kit.of(context).store;
  late final _words = _WordsController(widget.edit?.title ?? '');
  late final _note = TextEditingController(text: widget.edit?.note ?? '');
  final _step = TextEditingController();
  final _stepFocus = FocusNode();
  final _focus = FocusNode();
  final _speech = SpeechToText();

  // What's been chosen by hand. Typing never overrides these.
  late DateTime? _due = widget.edit?.rings ?? widget.due;
  late bool _dueSet = widget.edit?.due != null || widget.due != null;
  late Repeat? _repeat = widget.edit?.repeat;
  late bool _repeatSet = widget.edit?.repeat != null;
  late String? _list = widget.edit?.list ?? widget.list;
  late bool _listSet = _list != null;
  late Place? _place = widget.edit?.place;
  late bool _placeSet = _place != null;
  late bool _important = widget.edit?.important ?? false;
  late bool _nag = widget.edit?.nag ?? false;
  late List<Step> _steps = [...?widget.edit?.steps];
  late bool _showNote = _note.text.isNotEmpty;
  late bool _showSteps = _steps.isNotEmpty;

  Parsed? _parsed;
  bool _asTyped = false;
  bool _listening = false;
  double _voice = 0;
  String? _voiceProblem;

  DateTime get _now => _store.clock();

  @override
  void initState() {
    super.initState();
    _words.addListener(_read);
    if (widget.listen) WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  @override
  void dispose() {
    _speech.cancel();
    _words.dispose();
    _note.dispose();
    _step.dispose();
    _stepFocus.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _last = '';
  void _read() {
    if (_words.text == _last) return;
    _last = _words.text;
    // Changing a reminder's name shouldn't move it because the name has a day in it.
    if (_asTyped || _words.text.trim() == (widget.edit?.title ?? '')) {
      setState(() {
        _parsed = null;
        _words.spans = const [];
      });
      return;
    }
    final p = parse(_words.text, _now);
    _words.spans = p.spans;
    setState(() {
      _parsed = p;
      if (!_dueSet) _due = p.due;
      if (!_repeatSet) _repeat = p.repeat;
      if (!_listSet) _list = p.list;
      if (p.important) _important = true;
      if (!_placeSet) _place = p.place == null ? null : _known(p.place!)?.copyWith(leaving: p.leaving);
    });
  }

  /// A place used before with that name.
  Place? _known(String name) {
    for (final r in _store.all) {
      if (r.place != null && r.place!.name.toLowerCase().contains(name.toLowerCase())) return r.place;
    }
    return null;
  }

  String get _title => (_asTyped || _parsed == null ? _words.text : _parsed!.title).trim();
  bool get _needsPlace => _place == null && !_placeSet && _parsed?.place != null && Native.hasPlaces;

  Future<void> _listen() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    _focus.unfocus();
    var ready = false;
    try {
      ready = await _speech.initialize(
        onError: (e) {
          if (!mounted) return;
          setState(() {
            _listening = false;
            if (_words.text.isEmpty) _voiceProblem = 'Didn\'t catch that. Tap the microphone to try again.';
          });
        },
        onStatus: (s) {
          if (mounted && (s == 'done' || s == 'notListening')) setState(() => _listening = false);
        },
      );
    } catch (e) {
      debugPrint('Voice is unavailable: $e');
    }
    if (!mounted) return;
    if (!ready) {
      setState(() => _voiceProblem = kIsWeb
          ? 'Voice needs the microphone and a browser that can listen, such as Chrome. You can type instead.'
          : 'Voice needs the microphone and speech recognition. Allow both in Settings, or type instead.');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _listening = true;
      _voiceProblem = null;
    });
    await _speech.listen(
      onResult: (result) {
        if (mounted) _words.value = TextEditingValue(text: result.recognizedWords, selection: TextSelection.collapsed(offset: result.recognizedWords.length));
      },
      onSoundLevelChange: (level) {
        if (mounted) setState(() => _voice = _voice * 0.6 + (level.abs() / 12).clamp(0.0, 1.0) * 0.4);
      },
      listenOptions: SpeechListenOptions(partialResults: true, listenMode: ListenMode.dictation, pauseFor: const Duration(seconds: 3), listenFor: const Duration(seconds: 40)),
    );
  }

  void _setDue(DateTime? to) => setState(() {
        _due = to;
        _dueSet = true;
        if (to == null) {
          _repeat = null;
          _nag = false;
        }
      });

  void _drag(double hour) {
    final now = _now;
    var day = dayOf(_due ?? now);
    var at = DateTime(day.year, day.month, day.day, 0, (hour * 60).round());
    // With no day chosen, a time that has gone means tomorrow, and coming back means today again.
    if (!_dayChosen) {
      day = dayOf(now);
      at = DateTime(day.year, day.month, day.day, 0, (hour * 60).round());
      if (!at.isAfter(now)) at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    }
    _setDue(at);
  }

  late bool _dayPicked = widget.edit?.due != null || (widget.due != null && !sameDay(widget.due!, _now));
  bool get _dayChosen => _dayPicked || (_parsed?.due != null && !sameDay(_parsed!.due!, _now));

  Future<void> _pickDay() async {
    final now = _now;
    DateTime at(int days) {
      final t = _due ?? DateTime(now.year, now.month, now.day, 9);
      var to = DateTime(now.year, now.month, now.day + days, t.hour, t.minute);
      if (!to.isAfter(now)) to = DateTime(now.year, now.month, now.day, now.hour + 1);
      return to;
    }

    final picked = await openSheet<Object>(
      context,
      title: 'Which day?',
      builder: (context) => Column(children: [
        SheetRow('Today', icon: Icons.wb_sunny_outlined, on: _due != null && sameDay(_due!, now), onTap: () => Navigator.pop(context, at(0))),
        SheetRow('Tomorrow', icon: Icons.wb_twilight_rounded, on: _due != null && daysBetween(now, _due!) == 1, onTap: () => Navigator.pop(context, at(1))),
        for (var i = 2; i < 5; i++) SheetRow(weekdayNames[(now.weekday - 1 + i) % 7], icon: Icons.today_rounded, on: _due != null && daysBetween(now, _due!) == i, onTap: () => Navigator.pop(context, at(i))),
        SheetRow('Pick a date', icon: Icons.calendar_month_rounded, onTap: () => Navigator.pop(context, 'pick')),
        SheetRow('Any time', icon: Icons.all_inclusive_rounded, detail: 'No date, stays on your list', on: _due == null, onTap: () => Navigator.pop(context, 'none')),
      ]),
    );
    if (picked == null || !mounted) return;
    if (picked == 'none') {
      _dayPicked = false;
      return _setDue(null);
    }
    DateTime? day = picked is DateTime ? picked : null;
    if (picked == 'pick') {
      day = await Navigator.of(context).push<DateTime>(MaterialPageRoute(builder: (_) => MonthPage(start: _due ?? now, choosing: true), fullscreenDialog: true));
      if (day != null) day = at(daysBetween(now, day));
    }
    if (day == null) return;
    _dayPicked = true;
    _setDue(day);
  }

  Future<void> _pickExact() async {
    final t = await pickTime(context, TimeOfDay.fromDateTime(_due ?? _now));
    if (t != null) _drag(t.hour + t.minute / 60);
  }

  Future<void> _pickRepeat() async {
    final start = _due ?? _now;
    final result = await openSheet<(Repeat?,)>(
      context,
      title: 'Repeat',
      builder: (context) => _RepeatPicker(start: start, current: _repeat),
    );
    if (result == null) return;
    setState(() {
      _repeat = result.$1;
      _repeatSet = true;
      if (_repeat != null && _due == null) {
        final now = _now;
        _due = DateTime(now.year, now.month, now.day, now.hour + 1);
        _dueSet = true;
      }
      // A repeat on chosen days starts on the first of those days.
      if (_repeat != null && _repeat!.weekdays.isNotEmpty && !_repeat!.weekdays.contains(_due!.weekday)) {
        _due = _repeat!.next(_due!, _due!);
        _dueSet = true;
      }
    });
  }

  Future<bool> _pickPlace() async {
    final picked = await Navigator.of(context).push<Object>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PlacePage(place: _place, query: _needsPlace ? _parsed!.place! : '', leaving: _parsed?.leaving ?? false),
    ));
    if (picked == null || !mounted) return false;
    setState(() {
      _place = picked is Place ? picked : null;
      _placeSet = true;
    });
    return picked is Place;
  }

  Future<void> _pickList() async {
    final name = TextEditingController();
    final result = await openSheet<(String?,)>(
      context,
      title: 'List',
      builder: (context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final l in _store.lists) SheetRow(l, on: l == _list, onTap: () => Navigator.pop(context, (l,))),
        if (_list != null) SheetRow('No list', onTap: () => Navigator.pop(context, (null,))),
        const SizedBox(height: 8),
        Field(controller: name, hint: 'New list, like Home or Work', onSubmitted: (v) => v.trim().isEmpty ? null : Navigator.pop(context, (v.trim(),))),
        const SizedBox(height: 12),
        BigButton('Use this list', onTap: () => name.text.trim().isEmpty ? null : Navigator.pop(context, (name.text.trim(),))),
      ]),
    );
    if (result == null) return;
    setState(() {
      _list = result.$1;
      _listSet = true;
    });
  }

  Future<void> _save() async {
    if (_title.isEmpty) {
      _focus.requestFocus();
      return;
    }
    if (_needsPlace && !await _pickPlace()) return;
    if (!mounted) return;
    var due = _due;
    var repeat = _repeat;
    if (due != null && !due.isAfter(_now) && due != widget.edit?.rings) {
      if (repeat == null) return setState(() {});
      due = repeat.next(due, _now);
    }
    if (repeat != null && due != null && (repeat.every == Every.months || repeat.every == Every.years)) {
      repeat = Repeat(repeat.every, count: repeat.count, day: repeat.day ?? due.day);
    }
    if (_step.text.trim().isNotEmpty) _steps = [..._steps, Step(_step.text.trim())];

    final old = widget.edit;
    // Leaving a snoozed reminder's time alone keeps its original schedule.
    final untouched = old != null && old.snoozedTo != null && due == old.snoozedTo;
    final base = old ?? Reminder(id: Store.newId(), title: _title, updatedAt: _now.toUtc());
    final saved = base.copyWith(
      title: _title,
      note: _note.text.trim(),
      list: () => _list,
      due: () => untouched ? old.due : due,
      snoozedTo: () => untouched ? old.snoozedTo : null,
      repeat: () => due == null ? null : repeat,
      place: () => _place,
      steps: _steps,
      important: _important,
      nag: _nag && due != null,
      finished: false,
    );
    HapticFeedback.mediumImpact();
    _store.put(saved);
    Navigator.pop(context, saved);
  }

  void _delete() {
    final r = widget.edit!;
    HapticFeedback.mediumImpact();
    _store.delete(r);
    Navigator.pop(context, r.copyWith(deleted: true));
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final hour = hourOf(_due ?? now);
    final dark = isDark(hour);
    return AnnotatedRegion(
      value: inkOnSky(hour) == Colors.white ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: AnimatedTheme(
        duration: const Duration(milliseconds: 380),
        data: themeFor(dark ? Ground.night : Ground.day),
        child: Builder(builder: (context) => _page(context, hour, now)),
      ),
    );
  }

  Widget _page(BuildContext context, double hour, DateTime now) {
    final g = Ground.of(context);
    final ink = inkOnSky(hour);
    final pad = MediaQuery.paddingOf(context);
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final past = _due != null && !_due!.isAfter(now) && _repeat == null && _due != widget.edit?.rings;
    final understood = _parsed != null && _parsed!.spans.isNotEmpty && !_asTyped;

    final String save;
    if (_title.isEmpty) {
      save = 'What\'s the reminder?';
    } else if (past) {
      save = 'That time has passed';
    } else if (widget.edit != null) {
      save = 'Save changes';
    } else if (_due != null) {
      save = 'Remind me ${whenText(context, _due!, now)}';
    } else if (_needsPlace) {
      save = 'Find ${_parsed!.place}';
    } else if (_place != null) {
      save = 'Remind me ${_place!.leaving ? 'leaving' : 'at'} ${_place!.name}';
    } else {
      save = 'Save for any time';
    }

    final options = [
      Pill(_due == null ? 'Any time' : dayName(_due!, now), icon: Icons.calendar_today_rounded, on: _due != null, onTap: _pickDay),
      Pill(_repeat?.label ?? 'Repeat', icon: Icons.repeat_rounded, on: _repeat != null, onTap: _pickRepeat),
      if (Native.hasPlaces) Pill(_needsPlace ? 'Find ${_parsed!.place}' : _place?.label ?? 'Place', icon: Icons.place_outlined, on: _place != null, onTap: _pickPlace),
      Pill(_list ?? 'List', icon: Icons.tag_rounded, on: _list != null, onTap: _pickList),
      Pill('Important', icon: Icons.priority_high_rounded, on: _important, onTap: () => setState(() => _important = !_important)),
      Pill('Until it\'s done', icon: Icons.notifications_active_outlined, on: _nag, onTap: () {
        if (_due == null) _drag(hourOf(DateTime(now.year, now.month, now.day, min(23, now.hour + 1))));
        setState(() => _nag = !_nag);
      }),
      Pill('Note', icon: Icons.notes_rounded, on: _showNote, onTap: () => setState(() => _showNote = !_showNote || _note.text.isNotEmpty)),
      Pill('Steps', icon: Icons.checklist_rounded, on: _showSteps, onTap: () {
        setState(() => _showSteps = !_showSteps || _steps.isNotEmpty);
        if (_showSteps) _stepFocus.requestFocus();
      }),
    ];
    final extras = _showNote || _showSteps;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Column(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            return SunDrag(
              hour: hour,
              onChanged: _drag,
              child: Stack(fit: StackFit.expand, children: [
                CustomPaint(
                  painter: SkyPainter(
                    hour: hour,
                    ground: g.base,
                    top: min(box.maxHeight - 90, pad.top + (typing ? 205 : 260)),
                    depth: typing ? 44 : 66,
                    now: _due == null ? null : hourOf(now),
                    pulse: _listening ? _voice : 0,
                    marks: [for (final r in _store.open) if (r.id != widget.edit?.id) for (final t in r.on(_due ?? now)) Mark(hourOf(t))],
                    labels: skyLabels(context),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: pad.top + 2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(children: [
                        RoundButton(Icons.close_rounded, label: 'Close', color: ink, onTap: () => Navigator.pop(context)),
                        const Spacer(),
                        if (widget.edit != null) RoundButton(Icons.delete_outline_rounded, label: 'Delete', color: ink, onTap: _delete),
                        RoundButton(_listening ? Icons.stop_rounded : Icons.mic_rounded, label: _listening ? 'Stop listening' : 'Speak', color: ink, onTap: _listen),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: TextField(
                        controller: _words,
                        focusNode: _focus,
                        autofocus: widget.edit == null && !widget.listen,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.done,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardAppearance: g.dark ? Brightness.dark : Brightness.light,
                        cursorColor: ink,
                        onSubmitted: (_) => _focus.unfocus(),
                        style: Type.title.copyWith(color: ink),
                        decoration: InputDecoration.collapsed(
                          hintText: _listening ? 'Listening' : 'Call mum at 6pm',
                          hintStyle: Type.title.copyWith(color: ink.withValues(alpha: 0.62)),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
                      child: _voiceProblem != null
                          ? Text(_voiceProblem!, style: Type.small.copyWith(color: ink))
                          : understood && _title.isNotEmpty
                              ? Row(children: [
                                  Expanded(child: Text('Saves as “$_title”', maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.small.copyWith(color: ink))),
                                  TextLink('Keep my words', color: ink, size: 14.5, onTap: () {
                                    _asTyped = true;
                                    _last = '';
                                    setState(() {
                                      if (!_dueSet) _due = null;
                                      if (!_repeatSet) _repeat = null;
                                      if (!_listSet) _list = null;
                                      if (!_placeSet) _place = null;
                                    });
                                    _read();
                                  }),
                                ])
                              : const SizedBox(height: 34),
                    ),
                  ]),
                ),
              ]),
            );
          }),
        ),
        Container(
          color: g.base,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Press(
                onTap: _pickExact,
                label: _due == null ? 'Set a time' : 'Time ${clock(context, _due!)}. Change',
                child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(_due == null ? 'No time' : clock(context, _due!), style: Type.display.copyWith(fontSize: typing ? 32 : 46, color: past ? g.late : g.ink)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_due == null ? 'Drag the sun to set one' : until(_due!.difference(now) + const Duration(seconds: 59)), maxLines: 2, overflow: TextOverflow.ellipsis, style: Type.small.copyWith(color: g.faint))),
                ]),
              ),
            ),
            if (typing && !_stepFocus.hasFocus)
              SizedBox(
                height: 46,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: options.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => options[i],
                ),
              )
            else if (!typing)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Wrap(spacing: 8, runSpacing: 8, children: options)),
            if (extras && !(typing && _focus.hasFocus))
              ConstrainedBox(
                key: const ValueKey('extras'),
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.24),
                // A plain column: in a lazy list the field would be rebuilt, and lose the keyboard, as steps are added.
                child: SingleChildScrollView(
                  reverse: _stepFocus.hasFocus,
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_showNote) Field(controller: _note, hint: 'Note', lines: 4),
                    if (_showSteps) ...[
                      for (final (i, s) in _steps.indexed)
                        SheetRow(
                          s.text,
                          icon: s.done ? Icons.check_circle_rounded : Icons.circle_outlined,
                          color: s.done ? g.faint : null,
                          onTap: () => setState(() => _steps = [..._steps]..[i] = Step(s.text, done: !s.done)),
                          trailing: Press(label: 'Remove ${s.text}', onTap: () => setState(() => _steps = [..._steps]..removeAt(i)), child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.close_rounded, size: 20, color: g.faint))),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('add step'),
                        controller: _step,
                        focusNode: _stepFocus,
                        style: Type.body.copyWith(color: g.ink),
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'Add a step',
                          hintStyle: Type.body.copyWith(color: g.faint),
                          filled: true,
                          fillColor: g.raised,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                        onEditingComplete: () {
                          final text = _step.text.trim();
                          if (text.isEmpty) return _stepFocus.unfocus();
                          setState(() => _steps = [..._steps, Step(text)]);
                          _step.clear();
                        },
                      ),
                    ],
                  ]),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, typing ? 10 : max(pad.bottom, 12)),
              child: BigButton(save, onTap: _title.isEmpty || past ? null : _save),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _RepeatPicker extends StatefulWidget {
  const _RepeatPicker({required this.start, required this.current});
  final DateTime start;
  final Repeat? current;

  @override
  State<_RepeatPicker> createState() => _RepeatPickerState();
}

class _RepeatPickerState extends State<_RepeatPicker> {
  late Every _every = widget.current?.every ?? Every.days;
  late int _count = widget.current?.count ?? 1;
  late final Set<int> _days = {...?widget.current?.weekdays};

  Repeat get _repeat => Repeat(_every, count: _count, weekdays: _every == Every.weeks ? {..._days} : const {}, day: _every == Every.months || _every == Every.years ? widget.start.day : null);

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    void quick(Repeat r) => Navigator.pop(context, (r,));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        Pill('Every day', onTap: () => quick(const Repeat(Every.days))),
        Pill('Weekdays', onTap: () => quick(const Repeat(Every.weeks, weekdays: Repeat.workdays))),
        Pill('Every ${weekdayNames[widget.start.weekday - 1]}', onTap: () => quick(Repeat(Every.weeks, weekdays: {widget.start.weekday}))),
        if (widget.current != null) Pill('Don\'t repeat', onTap: () => Navigator.pop(context, (null,))),
      ]),
      const SizedBox(height: 26),
      Row(children: [
        Expanded(child: Text(_repeat.label, style: Type.heading.copyWith(color: g.ink))),
        RoundButton(Icons.remove_rounded, label: 'Less often', background: g.raised, onTap: _count > 1 ? () => setState(() => _count--) : null),
        const SizedBox(width: 8),
        RoundButton(Icons.add_rounded, label: 'More apart', background: g.raised, onTap: _count < 99 ? () => setState(() => _count++) : null),
      ]),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (e, name) in [(Every.hours, 'Hours'), (Every.days, 'Days'), (Every.weeks, 'Weeks'), (Every.months, 'Months'), (Every.years, 'Years')]) Pill(name, on: _every == e, onTap: () => setState(() => _every = e)),
      ]),
      if (_every == Every.weeks) ...[
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var d = 1; d <= 7; d++)
            Press(
              label: weekdayNames[d - 1],
              selected: _days.contains(d),
              onTap: () => setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d)),
              child: Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: _days.contains(d) ? g.ink : g.raised),
                child: Text(weekdayNames[d - 1][0], style: Type.strong.copyWith(color: _days.contains(d) ? g.base : g.ink)),
              ),
            ),
        ]),
      ],
      const SizedBox(height: 22),
      BigButton('Repeat ${_repeat.label.toLowerCase().replaceFirst('weekdays', 'on weekdays').replaceFirst('weekends', 'at weekends')}', onTap: () => Navigator.pop(context, (_repeat,))),
    ]);
  }
}
