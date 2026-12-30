import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/cloud.dart';
import '../data/native.dart';
import '../logic/insights.dart';
import '../main.dart';
import '../model/reminder.dart';
import 'look.dart';
import 'parts.dart';
import 'row.dart';
import 'sky.dart';

const _device = kIsWeb ? 'browser' : 'phone';

/// What you've finished, and the settings.
class YouPage extends StatefulWidget {
  const YouPage({super.key});

  @override
  State<YouPage> createState() => _YouPageState();
}

class _YouPageState extends State<YouPage> with WidgetsBindingObserver {
  bool? _allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final allowed = await Kit.of(context).alerts.allowed;
    if (mounted) setState(() => _allowed = allowed);
  }

  @override
  Widget build(BuildContext context) {
    final kit = Kit.of(context);
    final store = kit.store;
    return ListenableBuilder(
      listenable: Listenable.merge([store, kit.cloud]),
      builder: (context, _) {
        final g = Ground.of(context);
        final now = store.clock();
        final s = store.settings;
        final stats = Insights(store.all, now);
        final streak = stats.streak;
        final summary = stats.total == 0
            ? 'Finish something and it shows up here.'
            : [
                '${stats.total} finished so far.',
                if (streak > 1) '$streak days in a row${stats.best > streak ? ', and your best is ${stats.best}' : ', your best yet'}.',
                if (stats.bestHour != null) 'You get most done around ${clock(context, DateTime(2000, 1, 1, stats.bestHour!)).replaceFirst(':00', '')}.',
              ].join(' ');
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: ListView(padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.paddingOf(context).bottom + 30), children: [
              Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-12, 0), child: RoundButton(Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)))),
              const SizedBox(height: 6),
              Semantics(header: true, child: Text(summary, style: Type.title.copyWith(fontSize: 27, color: g.ink))),
              if (stats.total > 0) ...[
                const SizedBox(height: 26),
                Semantics(
                  label: 'Chart of when you finish things, by hour of the day',
                  child: SizedBox(height: 132, child: CustomPaint(painter: _HoursPainter(stats.perHour, g, skyLabels(context)), size: Size.infinite)),
                ),
                const SizedBox(height: 28),
                Semantics(
                  label: 'The last 18 weeks. ${stats.perDay.length} days with something finished.',
                  child: SizedBox(height: 118, child: CustomPaint(painter: _WeeksPainter(stats.perDay, now, g), size: Size.infinite)),
                ),
                const SizedBox(height: 6),
                Text('The last 18 weeks. Darker days had more finished.', style: Type.small.copyWith(color: g.faint)),
                const SizedBox(height: 10),
                SheetRow('Everything you\'ve finished', icon: Icons.done_all_rounded, trailing: Icon(Icons.chevron_right_rounded, color: g.faint), onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const HistoryPage()))),
              ],
              const SizedBox(height: 26),
              Semantics(header: true, child: Text('Notifications', style: Type.heading.copyWith(color: g.ink))),
              if (_allowed == false)
                SheetRow('Notifications are off', detail: kIsWeb ? 'Turn them on to hear reminders while this page is open' : 'Reminders can\'t reach you until they\'re on', icon: Icons.notifications_off_outlined, color: g.late, onTap: () async {
                  if (!await kit.alerts.allow()) {
                    if (!kIsWeb) {
                      await Native.openSettings();
                    } else if (context.mounted) {
                      toast(context, 'Allow notifications for this site in your browser\'s settings', above: 24);
                    }
                  }
                  await _check();
                }),
              SheetRow(
                'Morning summary',
                detail: 'What\'s on today, at ${clock(context, DateTime(2000, 1, 1, s.briefingHour, s.briefingMinute))}',
                icon: Icons.wb_twilight_rounded,
                onTap: () async {
                  final t = await pickTime(context, TimeOfDay(hour: s.briefingHour, minute: s.briefingMinute), title: 'Morning summary');
                  if (t != null) store.change(store.settings.copyWith(briefing: true, briefingHour: t.hour, briefingMinute: t.minute));
                },
                trailing: Switch(value: s.briefing, activeTrackColor: g.ink, thumbColor: WidgetStatePropertyAll(s.briefing ? g.base : g.faint), onChanged: (v) => store.change(s.copyWith(briefing: v))),
              ),
              SheetRow(
                'Snooze button',
                detail: 'Waits ${s.snoozeMinutes} minutes',
                icon: Icons.snooze_rounded,
                onTap: () async {
                  final m = await openSheet<int>(context, title: 'Snooze for', builder: (context) => Column(children: [for (final m in const [5, 10, 15, 30, 60]) SheetRow('$m minutes', on: s.snoozeMinutes == m, onTap: () => Navigator.pop(context, m))]));
                  if (m != null) store.change(store.settings.copyWith(snoozeMinutes: m));
                },
                trailing: Icon(Icons.chevron_right_rounded, color: g.faint),
              ),
              const SizedBox(height: 26),
              Semantics(header: true, child: Text('Backup', style: Type.heading.copyWith(color: g.ink))),
              if (kit.cloud.user == null)
                SheetRow('Sign in to back up', detail: 'Optional. Keeps reminders safe and the same on every phone', icon: Icons.cloud_outlined, trailing: Icon(Icons.chevron_right_rounded, color: g.faint), onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const AccountPage(), fullscreenDialog: true)))
              else ...[
                SheetRow(
                  kit.cloud.user!.email ?? 'Signed in',
                  detail: switch (kit.cloud.state) { SyncState.synced => 'Everything is backed up', SyncState.failed => 'Backup stopped. It will try again when you reopen the app', _ => 'Backing up' },
                  icon: kit.cloud.state == SyncState.failed ? Icons.cloud_off_rounded : Icons.cloud_done_outlined,
                  onTap: null,
                ),
                SheetRow('Sign out', detail: 'Removes reminders from this $_device. They stay in your account', icon: Icons.logout_rounded, onTap: () async {
                  var keep = false;
                  if (!await kit.cloud.allSent) {
                    if (!context.mounted) return;
                    final go = await openSheet<bool>(
                      context,
                      title: 'Not everything is backed up',
                      builder: (context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('Some changes haven\'t reached your account. You can sign out and keep your reminders on this $_device.', style: Type.body.copyWith(color: Ground.of(context).ink)),
                        const SizedBox(height: 18),
                        BigButton('Sign out and keep them here', onTap: () => Navigator.pop(context, true)),
                      ]),
                    );
                    if (go != true) return;
                    keep = true;
                  }
                  final problem = await kit.cloud.signOut(keep: keep);
                  if (problem != null && context.mounted) toast(context, problem, above: 24);
                }),
                SheetRow('Delete account', detail: 'Erases the backup. Reminders stay on this $_device', icon: Icons.delete_outline_rounded, color: g.late, onTap: () => _delete(context, kit.cloud)),
              ],
              const SizedBox(height: 26),
              Text(kIsWeb ? 'This is the web version. Reminders are saved in this browser and ring only while the page is open. Place reminders and lock-screen buttons are in the phone app.' : 'Remindify works without an account or a connection. Place search and maps come from Apple.', style: Type.small.copyWith(color: g.faint)),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _delete(BuildContext context, Cloud cloud) async {
    final password = TextEditingController();
    String? problem;
    var busy = false;
    await openSheet<void>(
      context,
      title: 'Delete your account?',
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          final g = Ground.of(context);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('This erases the backup for good. Enter your password to confirm.', style: Type.body.copyWith(color: g.ink)),
            const SizedBox(height: 14),
            Field(controller: password, hint: 'Password', obscure: true),
            if (problem != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(problem!, style: Type.small.copyWith(color: g.late))),
            const SizedBox(height: 14),
            BigButton('Delete account', color: g.late, textColor: g.base, busy: busy, onTap: () async {
              set(() => busy = true);
              final p = await cloud.deleteAccount(password.text);
              if (!context.mounted) return;
              if (p == null) return Navigator.pop(context);
              set(() {
                busy = false;
                problem = p;
              });
            }),
          ]);
        },
      ),
    );
  }
}

/// Bars standing on a strip coloured like the sky at each hour.
class _HoursPainter extends CustomPainter {
  _HoursPainter(this.hours, this.g, this.labels);
  final List<int> hours;
  final Ground g;
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    final most = hours.reduce(max);
    final w = size.width / 24;
    final base = size.height - 34;
    for (var h = 0; h < 24; h++) {
      final (top, bottom) = skyAt(h + 0.5);
      canvas.drawRect(Rect.fromLTWH(h * w, base, w + 0.6, 10), Paint()..color = Color.lerp(top, bottom, 0.4)!);
      if (hours[h] == 0) continue;
      final height = max(5.0, hours[h] / most * (base - 6));
      canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(h * w + 1.5, base - 2 - height, w - 3, height), topLeft: const Radius.circular(4), topRight: const Radius.circular(4)), Paint()..color = g.ink);
    }
    for (final (i, h) in [6, 12, 18].indexed) {
      final t = TextPainter(text: TextSpan(text: labels[i], style: Type.small.copyWith(fontSize: 12.5, color: g.faint)), textDirection: TextDirection.ltr)..layout();
      t.paint(canvas, Offset(h * w - t.width / 2, base + 15));
    }
  }

  @override
  bool shouldRepaint(_HoursPainter old) => true;
}

class _WeeksPainter extends CustomPainter {
  _WeeksPainter(this.perDay, this.now, this.g);
  final Map<DateTime, int> perDay;
  final DateTime now;
  final Ground g;

  @override
  void paint(Canvas canvas, Size size) {
    const weeks = 18, gap = 3.0;
    final w = (size.width - gap * (weeks - 1)) / weeks;
    final h = (size.height - gap * 6) / 7;
    for (var week = 0; week < weeks; week++) {
      for (var d = 0; d < 7; d++) {
        final day = DateTime(now.year, now.month, now.day - now.weekday + 1 - 7 * (weeks - 1 - week) + d);
        if (day.isAfter(now)) continue;
        final n = perDay[day] ?? 0;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(week * (w + gap), d * (h + gap), w, h), const Radius.circular(3.5)),
          Paint()..color = n == 0 ? g.raised : Color.lerp(g.raised, g.ink, 0.25 + 0.75 * min(n, 5) / 5)!,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WeeksPainter old) => true;
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final store = Kit.of(context).store;
    final now = store.clock();
    final all = [for (final r in store.all) if (!r.deleted) for (final d in r.done) (d, r)]..sort((a, b) => b.$1.compareTo(a.$1));
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 8),
            child: Row(children: [
              RoundButton(Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)),
              const SizedBox(width: 6),
              Semantics(header: true, child: Text('Finished', style: Type.title.copyWith(fontSize: 26, color: g.ink))),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: all.length,
              itemBuilder: (context, i) {
                final (t, r) = all[i];
                final first = i == 0 || !sameDay(all[i - 1].$1, t);
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (first) Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 4), child: Text(dayName(t, now), style: Type.heading.copyWith(color: g.ink))),
                  DoneRow(title: r.title, at: t),
                ]);
              },
            ),
          ),
        ]),
      ),
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _new = true;
  bool _busy = false;
  String? _problem;
  String? _news;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final cloud = Kit.of(context).cloud;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = _news = null;
    });
    final problem = await (_new ? cloud.signUp : cloud.signIn)(_email.text, _password.text);
    if (!mounted) return;
    if (problem == null) {
      TextInput.finishAutofillContext();
      return Navigator.pop(context);
    }
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<void> _reset() async {
    if (_email.text.trim().isEmpty) return setState(() => _problem = 'Enter your email first.');
    final problem = await Kit.of(context).cloud.resetPassword(_email.text);
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _news = problem == null ? 'If that email has an account, a link to reset the password is on its way.' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    return Scaffold(
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
            Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-12, 0), child: RoundButton(Icons.close_rounded, label: 'Close', onTap: () => Navigator.pop(context)))),
            const SizedBox(height: 10),
            Semantics(header: true, child: Text(_new ? 'Back up your reminders' : 'Sign in', style: Type.title.copyWith(color: g.ink))),
            const SizedBox(height: 22),
            Field(controller: _email, hint: 'Email', type: TextInputType.emailAddress, autofill: const [AutofillHints.email], capitals: TextCapitalization.none),
            const SizedBox(height: 10),
            Field(controller: _password, hint: _new ? 'Choose a password' : 'Password', obscure: true, autofill: [_new ? AutofillHints.newPassword : AutofillHints.password], onSubmitted: (_) => _go()),
            if (_problem != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_problem!, style: Type.strong.copyWith(fontSize: 15.5, color: g.late))),
            if (_news != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_news!, style: Type.body.copyWith(color: g.ink))),
            const SizedBox(height: 20),
            BigButton(_new ? 'Create account' : 'Sign in', busy: _busy, onTap: _go),
            const SizedBox(height: 8),
            Press(
              onTap: () => setState(() {
                _new = !_new;
                _problem = _news = null;
              }),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(_new ? 'I already have an account' : 'Create an account', textAlign: TextAlign.center, style: Type.strong.copyWith(color: g.ink))),
            ),
            if (!_new) Press(onTap: _reset, child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('Forgot password', textAlign: TextAlign.center, style: Type.strong.copyWith(color: g.ink)))),
          ]),
        ),
      ),
    );
  }
}
