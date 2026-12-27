import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../model/reminder.dart';
import 'look.dart';
import 'parts.dart';
import 'row.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.onEdit});
  final void Function(Reminder) onEdit;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Kit.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store, _text]),
      builder: (context, _) {
        final g = Ground.of(context);
        final now = store.clock();
        final words = _text.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
        bool hit(Reminder r) {
          final all = [r.title, r.note, r.list ?? '', r.place?.name ?? '', ...r.steps.map((s) => s.text)].join(' ').toLowerCase();
          return words.every(all.contains);
        }

        final open = words.isEmpty ? <Reminder>[] : (store.open.where(hit).toList()..sort((a, b) => (a.rings ?? DateTime(9999)).compareTo(b.rings ?? DateTime(9999))));
        final done = words.isEmpty ? <Reminder>[] : (store.all.where((r) => r.finished && !r.deleted && hit(r)).toList()..sort((a, b) => b.done.last.compareTo(a.done.last)));
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(children: [
                  RoundButton(Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 4),
                  Expanded(child: Field(controller: _text, hint: 'Search everything', autofocus: true, capitals: TextCapitalization.none)),
                ]),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (words.isEmpty)
                      Padding(padding: const EdgeInsets.all(20), child: Text('Looks through names, notes, steps, lists and places, finished ones too.', style: Type.body.copyWith(color: g.faint)))
                    else if (open.isEmpty && done.isEmpty)
                      Padding(padding: const EdgeInsets.all(20), child: Text('Nothing matches “${_text.text.trim()}”.', style: Type.body.copyWith(color: g.faint))),
                    for (final r in open)
                      ReminderRow(
                        key: ValueKey('search${r.id}'),
                        reminder: r,
                        at: r.rings,
                        now: now,
                        showDay: true,
                        onDone: () {
                          HapticFeedback.mediumImpact();
                          store.tick(r);
                          toast(context, 'Done: ${r.title}', undo: () => store.put(r), above: 24);
                        },
                        onLater: () async {
                          final to = await pickSnooze(context, r, now);
                          if (to != null) store.snooze(r, to);
                        },
                        onOpen: () => widget.onEdit(r),
                      ),
                    for (final r in done) DoneRow(title: r.title, at: r.done.last, onUndo: () => store.put(r.copyWith(finished: false, done: [...r.done]..removeLast()))),
                  ],
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
