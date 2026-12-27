import '../model/reminder.dart';

/// What was understood from a typed or spoken sentence.
class Parsed {
  Parsed({required this.title, this.due, this.hasTime = false, this.repeat, this.list, this.important = false, this.place, this.leaving = false, this.spans = const []});

  final String title;
  final DateTime? due;

  /// Whether a clock time was given, or only a day.
  final bool hasTime;
  final Repeat? repeat;
  final String? list;
  final bool important;

  /// Words to look up as a place, as in "when I get to the gym".
  final String? place;
  final bool leaving;

  /// The parts of the text that were understood, for highlighting.
  final List<(int, int)> spans;
}

const _weekdays = {'mon': 1, 'tue': 2, 'wed': 3, 'thu': 4, 'fri': 5, 'sat': 6, 'sun': 7};
const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};
const _numbers = {'a': 1, 'an': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'fifteen': 15, 'twenty': 20, 'thirty': 30, 'half an': 0};
const _day = r'(?:mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:rs?(?:day)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)';
const _month = r'(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
const _count = r'(\d+|a|an|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty)';

/// Parts of the day, as hours, for "tomorrow morning" and "tonight".
const _parts = {'morning': 9, 'afternoon': 14, 'evening': 18, 'night': 21, 'tonight': 20};

/// Reads a sentence such as "Call mum tomorrow at 6pm every week #family".
Parsed parse(String text, DateTime now) {
  final lower = text.toLowerCase();
  final spans = <(int, int)>[];

  RegExpMatch? take(String pattern) {
    for (final m in RegExp('(?<![\\w#])(?:$pattern)(?!\\w)').allMatches(lower)) {
      if (spans.any((s) => m.start < s.$2 && s.$1 < m.end)) continue;
      spans.add((m.start, m.end));
      return m;
    }
    return null;
  }

  int number(String s) => int.tryParse(s) ?? _numbers[s] ?? 1;
  int weekday(String s) => _weekdays[s.substring(0, 3)]!;

  String? list;
  final tag = RegExp(r'#(\w[\w-]*)').firstMatch(text);
  if (tag != null) {
    final name = tag.group(1)!;
    list = name[0].toUpperCase() + name.substring(1);
    spans.add((tag.start, tag.end));
  }
  var important = false;
  final bang = RegExp(r'(?<=^|\s)!{1,3}(?=\s|$)').firstMatch(text);
  if (bang != null) {
    important = true;
    spans.add((bang.start, bang.end));
  }

  // Places come first, so "when I get to work at 9" doesn't lose its place to the time.
  String? place;
  var leaving = false;
  final where = RegExp(r"(?<!\w)when(?:ever)? i(?:'m)? (get to|arrive at|arrive in|reach|am at|at|get|leave|exit) (?:the )?([\w'&. -]+?)(?=\s+(?:at \d|every|today|tomorrow|tonight|on)\b|\s*[#!,]|$)").firstMatch(lower);
  if (where != null) {
    leaving = where.group(1) == 'leave' || where.group(1) == 'exit';
    place = text.substring(where.end - where.group(2)!.length, where.end).trim();
    spans.add((where.start, where.end));
  }

  Repeat? repeat;
  DateTime? date;
  RegExpMatch? m;
  final today = dayOf(now);
  DateTime plus(int days) => DateTime(today.year, today.month, today.day + days);
  DateTime coming(int weekday, {bool skipToday = false}) {
    final ahead = (weekday - today.weekday + 7) % 7;
    return plus(ahead == 0 && skipToday ? 7 : ahead);
  }

  if (take(r'(?:every|each) (?:weekday|working day|work day)s?|on weekdays|weekdays') != null) {
    repeat = const Repeat(Every.weeks, weekdays: Repeat.workdays);
  } else if (take(r'(?:every|each) weekend|on weekends') != null) {
    repeat = const Repeat(Every.weeks, weekdays: {6, 7});
  } else if ((m = take('(?:every|each) ($_day(?:(?:,? and |, ?| & | )$_day)*)s?')) != null) {
    repeat = Repeat(Every.weeks, weekdays: {for (final d in RegExp(_day).allMatches(m!.group(1)!)) weekday(d.group(0)!)});
  } else if (take('every other day') != null) {
    repeat = const Repeat(Every.days, count: 2);
  } else if (take('every other week|fortnightly') != null) {
    repeat = const Repeat(Every.weeks, count: 2);
  } else if ((m = take('every $_count (hour|day|week|month|year)s?')) != null) {
    repeat = Repeat(Every.values.byName('${m!.group(2)}s'), count: number(m.group(1)!).clamp(1, 999));
  } else if ((m = take(r'(?:every|each) (hour|day|week|month|year)|(hourly|daily|weekly|monthly|yearly|annually)')) != null) {
    final word = m!.group(1) ?? const {'hourly': 'hour', 'daily': 'day', 'weekly': 'week', 'monthly': 'month', 'yearly': 'year', 'annually': 'year'}[m.group(2)]!;
    repeat = Repeat(Every.values.byName('${word}s'));
  }

  // "in 20 minutes" fixes both the day and the time.
  DateTime? exact;
  if (take('in half an hour') != null) {
    exact = now.add(const Duration(minutes: 30));
  } else if ((m = take('in $_count ?(minutes?|mins?|m|hours?|hrs?|h)')) != null) {
    final n = number(m!.group(1)!);
    exact = now.add(m.group(2)!.startsWith('h') ? Duration(hours: n) : Duration(minutes: n));
  } else if ((m = take('in $_count (day|week|month)s?')) != null) {
    final n = number(m!.group(1)!);
    date = switch (m.group(2)) { 'day' => plus(n), 'week' => plus(7 * n), _ => DateTime(today.year, today.month + n, today.day) };
  }

  int? part;
  if (exact == null && date == null) {
    if (take('day after tomorrow') != null) {
      date = plus(2);
    } else if ((m = take('(?:tomorrow|tmrw|tmr)(?: (morning|afternoon|evening|night))?')) != null) {
      date = plus(1);
      part = _parts[m!.group(1)];
    } else if ((m = take('tonight|this (morning|afternoon|evening)')) != null) {
      date = today;
      part = _parts[m!.group(1) ?? 'tonight'];
    } else if (take('today') != null) {
      date = today;
    } else if (take('next week') != null) {
      date = coming(1, skipToday: true);
    } else if (take('(?:this|at the) weekend') != null) {
      date = today.weekday == 7 ? today : coming(6);
    } else if ((m = take('(?:on )?(?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: of)? ($_month)(?:,? (\\d{4}))?')) != null) {
      date = _date(today, int.parse(m!.group(1)!), _months[m.group(2)!.substring(0, 3)]!, m.group(3));
    } else if ((m = take('(?:on )?($_month) (\\d{1,2})(?:st|nd|rd|th)?(?:,? (\\d{4}))?')) != null) {
      date = _date(today, int.parse(m!.group(2)!), _months[m.group(1)!.substring(0, 3)]!, m.group(3));
    } else if ((m = take('on the (\\d{1,2})(?:st|nd|rd|th)')) != null) {
      final d = int.parse(m!.group(1)!);
      // The next month that has this day: "the 31st" said in June means July.
      for (var ahead = d < today.day ? 1 : 0; d >= 1 && d <= 31 && date == null; ahead++) {
        final candidate = DateTime(today.year, today.month + ahead, d);
        if (candidate.day == d) date = candidate;
      }
    } else if ((m = take('(on |next |this )?($_day)(?: (morning|afternoon|evening|night))?')) != null) {
      // Short forms such as "sat" and "sun" are ordinary words, so they need "on" or "next" in front.
      final word = m!.group(2)!;
      if (m.group(1) == null && !word.endsWith('day')) {
        spans.removeLast();
      } else {
        date = coming(weekday(word), skipToday: true);
        part = _parts[m.group(3)];
      }
    }
  }

  int? hour;
  var minute = 0;
  if (exact == null) {
    if ((m = take(r'(?:at |by |from )?(\d{1,2})(?:[:.](\d{2}))? ?(am|pm|a\.m\.?|p\.m\.?)')) != null) {
      final h = int.parse(m!.group(1)!);
      final min = int.parse(m.group(2) ?? '0');
      if (h >= 1 && h <= 12 && min < 60) {
        hour = h % 12 + (m.group(3)!.startsWith('p') ? 12 : 0);
        minute = min;
      } else {
        spans.removeLast();
      }
    } else if ((m = take(r'(?:at |by |from )?([01]?\d|2[0-3]):([0-5]\d)')) != null) {
      hour = int.parse(m!.group(1)!);
      minute = int.parse(m.group(2)!);
    } else if ((m = take(r"at (\d{1,2})(?: o'?clock)?(?! ?(?:%|people|km|miles?))")) != null) {
      final h = int.parse(m!.group(1)!);
      if (h < 24) {
        hour = h;
        // "at 6" with no am or pm: take the next one that makes sense, never the middle of the night.
        if (h >= 1 && h <= 11) {
          final day = date ?? today;
          final morning = DateTime(day.year, day.month, day.day, h);
          if (h < 7 || part != null && part >= 12 || sameDay(day, today) && repeat == null && morning.isBefore(now)) hour = h + 12;
        }
      } else {
        spans.removeLast();
      }
    } else if (take('(?:at )?(?:noon|midday)') != null) {
      hour = 12;
    } else if (take('(?:at )?midnight') != null) {
      hour = 0;
      date = (date ?? today).add(const Duration(hours: 26));
      date = dayOf(date);
    } else if (part == null && (m = take('(?:in the |every )(morning|afternoon|evening)|at night')) != null) {
      part = _parts[m!.group(1) ?? 'night'];
      if (m.group(0)!.startsWith('every')) repeat ??= const Repeat(Every.days);
    }
  }
  if (hour == null && part != null) hour = part;

  DateTime? due = exact == null ? null : DateTime(exact.year, exact.month, exact.day, exact.hour, exact.minute);
  final hasTime = exact != null || hour != null;
  if (due == null && (date != null || hour != null || repeat != null)) {
    final day = date ?? today;
    due = DateTime(day.year, day.month, day.day, hour ?? 9, minute);
    if (repeat != null && repeat.weekdays.isNotEmpty && !repeat.weekdays.contains(due.weekday)) due = repeat.next(due, due);
    if (repeat?.every == Every.hours && hour == null) due = now.add(Duration(hours: repeat!.count));
    if (!due.isAfter(now)) {
      if (repeat != null) {
        due = repeat.next(due, now);
      } else if (date == null) {
        due = DateTime(day.year, day.month, day.day + 1, hour!, minute);
      } else if (!hasTime) {
        // "today" said in the afternoon: the next full hour, or late evening at the latest.
        due = now.hour >= 22 ? DateTime(now.year, now.month, now.day, 23, 59) : DateTime(now.year, now.month, now.day, now.hour + 1);
      }
    }
  }
  if (repeat != null && due != null && (repeat.every == Every.months || repeat.every == Every.years)) {
    repeat = Repeat(repeat.every, count: repeat.count, day: due.day);
  }

  spans.sort((a, b) => a.$1.compareTo(b.$1));
  final left = StringBuffer();
  var from = 0;
  for (final (start, end) in spans) {
    left.write('${text.substring(from, start)} ');
    from = end;
  }
  left.write(text.substring(from));
  var title = left.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  title = title.replaceFirst(RegExp(r'^(?:please )?(?:remind me|remember|don.t let me forget)(?: to| about| that)? ', caseSensitive: false), '');
  title = title.replaceFirst(RegExp(r'^(?:to|and) ', caseSensitive: false), '').replaceFirst(RegExp(r'[\s,]+(?:at|on|and|by)?[\s,]*$', caseSensitive: false), '').trim();
  if (title.isNotEmpty) title = title[0].toUpperCase() + title.substring(1);

  return Parsed(title: title, due: due, hasTime: hasTime, repeat: repeat, list: list, important: important, place: place, leaving: leaving, spans: spans);
}

DateTime? _date(DateTime today, int day, int month, String? year) {
  if (day < 1 || day > 31) return null;
  if (year != null) return DateTime(int.parse(year), month, day);
  final date = DateTime(today.year, month, day);
  return date.isBefore(today) ? DateTime(today.year + 1, month, day) : date;
}
