import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../model/reminder.dart';

class FoundPlace {
  const FoundPlace(this.name, this.detail, this.lat, this.lng);
  final String name;
  final String detail;
  final double lat;
  final double lng;
}

/// Location reminders and place search, done by the iPhone itself. Nothing goes to a third party.
abstract final class Native {
  static const _channel = MethodChannel('remindify/native');
  static bool get hasPlaces => !kIsWeb && Platform.isIOS;

  static Future<List<FoundPlace>> search(String text) async {
    if (!hasPlaces) return const [];
    final found = await _channel.invokeListMethod<Map<Object?, Object?>>('search', text) ?? const [];
    return [for (final f in found) FoundPlace(f['name']! as String, f['detail']! as String, f['lat']! as double, f['lng']! as double)];
  }

  /// Where the phone is now, after asking permission. Null if that was refused or can't be found.
  static Future<FoundPlace?> here() async {
    if (!hasPlaces) return null;
    final f = await _channel.invokeMapMethod<String, Object?>('here');
    return f == null ? null : FoundPlace(f['name']! as String, f['detail']! as String, f['lat']! as double, f['lng']! as double);
  }

  /// Asks to use location. Place reminders never fire without it.
  static Future<bool> allowLocation() async => hasPlaces && (await _channel.invokeMethod<bool>('allowLocation') ?? false);

  /// iPhones watch 20 places at most.
  static Future<void> watch(Iterable<Reminder> reminders) async {
    if (!hasPlaces) return;
    await _channel.invokeMethod<void>('watch', [
      for (final r in reminders.where((r) => r.open && r.place != null).take(20))
        {'id': r.id, 'title': r.title, 'body': r.place!.label, ...r.place!.toJson()},
    ]);
  }

  /// Tells iOS a notification button's work is saved, so it can put the app back to sleep.
  static Future<void> buttonHandled() async {
    if (Platform.isIOS) await _channel.invokeMethod<void>('buttonHandled');
  }

  static Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');
}
