import 'dart:convert';
import 'dart:io' if (dart.library.js_interop) 'file_web.dart';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../model/reminder.dart';

class Settings {
  const Settings({this.welcomed = false, this.briefing = true, this.briefingHour = 8, this.briefingMinute = 0, this.snoozeMinutes = 10});

  final bool welcomed;
  final bool briefing;
  final int briefingHour;
  final int briefingMinute;
  final int snoozeMinutes;

  Settings copyWith({bool? welcomed, bool? briefing, int? briefingHour, int? briefingMinute, int? snoozeMinutes}) => Settings(
        welcomed: welcomed ?? this.welcomed,
        briefing: briefing ?? this.briefing,
        briefingHour: briefingHour ?? this.briefingHour,
        briefingMinute: briefingMinute ?? this.briefingMinute,
        snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
      );

  Map<String, dynamic> toJson() => {
        'welcomed': welcomed,
        'briefing': briefing,
        'briefingHour': briefingHour,
        'briefingMinute': briefingMinute,
        'snoozeMinutes': snoozeMinutes,
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        welcomed: j['welcomed'] == true,
        briefing: j['briefing'] != false,
        briefingHour: (j['briefingHour'] as num?)?.toInt() ?? 8,
        briefingMinute: (j['briefingMinute'] as num?)?.toInt() ?? 0,
        snoozeMinutes: (j['snoozeMinutes'] as num?)?.toInt() ?? 10,
      );
}

/// Every reminder, kept in one file on the phone, or in the browser's storage on the web. Works with no account and no connection.
class Store extends ChangeNotifier {
  Store(this.file, {DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  final File file;
  final DateTime Function() clock;
  final Map<String, Reminder> _byId = {};
  Settings settings = const Settings();
  DateTime? _stamp;
  Future<void> _saving = Future.value();

  /// Told about each reminder changed here, so it can be sent to the account.
  void Function(List<Reminder> changed)? onLocalChange;

  Iterable<Reminder> get all => _byId.values;
  Iterable<Reminder> get open => all.where((r) => r.open);
  Reminder? find(String id) => _byId[id];

  /// Lists in use, most used first.
  List<String> get lists {
    final counts = <String, int>{};
    for (final r in open) {
      if (r.list != null) counts.update(r.list!, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts.keys.toList()..sort((a, b) => counts[b]! != counts[a]! ? counts[b]! - counts[a]! : a.compareTo(b));
  }

  Future<void> load() async {
    if (!await file.exists()) return;
    try {
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      _byId.clear();
      for (final r in json['reminders'] as List) {
        final reminder = Reminder.fromJson((r as Map).cast<String, dynamic>());
        _byId[reminder.id] = reminder;
      }
      settings = Settings.fromJson((json['settings'] as Map? ?? const {}).cast<String, dynamic>());
      _stamp = await file.lastModified();
    } catch (_) {
      // Never write over a file that couldn't be read.
      await file.copy('${file.path}.unreadable-${clock().millisecondsSinceEpoch}');
    }
    notifyListeners();
  }

  /// Picks up changes made by a notification button while the app was closed.
  Future<void> reloadIfChanged() async {
    await _saving;
    if (await file.exists() && await file.lastModified() != _stamp) await load();
  }

  /// Finishes once everything so far is on disk.
  Future<void> get saved => _saving;

  void _save() {
    _saving = _saving.then((_) async {
      final text = jsonEncode({'reminders': [for (final r in _byId.values) r.toJson()], 'settings': settings.toJson()});
      // Write beside it and swap, so a crash can't leave half a file.
      final next = File('${file.path}.next');
      await next.writeAsString(text, flush: true);
      await next.rename(file.path);
      _stamp = await file.lastModified();
    }).catchError((Object e) {
      debugPrint('Saving failed: $e');
    });
  }

  void putAll(Iterable<Reminder> reminders) {
    final changed = [for (final r in reminders) r.copyWith(updatedAt: clock().toUtc())];
    if (changed.isEmpty) return;
    for (final r in changed) {
      _byId[r.id] = r;
    }
    _save();
    notifyListeners();
    onLocalChange?.call(changed);
  }

  void put(Reminder r) => putAll([r]);

  void tick(Reminder r) => put(r.tick(clock()));
  void snooze(Reminder r, DateTime to) => put(r.snooze(to));
  void delete(Reminder r) => put(r.copyWith(deleted: true));

  /// Everything still open from before today, moved to the same time today, or the next hour if that has passed.
  List<Reminder> overdueBefore(DateTime day) => [for (final r in open) if (r.rings != null && r.rings!.isBefore(dayOf(day))) r];

  void moveToToday(List<Reminder> late) {
    final now = clock();
    putAll([
      for (final r in late)
        () {
          final same = DateTime(now.year, now.month, now.day, r.rings!.hour, r.rings!.minute);
          final to = same.isAfter(now) ? same : DateTime(now.year, now.month, now.day, now.hour + 1);
          return r.repeat == null ? r.copyWith(due: () => to, snoozedTo: () => null) : r.snooze(to);
        }(),
    ]);
  }

  void change(Settings next) {
    settings = next;
    _save();
    notifyListeners();
  }

  /// Takes in reminders from the account. The newest version of each one wins.
  /// Returns the ones where this phone's version is newer.
  List<Reminder> merge(Iterable<Reminder> remote) {
    final newer = <Reminder>[];
    var changed = false;
    for (final r in remote) {
      final mine = _byId[r.id];
      if (mine == null || r.updatedAt.isAfter(mine.updatedAt)) {
        _byId[r.id] = r;
        changed = true;
      } else if (mine.updatedAt.isAfter(r.updatedAt)) {
        newer.add(mine);
      }
    }
    if (changed) {
      _save();
      notifyListeners();
    }
    return newer;
  }

  void clear() {
    _byId.clear();
    _save();
    notifyListeners();
  }

  /// Handles a button on a notification. The time it rang for makes a repeat press harmless.
  void act(String action, String id, DateTime? rang) {
    final r = find(id);
    if (r == null || !r.open) return;
    final now = clock();
    if (action == 'done') {
      final movedOn = r.repeat != null && r.done.isNotEmpty && rang != null && r.done.last.isAfter(rang) && r.due!.isAfter(now);
      if (!movedOn) tick(r);
    } else if (action == 'snooze') {
      snooze(r, now.add(Duration(minutes: settings.snoozeMinutes)));
    } else if (action == 'tomorrow') {
      final at = r.rings ?? now;
      snooze(r, DateTime(now.year, now.month, now.day + 1, at.hour, at.minute));
    }
  }

  static final _random = Random.secure();
  static String newId() => [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}
