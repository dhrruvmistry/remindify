import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../logic/plan.dart';
import 'file_web.dart';
import 'store.dart';

Future<File> storeFile() async => File('remindify.reminders');

/// A web page can't leave notifications waiting, so this one rings them itself while it is open.
class Alerts {
  Alerts(this.store);

  final Store store;
  Timer? _tick;
  late DateTime _checked;

  /// Called with the reminder's id when its notification is clicked.
  void Function(String id)? onOpen;

  Future<void> start() async {
    _checked = store.clock();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
  }

  bool get _supported => globalContext.has('Notification');

  Future<bool> allow() async => _supported && (await web.Notification.requestPermission().toDart).toDart == 'granted';

  Future<bool> get allowed async => _supported && web.Notification.permission == 'granted';

  /// Shows whatever came due since the last look.
  Future<void> refresh() async {
    final now = store.clock();
    final since = _checked;
    _checked = now;
    if (!await allowed) return;
    final s = store.settings;
    final due = plan(store.open, since, briefing: s.briefing ? (hour: s.briefingHour, minute: s.briefingMinute) : null);
    for (final a in due.where((a) => !a.at.isAfter(now))) {
      try {
        final shown = web.Notification(a.title, web.NotificationOptions(body: a.body, icon: 'icons/Icon-192.png', tag: '${a.id}'));
        shown.onclick = ((web.Event _) {
          web.window.focus();
          shown.close();
          if (a.reminderId != null) onOpen?.call(a.reminderId!);
        }).toJS;
      } catch (e) {
        // Phone browsers offer the permission but not this kind of notification.
        debugPrint('Notifications are unavailable: $e');
      }
    }
  }

  void dispose() => _tick?.cancel();
}
