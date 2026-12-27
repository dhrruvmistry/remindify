import '../model/reminder.dart';

class Insights {
  Insights(Iterable<Reminder> reminders, DateTime now) {
    final today = dayOf(now);
    for (final r in reminders) {
      if (r.deleted) continue;
      for (final d in r.done) {
        total++;
        perDay.update(dayOf(d), (n) => n + 1, ifAbsent: () => 1);
        perHour[d.hour]++;
      }
    }
    // Today only counts once something is done, so an unfinished day doesn't break the streak.
    var day = perDay.containsKey(today) ? today : DateTime(today.year, today.month, today.day - 1);
    while (perDay.containsKey(day)) {
      streak++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    var run = 0;
    DateTime? last;
    for (final d in perDay.keys.toList()..sort()) {
      run = last != null && sameDay(DateTime(last.year, last.month, last.day + 1), d) ? run + 1 : 1;
      if (run > best) best = run;
      last = d;
    }
  }

  int total = 0;
  int streak = 0;
  int best = 0;
  final Map<DateTime, int> perDay = {};
  final List<int> perHour = List.filled(24, 0);

  /// The hour most things get done, once there's enough to say so.
  int? get bestHour => total < 5 ? null : perHour.indexOf(perHour.reduce((a, b) => a > b ? a : b));
}
