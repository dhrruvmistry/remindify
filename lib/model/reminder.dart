import 'dart:math';

/// How often a reminder comes back.
enum Every { hours, days, weeks, months, years }

class Repeat {
  const Repeat(this.every, {this.count = 1, this.weekdays = const {}, this.day});

  final Every every;
  final int count;

  /// For weekly repeats: 1 is Monday, 7 is Sunday. Empty means the day it started on.
  final Set<int> weekdays;

  /// For monthly and yearly repeats: the day first chosen, so the 31st comes back after a short month.
  final int? day;

  static const workdays = {1, 2, 3, 4, 5};

  /// The first time after [after], counting on from [from].
  DateTime next(DateTime from, DateTime after) {
    var at = from;
    do {
      at = _step(at);
    } while (!at.isAfter(after));
    return at;
  }

  DateTime _step(DateTime t) {
    DateTime on(int year, int month, int day) => DateTime(year, month, day, t.hour, t.minute);
    switch (every) {
      case Every.hours:
        return t.add(Duration(hours: count));
      case Every.days:
        return on(t.year, t.month, t.day + count);
      case Every.weeks:
        if (weekdays.isEmpty) return on(t.year, t.month, t.day + 7 * count);
        for (var i = 1; i <= 7 - t.weekday; i++) {
          if (weekdays.contains(t.weekday + i)) return on(t.year, t.month, t.day + i);
        }
        final monday = t.day - t.weekday + 1 + 7 * count;
        return on(t.year, t.month, monday + weekdays.reduce(min) - 1);
      case Every.months:
      case Every.years:
        final month = t.month + (every == Every.months ? count : 12 * count);
        final last = DateTime(t.year, month + 1, 0).day;
        return on(t.year, month, min(day ?? t.day, last));
    }
  }

  String get label {
    if (every == Every.weeks && weekdays.isNotEmpty) {
      if (weekdays.length == 7) return 'Every day';
      if (weekdays.length == 5 && weekdays.containsAll(workdays)) return 'Weekdays';
      if (weekdays.length == 2 && weekdays.containsAll({6, 7})) return 'Weekends';
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final days = (weekdays.toList()..sort()).map((d) => names[d - 1]).join(', ');
      return count == 1 ? 'Every $days' : 'Every $count weeks on $days';
    }
    final unit = every.name.substring(0, every.name.length - 1);
    return count == 1 ? 'Every $unit' : 'Every $count ${every.name}';
  }

  Map<String, dynamic> toJson() => {'every': every.name, 'count': count, 'weekdays': weekdays.toList(), 'day': day};

  static Repeat? fromJson(Object? json) => json is! Map
      ? null
      : Repeat(
          Every.values.byName(json['every'] as String),
          count: max(1, (json['count'] as num?)?.toInt() ?? 1),
          weekdays: {for (final d in (json['weekdays'] as List? ?? const [])) (d as num).toInt()},
          day: (json['day'] as num?)?.toInt(),
        );

  @override
  bool operator ==(Object other) => other is Repeat && other.label == label && other.day == day;
  @override
  int get hashCode => Object.hash(label, day);
}

/// Somewhere that sets off a reminder when you get there, or when you leave.
class Place {
  const Place({required this.name, required this.lat, required this.lng, this.radius = 150, this.leaving = false});

  final String name;
  final double lat;
  final double lng;
  final double radius;
  final bool leaving;

  String get label => leaving ? 'Leaving $name' : 'Arriving at $name';

  Place copyWith({double? radius, bool? leaving}) =>
      Place(name: name, lat: lat, lng: lng, radius: radius ?? this.radius, leaving: leaving ?? this.leaving);

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lng': lng, 'radius': radius, 'leaving': leaving};

  static Place? fromJson(Object? json) => json is! Map
      ? null
      : Place(
          name: json['name'] as String,
          lat: (json['lat'] as num).toDouble(),
          lng: (json['lng'] as num).toDouble(),
          radius: (json['radius'] as num?)?.toDouble() ?? 150,
          leaving: json['leaving'] == true,
        );
}

class Step {
  const Step(this.text, {this.done = false});
  final String text;
  final bool done;
  Map<String, dynamic> toJson() => {'text': text, 'done': done};
}

class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.note = '',
    this.list,
    this.due,
    this.repeat,
    this.place,
    this.steps = const [],
    this.important = false,
    this.nag = false,
    this.snoozedTo,
    this.done = const [],
    this.finished = false,
    this.deleted = false,
  });

  final String id;
  final String title;
  final String note;
  final String? list;

  /// Clock time wherever you are. A 7:00 alarm stays at 7:00 when you travel.
  final DateTime? due;
  final Repeat? repeat;
  final Place? place;
  final List<Step> steps;
  final bool important;

  /// Keeps reminding every few minutes until it's done.
  final bool nag;
  final DateTime? snoozedTo;

  /// Every time this was ticked off, oldest first.
  final List<DateTime> done;
  final bool finished;

  /// Kept as a marker so other devices learn about the deletion.
  final bool deleted;
  final DateTime updatedAt;

  /// Comes round daily or more often.
  bool get routine => repeat?.every == Every.hours || repeat?.every == Every.days;

  bool get open => !finished && !deleted;

  /// When it will next make a sound.
  DateTime? get rings => snoozedTo ?? due;

  bool isLate(DateTime now) => open && rings != null && rings!.isBefore(now);

  /// Ticks it off. A repeating reminder moves to its next time instead of finishing.
  Reminder tick(DateTime now) {
    final log = [...done, now];
    if (repeat == null || due == null) return copyWith(done: log, finished: true, snoozedTo: () => null);
    return copyWith(
      done: log,
      due: () => repeat!.next(due!, now.isAfter(due!) ? now : due!),
      snoozedTo: () => null,
      steps: [for (final s in steps) Step(s.text)],
    );
  }

  Reminder snooze(DateTime to) => copyWith(snoozedTo: () => to);

  /// The times this falls on [day], including future repeats that haven't come round yet.
  List<DateTime> on(DateTime day) {
    if (!open || rings == null) return const [];
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final times = <DateTime>[];
    if (!rings!.isBefore(start) && rings!.isBefore(end)) times.add(rings!);
    if (repeat != null && due!.isBefore(end)) {
      var at = due!.isBefore(start) ? repeat!.next(due!, start.subtract(const Duration(minutes: 1))) : repeat!.next(due!, due!);
      while (at.isBefore(end)) {
        times.add(at);
        at = repeat!.next(at, at);
      }
    }
    return times;
  }

  Reminder copyWith({
    String? title,
    String? note,
    String? Function()? list,
    DateTime? Function()? due,
    Repeat? Function()? repeat,
    Place? Function()? place,
    List<Step>? steps,
    bool? important,
    bool? nag,
    DateTime? Function()? snoozedTo,
    List<DateTime>? done,
    bool? finished,
    bool? deleted,
    DateTime? updatedAt,
  }) =>
      Reminder(
        id: id,
        title: title ?? this.title,
        note: note ?? this.note,
        list: list == null ? this.list : list(),
        due: due == null ? this.due : due(),
        repeat: repeat == null ? this.repeat : repeat(),
        place: place == null ? this.place : place(),
        steps: steps ?? this.steps,
        important: important ?? this.important,
        nag: nag ?? this.nag,
        snoozedTo: snoozedTo == null ? this.snoozedTo : snoozedTo(),
        done: done ?? this.done,
        finished: finished ?? this.finished,
        deleted: deleted ?? this.deleted,
        updatedAt: updatedAt ?? DateTime.now().toUtc(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'note': note,
        'list': list,
        'due': due?.toIso8601String(),
        'repeat': repeat?.toJson(),
        'place': place?.toJson(),
        'steps': [for (final s in steps) s.toJson()],
        'important': important,
        'nag': nag,
        'snoozedTo': snoozedTo?.toIso8601String(),
        'done': [for (final d in done) d.toIso8601String()],
        'finished': finished,
        'deleted': deleted,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory Reminder.fromJson(Map<String, dynamic> json) {
    DateTime? time(Object? v) => v is String ? DateTime.tryParse(v) : null;
    return Reminder(
      id: json['id'] as String,
      title: json['title'] as String? ?? '',
      note: json['note'] as String? ?? '',
      list: json['list'] as String?,
      due: time(json['due']),
      repeat: json['due'] == null ? null : Repeat.fromJson(json['repeat']),
      place: Place.fromJson(json['place']),
      steps: [for (final s in (json['steps'] as List? ?? const [])) Step((s as Map)['text'] as String, done: s['done'] == true)],
      important: json['important'] == true,
      nag: json['nag'] == true,
      snoozedTo: time(json['snoozedTo']),
      done: [for (final d in (json['done'] as List? ?? const [])) ?time(d)],
      finished: json['finished'] == true,
      deleted: json['deleted'] == true,
      updatedAt: time(json['updatedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
