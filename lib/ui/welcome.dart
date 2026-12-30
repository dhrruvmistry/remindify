import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../logic/sample.dart';
import '../main.dart';
import 'look.dart';
import 'parts.dart';
import 'sky.dart';

/// First launch: the sun comes up, and one question.
class Welcome extends StatefulWidget {
  const Welcome({super.key});

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> with SingleTickerProviderStateMixin {
  late final _rise = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  double? _moved;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rise.isAnimating || _rise.isCompleted) return;
    MediaQuery.disableAnimationsOf(context) ? _rise.value = 1 : _rise.forward();
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  Future<void> _go({required bool ask}) async {
    final kit = Kit.of(context);
    setState(() => _busy = true);
    if (kIsWeb) {
      if (ask) kit.store.putAll(sampleDay(kit.store.clock(), Store.newId));
    } else if (ask) {
      await kit.alerts.allow();
    }
    kit.store.change(kit.store.settings.copyWith(welcomed: true));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _rise,
        builder: (context, _) {
          final hour = _moved ?? 3.5 + Curves.easeInOutCubic.transform(_rise.value) * 5.5;
          final g = isDark(hour) ? Ground.night : Ground.day;
          final ink = inkOnSky(hour);
          final pad = MediaQuery.paddingOf(context);
          return AnnotatedRegion(
            value: ink == Colors.white ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            child: AnimatedTheme(
              data: themeFor(g),
              child: Builder(
                builder: (context) => Scaffold(
                  body: Column(children: [
                    Expanded(
                      child: SunDrag(
                        hour: hour,
                        onChanged: (h) => setState(() => _moved = h),
                        child: Stack(fit: StackFit.expand, children: [
                          CustomPaint(painter: SkyPainter(hour: hour, ground: Ground.of(context).base, top: pad.top + 250, depth: 90, labels: skyLabels(context))),
                          Padding(
                            padding: EdgeInsets.fromLTRB(24, pad.top + 34, 24, 0),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Semantics(header: true, child: Text('Your day,\nsunrise to\nsunset', style: Type.display.copyWith(color: ink))),
                              const SizedBox(height: 14),
                              Text('Drag the sun to any time and leave a reminder there.', style: Type.body.copyWith(color: ink)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, pad.bottom + 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(kIsWeb ? 'This is the web version. Reminders are saved in this browser and ring only while the page is open.' : 'Remindify needs notifications to reach you when the app is closed.', style: Type.body.copyWith(color: Ground.of(context).faint)),
                        const SizedBox(height: 18),
                        BigButton(kIsWeb ? 'Try a sample day' : 'Turn on notifications', busy: _busy, onTap: () => _go(ask: true)),
                        Press(
                          onTap: _busy ? null : () => _go(ask: false),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(kIsWeb ? 'Start empty' : 'Not now', textAlign: TextAlign.center, style: Type.strong.copyWith(color: Ground.of(context).ink)),
                          ),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
