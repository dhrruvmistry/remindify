import '../model/reminder.dart';

/// One notification to hand to the phone.
class Alert {
  const Alert({required this.id, required this.at, required this.title, required this.body, this.reminderId, this.important = false});
  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String? reminderId;
  final bool important;
}

/// iPhones keep at most 64 waiting notifications and silently drop the rest.
const phoneLimit = 60;
const _nagEvery = Duration(minutes: 5);
const _nagTimes = 5;

/// Works out which notifications should be waiting. Nearest first, and every reminder gets its
/// next one before any reminder gets a second.
List<Alert> plan(Iterable<Reminder> reminders, DateTime now, {({int hour, int minute})? briefing, int limit = phoneLimit}) {
  final queues = <List<(DateTime, Reminder, bool)>>[];
  var dropped = false;
  for (final r in reminders) {
    if (!r.open || r.rings == null) continue;
    final queue = <(DateTime, Reminder, bool)>[];
    void add(DateTime at) {
      if (at.isAfter(now)) queue.add((at, r, false));
      if (!r.nag) return;
      for (var i = 1; i <= _nagTimes; i++) {
        final again = at.add(_nagEvery * i);
        if (again.isAfter(now)) queue.add((again, r, true));
      }
    }

    add(r.rings!);
    if (r.repeat != null) {
      var at = r.repeat!.next(r.due!, r.rings!.isAfter(now) ? r.rings! : now);
      for (var i = 0; i < limit && queue.length < limit; i++) {
        add(at);
        at = r.repeat!.next(at, at);
      }
    }
    if (queue.isNotEmpty) queues.add(queue..sort((a, b) => a.$1.compareTo(b.$1)));
  }
  queues.sort((a, b) => a.first.$1.compareTo(b.first.$1));

  final briefings = <Alert>[];
  if (briefing != null) {
    for (var i = 0; i < 7 && briefings.length < 3; i++) {
      final at = DateTime(now.year, now.month, now.day + i, briefing.hour, briefing.minute);
      if (!at.isAfter(now)) continue;
      final titles = [for (final r in reminders) if (r.on(at).isNotEmpty) r.title];
      if (titles.isEmpty) continue;
      final count = titles.length == 1 ? '1 reminder today' : '${titles.length} reminders today';
      briefings.add(Alert(id: _id('briefing', at), at: at, title: count, body: titles.length <= 3 ? titles.join(', ') : '${titles.take(3).join(', ')} and ${titles.length - 3} more'));
    }
  }

  final room = limit - briefings.length - 1;
  final chosen = <(DateTime, Reminder, bool)>[];
  for (var round = 0; chosen.length < room; round++) {
    final row = [for (final q in queues) if (round < q.length) q[round]];
    if (row.isEmpty) break;
    if (row.length > room - chosen.length) dropped = true;
    chosen.addAll(row.take(room - chosen.length));
  }
  if (queues.fold(0, (n, q) => n + q.length) > chosen.length) dropped = true;

  final alerts = [
    ...briefings,
    for (final (at, r, again) in chosen)
      Alert(
        id: _id(r.id, at),
        at: at,
        title: r.title,
        body: again ? 'Still waiting for you' : [if (r.note.isNotEmpty) r.note, if (r.steps.isNotEmpty) '${r.steps.length} steps', ?r.list].join(' · '),
        reminderId: r.id,
        important: r.important,
      ),
  ]..sort((a, b) => a.at.compareTo(b.at));
  if (dropped && alerts.isNotEmpty) {
    final at = alerts.last.at.add(const Duration(minutes: 1));
    alerts.add(Alert(id: _id('refill', at), at: at, title: 'Open Remindify', body: 'This keeps your repeating reminders coming.'));
  }
  return alerts;
}

/// A steady id from the reminder and time (FNV-1a), so the same alert always replaces itself and never another.
int _id(String key, DateTime at) {
  var hash = 0x811c9dc5;
  for (final c in '$key${at.millisecondsSinceEpoch ~/ 60000}'.codeUnits) {
    hash = ((hash ^ c) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}
