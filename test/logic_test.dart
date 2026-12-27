import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/logic/insights.dart';
import 'package:remindify/logic/parser.dart';
import 'package:remindify/logic/plan.dart';
import 'package:remindify/model/reminder.dart';

/// Wednesday 10 June 2026, 14:20.
final now = DateTime(2026, 6, 10, 14, 20);
Reminder make(String id, {DateTime? due, Repeat? repeat, bool nag = false, List<DateTime> done = const []}) =>
    Reminder(id: id, title: id, due: due, repeat: repeat, nag: nag, done: done, updatedAt: now.toUtc());

void main() {
  group('parser', () {
    final cases = <String, (String, DateTime?)>{
      'Call mum tomorrow at 6pm': ('Call mum', DateTime(2026, 6, 11, 18)),
      'remind me to buy milk in 20 minutes': ('Buy milk', DateTime(2026, 6, 10, 14, 40)),
      'in an hour check the oven': ('Check the oven', DateTime(2026, 6, 10, 15, 20)),
      'Stretch in half an hour': ('Stretch', DateTime(2026, 6, 10, 14, 50)),
      'Gym at 7': ('Gym', DateTime(2026, 6, 10, 19)),
      'Gym at 7am': ('Gym', DateTime(2026, 6, 11, 7)),
      'Standup at 9:15 on friday': ('Standup', DateTime(2026, 6, 12, 9, 15)),
      'Dinner tonight': ('Dinner', DateTime(2026, 6, 10, 20)),
      'Dentist on 25 dec at noon': ('Dentist', DateTime(2026, 12, 25, 12)),
      'Dentist March 3': ('Dentist', DateTime(2027, 3, 3, 9)),
      'Pay rent on the 1st': ('Pay rent', DateTime(2026, 7, 1, 9)),
      'Pack bags wednesday': ('Pack bags', DateTime(2026, 6, 17, 9)),
      'Call the bank tomorrow morning': ('Call the bank', DateTime(2026, 6, 11, 9)),
      'Take pills at midnight': ('Take pills', DateTime(2026, 6, 11)),
      'Submit form today': ('Submit form', DateTime(2026, 6, 10, 15)),
      'Buy sun cream': ('Buy sun cream', null),
      'I sat on it': ('I sat on it', null),
      'Read chapter 7': ('Read chapter 7', null),
      'Buy 3 apples': ('Buy 3 apples', null),
      'Meet at 25': ('Meet at 25', null),
      'May the force be with you': ('May the force be with you', null),
    };
    cases.forEach((text, want) => test(text, () {
          final got = parse(text, now);
          expect((got.title, got.due), want);
        }));

    test('repeats', () {
      Parsed p(String s) => parse(s, now);
      expect(p('Water plants every day at 8am').repeat!.label, 'Every day');
      expect(p('Water plants every day at 8am').due, DateTime(2026, 6, 11, 8));
      expect(p('Gym every mon and thu at 6pm').repeat!.weekdays, {1, 4});
      expect(p('Gym every mon and thu at 6pm').due, DateTime(2026, 6, 11, 18));
      expect(p('Standup every weekday at 9:30').repeat!.label, 'Weekdays');
      expect(p('Drink water every 2 hours').due, DateTime(2026, 6, 10, 16, 20));
      expect(p('Rent monthly on the 31st').repeat!.day, 31);
      expect(p('Journal every evening').due, DateTime(2026, 6, 10, 18));
    });
    test('lists, importance and places', () {
      final p = parse('Return book when I get to the City Library #errands !', now);
      expect((p.title, p.place, p.leaving, p.list, p.important), ('Return book', 'City Library', false, 'Errands', true));
      expect(parse('Text Sam when I leave work', now).leaving, true);
    });
    test('only day-only text says it has no time', () {
      expect(parse('Party on friday', now).hasTime, false);
      expect(parse('Party on friday at 8pm', now).hasTime, true);
    });
  });

  group('repeat', () {
    test('the 31st survives short months', () {
      const r = Repeat(Every.months, day: 31);
      final feb = r.next(DateTime(2026, 1, 31, 9), DateTime(2026, 1, 31, 9));
      expect(feb, DateTime(2026, 2, 28, 9));
      expect(r.next(feb, feb), DateTime(2026, 3, 31, 9));
    });
    test('every two weeks on chosen days', () {
      const r = Repeat(Every.weeks, count: 2, weekdays: {1, 5});
      final fri = r.next(DateTime(2026, 6, 8, 9), DateTime(2026, 6, 8, 9));
      expect(fri, DateTime(2026, 6, 12, 9));
      expect(r.next(fri, fri), DateTime(2026, 6, 22, 9));
    });
    test('ticking a late daily reminder skips to the next future time', () {
      final r = make('a', due: DateTime(2026, 6, 7, 8), repeat: const Repeat(Every.days)).tick(now);
      expect((r.due, r.finished, r.done.length), (DateTime(2026, 6, 11, 8), false, 1));
    });
    test('ticking early does not bring the same one back', () {
      final r = make('a', due: DateTime(2026, 6, 10, 20), repeat: const Repeat(Every.days)).tick(now);
      expect(r.due, DateTime(2026, 6, 11, 20));
    });
    test('future days show repeats', () {
      final r = make('a', due: DateTime(2026, 6, 10, 20), repeat: const Repeat(Every.days));
      expect(r.on(DateTime(2026, 6, 13)), [DateTime(2026, 6, 13, 20)]);
      expect(r.on(DateTime(2026, 6, 10)), [DateTime(2026, 6, 10, 20)]);
      expect(r.on(DateTime(2026, 6, 9)), isEmpty);
    });
  });

  group('plan', () {
    test('two reminders at the same minute both ring', () {
      final at = DateTime(2026, 6, 10, 15);
      final alerts = plan([make('a', due: at), make('b', due: at)], now);
      expect(alerts.map((a) => a.id).toSet().length, 2);
    });
    test('never asks for more than the phone keeps, and everyone gets one', () {
      final all = [for (var i = 0; i < 20; i++) make('r$i', due: DateTime(2026, 6, 10, 15, i), repeat: const Repeat(Every.days), nag: i.isEven)];
      final alerts = plan(all, now, briefing: (hour: 8, minute: 0));
      expect(alerts.length, lessThanOrEqualTo(phoneLimit));
      expect(alerts.map((a) => a.reminderId).whereType<String>().toSet().length, 20);
      expect(alerts.last.title, 'Open Remindify');
      expect(alerts.map((a) => a.id).toSet().length, alerts.length);
    });
    test('snoozing moves the next alert only', () {
      final r = make('a', due: DateTime(2026, 6, 10, 14), repeat: const Repeat(Every.days)).snooze(DateTime(2026, 6, 10, 15));
      final alerts = plan([r], now);
      expect(alerts[0].at, DateTime(2026, 6, 10, 15));
      expect(alerts[1].at, DateTime(2026, 6, 11, 14));
    });
    test('nagging repeats until done', () {
      final r = make('a', due: DateTime(2026, 6, 10, 15), nag: true);
      expect(plan([r], now).length, 6);
      expect(plan([r.tick(now)], now), isEmpty);
    });
  });

  test('saved and loaded reminders match', () {
    final r = Reminder(id: 'x', title: 'T', note: 'n', list: 'Home', due: now, repeat: const Repeat(Every.months, day: 10), place: const Place(name: 'Gym', lat: 1.5, lng: 2), steps: const [Step('one', done: true)], important: true, nag: true, snoozedTo: now, done: [now], updatedAt: now.toUtc());
    expect(Reminder.fromJson(r.toJson()).toJson(), r.toJson());
  });

  test('streaks count back from yesterday when today is empty', () {
    final days = [for (var i = 1; i <= 3; i++) DateTime(2026, 6, 10 - i, 9), DateTime(2026, 6, 1, 9)];
    final s = Insights([make('a', done: days)], now);
    expect((s.streak, s.best, s.total), (3, 3, 4));
  });
}
