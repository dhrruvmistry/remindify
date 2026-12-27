import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Step;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/data/alerts.dart';
import 'package:remindify/data/cloud.dart';
import 'package:remindify/data/store.dart';
import 'package:remindify/main.dart';
import 'package:remindify/model/reminder.dart';
import 'package:remindify/ui/home.dart';
import 'package:remindify/ui/look.dart';

Future<void> loadFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = File(path).readAsBytesSync();
    await (FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
  }

  await load('Schibsted', 'assets/fonts/SchibstedGrotesk.ttf');
  final flutter = Platform.environment['FLUTTER_ROOT'];
  if (flutter != null) await load('MaterialIcons', '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
}

/// A believable Thursday, for tests and screenshots.
List<Reminder> sample(DateTime now) {
  DateTime at(int day, int h, [int m = 0]) => DateTime(now.year, now.month, now.day + day, h, m);
  var n = 0;
  Reminder r(String title, {DateTime? due, Repeat? repeat, String? list, bool important = false, List<Step> steps = const [], String note = '', Place? place, List<DateTime> done = const [], bool finished = false}) =>
      Reminder(id: 'r${n++}', title: title, due: due, repeat: repeat, list: list, important: important, steps: steps, note: note, place: place, done: done, finished: finished, updatedAt: now.toUtc());
  return [
    r('Take vitamins', due: at(1, 8), repeat: const Repeat(Every.days), list: 'Health', done: [for (var i = 0; i < 40; i++) if (i % 9 != 7) at(-i, 8, i % 6)]),
    r('Send project report', due: at(0, 11, 30), list: 'Work', important: true),
    r('Lunch with Priya', due: at(0, 13), finished: true, done: [at(0, 13, 40)]),
    r('Pick up the parcel', due: at(0, 17, 30), note: 'Collection code is in the email'),
    r('Gym', due: at(0, 19), repeat: const Repeat(Every.weeks, weekdays: {1, 4}), list: 'Health', done: [for (var i = 1; i < 14; i++) at(-7 * i, 20, 5)]),
    r('Call mum', due: at(0, 20, 30), list: 'Family'),
    r('Book the dentist', list: 'Health'),
    r('Pack for the weekend', due: at(1, 18), steps: const [Step('Charger', done: true), Step('Jacket'), Step('Tickets')]),
    r('Pay rent', due: at(4, 9), repeat: Repeat(Every.months, day: at(4, 9).day), important: true),
    r('Return library book', list: 'Family', place: const Place(name: 'City Library', lat: 51.5, lng: -0.1)),
  ];
}

class Rig {
  Rig(this.store, this.alerts, this.cloud);
  final Store store;
  final Alerts alerts;
  final Cloud cloud;
}

Store testStore(DateTime now) => Store(File('${Directory.systemTemp.createTempSync('remindify').path}/reminders.json'), clock: () => now);

Future<Rig> pumpPage(WidgetTester tester, DateTime now, {Widget? page, List<Reminder>? reminders, Ground? ground, double scale = 1}) async {
  tester.view.physicalSize = const Size(402 * 2, 874 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final store = testStore(now);
  store.merge(reminders ?? sample(now));
  store.settings = store.settings.copyWith(welcomed: true);
  final alerts = Alerts(store);
  final cloud = Cloud(store);
  await tester.pumpWidget(RepaintBoundary(
    key: const Key('shot'),
    child: Kit(
      store: store,
      alerts: alerts,
      cloud: cloud,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: themeFor(ground ?? (now.hour < 6 || now.hour > 18 ? Ground.night : Ground.day)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 62, bottom: 34), textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page ?? const Home(),
      ),
    ),
  ));
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(tester.takeException(), isNull);
  return Rig(store, alerts, cloud);
}

/// Saves what's on screen when SHOTS names a folder.
Future<void> shot(WidgetTester tester, String name) async {
  final folder = Platform.environment['SHOTS'];
  if (folder == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
