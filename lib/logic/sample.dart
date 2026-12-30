import '../model/reminder.dart';

/// A believable day to try the web version with. Anything earlier than [now] is already done.
List<Reminder> sampleDay(DateTime now, String Function() newId) {
  DateTime at(int hour, int minute, [int days = 0]) => DateTime(now.year, now.month, now.day + days, hour, minute);
  Reminder one(String title, DateTime due, {String? list, Repeat? repeat, String note = '', List<Step> steps = const [], bool important = false}) {
    final r = Reminder(id: newId(), title: title, updatedAt: now.toUtc(), due: due, list: list, repeat: repeat, note: note, steps: steps, important: important);
    return due.isAfter(now) ? r : r.tick(due);
  }

  final soon = DateTime(now.year, now.month, now.day, now.hour + 1, 30);
  return [
    one('Water the plants', at(8, 0), list: 'home', repeat: const Repeat(Every.days, count: 2)),
    one('Send project report', at(11, 30), list: 'work', important: true),
    one('Lunch with Priya', at(13, 0)),
    one('Call mum', at(18, 0), list: 'family', repeat: const Repeat(Every.weeks)),
    if (soon.day == now.day) one('Buy groceries', soon, list: 'home', steps: const [Step('Milk'), Step('Bread'), Step('Coffee')]),
    one('Dentist', at(10, 0, 1), list: 'health', note: 'Bring the insurance card'),
    one('Pay rent', at(9, 0, 3), list: 'home', repeat: const Repeat(Every.months)),
  ];
}
