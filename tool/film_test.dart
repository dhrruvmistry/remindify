// ignore_for_file: curly_braces_in_flow_control_structures

// Saves every frame of two short clips of the real app, for the film in docs/.
// FILM=/some/folder flutter test tool/film_test.dart  (the folder needs empty A and N folders inside)
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart' hide Step;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/data/alerts.dart';
import 'package:remindify/data/cloud.dart';
import 'package:remindify/main.dart';
import 'package:remindify/model/reminder.dart';
import 'package:remindify/ui/home.dart';
import 'package:remindify/ui/look.dart';
import 'package:remindify/ui/sky.dart';
import '../test/support.dart';

final out = Platform.environment['FILM'] ?? '';
double ease(double t) => t <= 0
    ? 0
    : t >= 1
    ? 1
    : (t * t * t * (t * (6 * t - 15) + 10));
final path = SunPath(const Size(402, 438), top: 196, depth: 80);

class Film {
  Film(this.tester, this.name);
  final WidgetTester tester;
  final String name;
  final info = <Map<String, Object?>>[];
  Future<void> frame(double hour, {Offset? touch, double press = 0, double dt = 1 / 60}) async {
    await tester.pump(Duration(microseconds: (dt * 1e6).round()));
    final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final image = await b.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name/${info.length.toString().padLeft(4, '0')}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
    info.add({'h': hour, 'x': touch?.dx, 'y': touch?.dy, 'p': press});
  }

  void save() => File('$out/$name.json').writeAsStringSync(jsonEncode(info));
}

Future<Rig> open(WidgetTester tester, DateTime now, List<Reminder> items) async {
  tester.view.physicalSize = const Size(402 * 2, 874 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final store = testStore(now)..merge(items);
  store.settings = store.settings.copyWith(welcomed: true);
  final alerts = Alerts(store), cloud = Cloud(store);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('shot'),
      child: Kit(
        store: store,
        alerts: alerts,
        cloud: cloud,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: themeFor(Ground.night),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 62, bottom: 34)),
            child: child!,
          ),
          home: const Home(),
        ),
      ),
    ),
  );
  return Rig(store, alerts, cloud);
}

void main() {
  setUpAll(() async {
    await loadFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });
  final d = DateTime(2026, 6, 11);
  DateTime at(int h, [int m = 0]) => DateTime(d.year, d.month, d.day, h, m);
  var n = 0;
  Reminder r(String t, {DateTime? due, String? list, bool important = false, List<DateTime> done = const [], bool finished = false}) =>
      Reminder(id: 'f${n++}', title: t, due: due, list: list, important: important, done: done, finished: finished, updatedAt: d.toUtc());

  testWidgets('A', skip: out.isEmpty, (tester) async {
    final film = Film(tester, 'A');
    await open(tester, at(8, 20), [
      r('Send project report', due: at(11, 30), list: 'Work', important: true),
      r('Lunch with Priya', due: at(13), list: 'Family'),
      r('Gym', due: at(19), list: 'Health'),
      r('Call mum', due: at(20, 30), list: 'Family'),
    ]);
    const start = 8 + 20 / 60;
    // The opening animation, slowed to 3.6 seconds.
    for (var i = 0; i < 216; i++) {
      final t = Curves.easeInOutCubic.transform(min(1, (i + 1) / 216));
      await film.frame(t * start, dt: 1.5 / 216);
    }
    for (var i = 0; i < 30; i++) await film.frame(start);
    for (var i = 0; i < 24; i++) await film.frame(start, touch: path.at(start), press: ease(i / 20));
    final drag = tester.widget<SunDrag>(find.byType(SunDrag));
    drag.onStart?.call();
    for (var i = 0; i < 300; i++) {
      final raw = start + (17.5 - start) * ease((i + 1) / 300);
      tester.widget<SunDrag>(find.byType(SunDrag)).onChanged(i == 299 ? 17.5 : raw);
      await film.frame(raw, touch: path.at(raw), press: 1);
    }
    for (var i = 0; i < 24; i++) await film.frame(17.5, touch: path.at(17.5), press: 1 - ease(i / 18));
    for (var i = 0; i < 36; i++) await film.frame(17.5);
    final button = tester.getCenter(find.textContaining('New at'));
    for (var i = 0; i < 12; i++) await film.frame(17.5, touch: button, press: ease(i / 10));
    final g = await tester.startGesture(button);
    for (var i = 0; i < 8; i++) await film.frame(17.5, touch: button, press: 1);
    await g.up();
    for (var i = 0; i < 40; i++) await film.frame(17.5, touch: button, press: 1 - ease(i / 12));
    film.save();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('N', skip: out.isEmpty, (tester) async {
    final film = Film(tester, 'N');
    await open(tester, at(20, 10), [
      r('Send project report', due: at(11, 30), list: 'Work', done: [at(11, 20)], finished: true),
      r('Lunch with Priya', due: at(13), list: 'Family', done: [at(13, 40)], finished: true),
      r('Pick up the parcel', due: at(17, 30), done: [at(17, 32)], finished: true),
      r('Gym', due: at(19), list: 'Health', done: [at(20)], finished: true),
      r('Call mum', due: at(20, 30), list: 'Family'),
    ]);
    for (var i = 0; i < 30; i++) await tester.pump(const Duration(milliseconds: 100));
    const now = 20 + 1 / 6;
    for (var i = 0; i < 30; i++) await film.frame(now);
    final row = tester.getRect(find.text('Call mum').last);
    File('$out/N.txt').writeAsStringSync('$row');
    final tick = Offset(38, row.center.dy);
    for (var i = 0; i < 20; i++) await film.frame(now, touch: tick, press: ease(i / 16));
    await tester.tapAt(tick);
    for (var i = 0; i < 100; i++) await film.frame(now, touch: tick, press: 1 - ease(i / 14));
    for (var i = 0; i < 24; i++) await film.frame(now, touch: path.at(now), press: ease(i / 18));
    tester.widget<SunDrag>(find.byType(SunDrag)).onStart?.call();
    for (var i = 0; i < 150; i++) {
      final h = now + (23.6 - now) * ease((i + 1) / 150);
      tester.widget<SunDrag>(find.byType(SunDrag)).onChanged(h);
      await film.frame(h, touch: path.at(h), press: 1);
    }
    for (var i = 0; i < 40; i++) await film.frame(23.6, touch: path.at(23.6), press: 1 - ease(i / 18));
    film.save();
    await tester.pumpWidget(const SizedBox());
  });
}
