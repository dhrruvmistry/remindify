import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data/alerts.dart';
import 'data/cloud.dart';
import 'data/store.dart';
import 'ui/home.dart';
import 'ui/look.dart';
import 'ui/sky.dart';
import 'ui/welcome.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store(await storeFile());
  await store.load();
  final alerts = Alerts(store);
  final cloud = Cloud(store);
  runApp(App(store: store, alerts: alerts, cloud: cloud));
}

/// Gives every screen the reminders, notifications and account.
class Kit extends InheritedWidget {
  const Kit({super.key, required this.store, required this.alerts, required this.cloud, required super.child});
  final Store store;
  final Alerts alerts;
  final Cloud cloud;

  static Kit of(BuildContext context) => context.getInheritedWidgetOfExactType<Kit>()!;

  @override
  bool updateShouldNotify(Kit old) => false;
}

class App extends StatefulWidget {
  const App({super.key, required this.store, required this.alerts, required this.cloud});
  final Store store;
  final Alerts alerts;
  final Cloud cloud;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  final _home = GlobalKey<HomeState>();
  late final Timer _minute;
  late bool _dark = isDark(hourOf(widget.store.clock()));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.alerts.onOpen = (id) => WidgetsBinding.instance.addPostFrameCallback((_) => _home.currentState?.openReminder(id));
    widget.alerts.start().catchError((Object e) {
      debugPrint('Notifications are unavailable: $e');
    });
    widget.cloud.start();
    _minute = Timer.periodic(const Duration(seconds: 20), (_) {
      final dark = isDark(hourOf(widget.store.clock()));
      if (dark != _dark) setState(() => _dark = dark);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    widget.store.reloadIfChanged().then((_) => widget.alerts.refresh());
    setState(() => _dark = isDark(hourOf(widget.store.clock())));
  }

  @override
  void dispose() {
    _minute.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.alerts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Kit(
        store: widget.store,
        alerts: widget.alerts,
        cloud: widget.cloud,
        child: MaterialApp(
          title: 'Remindify',
          debugShowCheckedModeBanner: false,
          theme: themeFor(_dark ? Ground.night : Ground.day),
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              // A browser has no status bar, so leave the room one would take.
              data: kIsWeb ? media.copyWith(padding: media.padding.copyWith(top: media.padding.top + 22, bottom: media.padding.bottom + 8)) : media,
              child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6, child: child!),
            );
          },
          home: ListenableBuilder(
            listenable: widget.store,
            builder: (context, _) => widget.store.settings.welcomed ? Home(key: _home) : const Welcome(),
          ),
        ),
      );
}
