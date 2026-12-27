import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/ui/compose.dart';
import 'package:remindify/ui/month.dart';
import 'package:remindify/ui/sky.dart';
import 'package:remindify/ui/welcome.dart';
import 'package:remindify/ui/you.dart';

import 'support.dart';

final thursday = DateTime(2026, 6, 11, 14, 20);

void main() {
  setUpAll(loadFonts);

  testWidgets('home through the day', (tester) async {
    for (final h in [6, 9, 14, 18, 22]) {
      await pumpPage(tester, DateTime(2026, 6, 11, h, 20));
      expect(find.text('Today'), findsWidgets);
      await shot(tester, 'home-$h');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('dragging the sun offers that time, and it carries into a new reminder', (tester) async {
    final rig = await pumpPage(tester, thursday);
    await tester.drag(find.byType(SunDrag), const Offset(60, 0));
    await tester.pumpFrames(tester.widget(find.byKey(const Key('shot'))), const Duration(milliseconds: 500));
    expect(find.textContaining('New at '), findsOneWidget);
    await shot(tester, 'home-dragged');
    await tester.tap(find.textContaining('New at '));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.enterText(find.byType(TextField).first, 'Water the plants');
    await tester.pumpFrames(tester.widget(find.byKey(const Key('shot'))), const Duration(milliseconds: 500));
    await shot(tester, 'compose-dragged');
    await tester.tap(find.textContaining('Remind me today at'));
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final made = rig.store.open.singleWhere((r) => r.title == 'Water the plants');
    expect(made.due!.isAfter(thursday), true);
    expect(find.text('Water the plants'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('typing a sentence sets everything', (tester) async {
    final rig = await pumpPage(tester, thursday, page: const Compose());
    await tester.enterText(find.byType(TextField).first, 'Call mum tomorrow at 6pm every week #family');
    await tester.pumpFrames(tester.widget(find.byKey(const Key('shot'))), const Duration(milliseconds: 500));
    expect(find.text('Saves as “Call mum”'), findsOneWidget);
    await shot(tester, 'compose-typed');
    await tester.tap(find.text('Remind me tomorrow at 6:00 pm'));
    await tester.pump();
    final made = rig.store.open.singleWhere((r) => r.title == 'Call mum' && r.repeat != null);
    expect((made.due, made.list), (DateTime(2026, 6, 12, 18), 'Family'));
  });

  testWidgets('steps can be typed one after another', (tester) async {
    final rig = await pumpPage(tester, thursday, page: const Compose());
    await tester.enterText(find.byType(TextField).first, 'Pack');
    await tester.tap(find.text('Steps'));
    await tester.pumpFrames(tester.widget(find.byKey(const Key('shot'))), const Duration(milliseconds: 300));
    for (final s in ['Socks', 'Charger', 'Book']) {
      expect(tester.testTextInput.hasAnyClients, true);
      tester.testTextInput.enterText(s);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Save for any time'));
    await tester.pump();
    expect(rig.store.open.singleWhere((r) => r.title == 'Pack').steps.map((s) => s.text), ['Socks', 'Charger', 'Book']);
  });

  testWidgets('ticking and undoing', (tester) async {
    final rig = await pumpPage(tester, thursday);
    final before = rig.store.open.length;
    await tester.drag(find.text('Send project report'), const Offset(300, 0));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(rig.store.open.length, before - 1);
    await shot(tester, 'home-ticked');
    await tester.tap(find.text('Undo'));
    await tester.pumpFrames(tester.widget(find.byKey(const Key('shot'))), const Duration(milliseconds: 500));
    expect(rig.store.open.length, before);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('other screens', (tester) async {
    await pumpPage(tester, thursday, page: const YouPage());
    await shot(tester, 'you');
    await pumpPage(tester, thursday, page: MonthPage(key: UniqueKey(), start: thursday));
    await shot(tester, 'month');
    await pumpPage(tester, thursday, page: const Welcome());
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'welcome');
    await pumpPage(tester, thursday, page: Compose(key: UniqueKey()));
    await shot(tester, 'compose-empty');
    await pumpPage(tester, thursday, page: AccountPage(key: UniqueKey()));
    await shot(tester, 'account');
  });

  testWidgets('empty day and large text fit', (tester) async {
    await pumpPage(tester, thursday, reminders: []);
    expect(find.text('A clear day'), findsOneWidget);
    await shot(tester, 'home-empty');
    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester, thursday, scale: 1.6);
    await shot(tester, 'home-large');
    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester, thursday, scale: 1.6, page: const Compose());
    await shot(tester, 'compose-large');
  });
}
