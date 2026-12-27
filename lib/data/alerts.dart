import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../logic/plan.dart';
import 'native.dart';
import 'store.dart';

const _portName = 'remindify.actions';
const _category = 'reminder';

Future<File> storeFile() async => File('${(await getApplicationSupportDirectory()).path}/reminders.json');

/// Keeps the phone's waiting notifications matched to the reminders.
class Alerts {
  Alerts(this.store);

  final Store store;
  final _plugin = FlutterLocalNotificationsPlugin();
  Timer? _soon;
  Future<void> _working = Future.value();
  ReceivePort? _port;

  /// Called with the reminder's id when its notification is tapped.
  void Function(String id)? onOpen;

  Future<void> start() async {
    await _setUp(_plugin, (response) => _respond(response));
    final port = _port = ReceivePort();
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);
    port.listen((message) async {
      final [String action, String id, String? rang, SendPort reply] = message as List;
      store.act(action, id, rang == null ? null : DateTime.tryParse(rang));
      await store.saved;
      await refresh();
      reply.send(true);
    });
    store.addListener(_changed);
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) _respond(launch!.notificationResponse!);
    await refresh();
  }

  void _respond(NotificationResponse response) {
    final (id, rang) = _read(response.payload);
    if (id == null) return;
    final action = response.actionId;
    if (action == null || action.isEmpty) {
      onOpen?.call(id);
    } else {
      store.act(action, id, rang);
    }
  }

  void _changed() {
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 250), refresh);
  }

  Future<bool> allow() async {
    if (Platform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  Future<bool> get allowed async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    if (Platform.isIOS) {
      final now = await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.checkPermissions();
      return now?.isEnabled ?? false;
    }
    return await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled() ?? false;
  }

  Future<int> get waiting async => (await _plugin.pendingNotificationRequests()).length;

  /// One at a time, so two refreshes can't leave a mix of old and new.
  Future<void> refresh() => _working = _working.then((_) => _schedule(_plugin, store)).catchError((Object e) {
        debugPrint('Setting notifications failed: $e');
      });

  void dispose() {
    _soon?.cancel();
    _port?.close();
    store.removeListener(_changed);
  }
}

(String?, DateTime?) _read(String? payload) {
  if (payload == null || payload.isEmpty) return (null, null);
  try {
    final json = jsonDecode(payload) as Map;
    return (json['id'] as String?, DateTime.tryParse(json['at'] as String? ?? ''));
  } catch (_) {
    return (null, null);
  }
}

Future<void> _setUp(FlutterLocalNotificationsPlugin plugin, void Function(NotificationResponse)? onResponse) async {
  tzdata.initializeTimeZones();
  await _useLocalZone();
  await plugin.initialize(
    settings: InitializationSettings(
      android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: [
          DarwinNotificationCategory(_category, actions: [
            DarwinNotificationAction.plain('done', 'Done'),
            DarwinNotificationAction.plain('snooze', 'Snooze'),
            DarwinNotificationAction.plain('tomorrow', 'Tomorrow'),
          ]),
        ],
      ),
    ),
    onDidReceiveNotificationResponse: onResponse,
    onDidReceiveBackgroundNotificationResponse: notificationButton,
  );
}

Future<void> _useLocalZone() async {
  try {
    tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
  } catch (_) {
    // An unknown zone name: fall back to one with the same offset, so times are still right today.
    final offset = DateTime.now().timeZoneOffset;
    tz.setLocalLocation(tz.timeZoneDatabase.locations.values.firstWhere(
      (l) => tz.TZDateTime.now(l).timeZoneOffset == offset,
      orElse: () => tz.UTC,
    ));
  }
}

Future<void> _schedule(FlutterLocalNotificationsPlugin plugin, Store store) async {
  await _useLocalZone();
  final now = store.clock();
  final s = store.settings;
  final places = store.open.where((r) => r.place != null).length.clamp(0, 20);
  final alerts = plan(
    store.open,
    now,
    briefing: s.briefing ? (hour: s.briefingHour, minute: s.briefingMinute) : null,
    limit: phoneLimit - (Native.hasPlaces ? places : 0),
  );
  await plugin.cancelAllPendingNotifications();
  for (final a in alerts) {
    await plugin.zonedSchedule(
      id: a.id,
      title: a.title,
      body: a.body.isEmpty ? null : a.body,
      scheduledDate: tz.TZDateTime(tz.local, a.at.year, a.at.month, a.at.day, a.at.hour, a.at.minute, a.at.second),
      payload: jsonEncode({'id': a.reminderId, 'at': a.at.toIso8601String()}),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'reminders',
          'Reminders',
          importance: Importance.max,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          actions: a.reminderId == null
              ? null
              : const [AndroidNotificationAction('done', 'Done'), AndroidNotificationAction('snooze', 'Snooze'), AndroidNotificationAction('tomorrow', 'Tomorrow')],
        ),
        iOS: DarwinNotificationDetails(
          categoryIdentifier: a.reminderId == null ? null : _category,
          threadIdentifier: a.reminderId ?? 'remindify',
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
        ),
      ),
    );
  }
  await Native.watch(store.open);

  // Clear notifications already on the lock screen for things that are done.
  for (final shown in await plugin.getActiveNotifications()) {
    final (id, at) = _read(shown.payload);
    if (id == null || shown.id == null) continue;
    final r = store.find(id);
    final handled = r == null || !r.open || (at != null && r.rings != null && r.rings!.isAfter(at) && r.rings!.isAfter(now));
    if (handled) await plugin.cancel(id: shown.id!);
  }
}

/// Runs when Done or Snooze is pressed on the lock screen, even if the app isn't open.
@pragma('vm:entry-point')
Future<void> notificationButton(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    await _press(response);
  } finally {
    await Native.buttonHandled();
  }
}

Future<void> _press(NotificationResponse response) async {
  final (id, rang) = _read(response.payload);
  final action = response.actionId;
  if (id == null || action == null) return;

  // If the app is alive it makes the change itself, so there is only ever one writer.
  final app = IsolateNameServer.lookupPortByName(_portName);
  if (app != null) {
    final reply = ReceivePort();
    app.send([action, id, rang?.toIso8601String(), reply.sendPort]);
    final heard = await reply.first.timeout(const Duration(seconds: 4), onTimeout: () => false);
    reply.close();
    if (heard == true) return;
  }
  final store = Store(await storeFile());
  await store.load();
  store.act(action, id, rang);
  await store.saved;
  final plugin = FlutterLocalNotificationsPlugin();
  tzdata.initializeTimeZones();
  await _schedule(plugin, store);
}
