import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/data/store.dart';
import 'package:remindify/model/reminder.dart';

void main() {
  var now = DateTime(2026, 6, 10, 14, 20);
  late File file;
  Store open() => Store(file, clock: () => now);
  Reminder make(String id, {DateTime? due, Repeat? repeat, DateTime? updated}) => Reminder(id: id, title: id, due: due, repeat: repeat, updatedAt: updated ?? now.toUtc());

  setUp(() {
    now = DateTime(2026, 6, 10, 14, 20);
    file = File('${Directory.systemTemp.createTempSync('remindify').path}/reminders.json');
  });

  test('everything is still there after reopening', () async {
    final a = open()..put(make('a', due: now))..change(const Settings(welcomed: true, snoozeMinutes: 15));
    await a.saved;
    final b = open();
    await b.load();
    expect(b.find('a')!.due, now);
    expect((b.settings.welcomed, b.settings.snoozeMinutes), (true, 15));
  });

  test('many quick changes end with the last one on disk', () async {
    final a = open();
    for (var i = 0; i < 40; i++) {
      a.put(make('a').copyWith(title: 'v$i'));
    }
    await a.saved;
    final b = open();
    await b.load();
    expect(b.find('a')!.title, 'v39');
  });

  test('a damaged file is kept aside, not written over', () async {
    file.writeAsStringSync('{"reminders": [{"id"');
    final a = open();
    await a.load();
    a.put(make('new'));
    await a.saved;
    final aside = file.parent.listSync().where((f) => f.path.contains('unreadable'));
    expect((aside.single as File).readAsStringSync(), '{"reminders": [{"id"');
  });

  test('the notification buttons', () {
    final s = open();
    final due = DateTime(2026, 6, 10, 14);
    s.putAll([make('once', due: due), make('daily', due: due, repeat: const Repeat(Every.days))]);
    s.act('snooze', 'once', due);
    expect(s.find('once')!.snoozedTo, DateTime(2026, 6, 10, 14, 30));
    s.act('done', 'once', due);
    s.act('done', 'once', due);
    expect(s.find('once')!.done.length, 1);
    s.act('done', 'daily', due);
    s.act('done', 'daily', due);
    expect((s.find('daily')!.done.length, s.find('daily')!.due), (1, DateTime(2026, 6, 11, 14)));
    s.act('done', 'missing', null);
  });

  test('a change made while the app was closed is picked up', () async {
    final app = open()..put(make('a', due: now));
    await app.saved;
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final button = open();
    await button.load();
    button.act('done', 'a', now);
    await button.saved;
    await app.reloadIfChanged();
    expect(app.find('a')!.finished, true);
  });

  test('moving late reminders keeps a repeat on its own schedule', () {
    final s = open();
    final yesterday = DateTime(2026, 6, 9, 18);
    s.putAll([make('once', due: yesterday), make('weekly', due: yesterday, repeat: const Repeat(Every.weeks))]);
    s.moveToToday(s.overdueBefore(now));
    expect(s.find('once')!.due, DateTime(2026, 6, 10, 18));
    expect((s.find('weekly')!.due, s.find('weekly')!.snoozedTo), (yesterday, DateTime(2026, 6, 10, 18)));
  });

  test('the newest version wins when two phones disagree', () {
    final s = open()..put(make('a').copyWith(title: 'mine'));
    final older = make('a', updated: DateTime.utc(2020)).copyWith(title: 'old', updatedAt: DateTime.utc(2020));
    expect(s.merge([older]).single.title, 'mine');
    s.merge([make('a').copyWith(title: 'theirs', updatedAt: DateTime.utc(2030))]);
    expect(s.find('a')!.title, 'theirs');
    s.merge([make('a').copyWith(deleted: true, updatedAt: DateTime.utc(2031))]);
    expect(s.open, isEmpty);
  });
}
