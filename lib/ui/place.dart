import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/native.dart';
import '../main.dart';
import '../model/reminder.dart';
import 'look.dart';
import 'parts.dart';

/// Choose somewhere on the map. Returns a [Place], or 'none' to remove it.
class PlacePage extends StatefulWidget {
  const PlacePage({super.key, this.place, this.query = '', this.leaving = false});
  final Place? place;
  final String query;
  final bool leaving;

  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage> {
  late final _text = TextEditingController(text: widget.query);
  late Place? _place = widget.place;
  late bool _leaving = widget.place?.leaving ?? widget.leaving;
  List<FoundPlace>? _found;
  String? _problem;
  bool _refused = false;
  bool _busy = false;
  MethodChannel? _map;
  Timer? _pause;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    Native.allowLocation().then((_) {
      if (mounted && widget.query.isNotEmpty) _search(widget.query);
    });
  }

  @override
  void dispose() {
    _pause?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _pause?.cancel();
    if (text.trim().length < 2) return setState(() => _found = null);
    _pause = Timer(const Duration(milliseconds: 350), () => _search(text.trim()));
  }

  Future<void> _search(String text) async {
    final asked = ++_asked;
    try {
      final found = await Native.search(text);
      if (!mounted || asked != _asked) return;
      setState(() {
        _found = found;
        _problem = found.isEmpty ? 'Nothing found for “$text”. Try a street or a town.' : null;
      });
    } on PlatformException {
      if (mounted && asked == _asked) setState(() => _problem = 'Search needs a connection. You can still tap the map.');
    }
  }

  void _use(String name, double lat, double lng, {bool move = true}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _place = Place(name: name, lat: lat, lng: lng, radius: _place?.radius ?? 150, leaving: _leaving);
      _found = null;
      _problem = null;
    });
    _show(move: move);
  }

  void _show({bool move = true}) {
    final p = _place;
    if (p != null) _map?.invokeMethod<void>('show', {...p.toJson(), 'dark': Ground.of(context).dark, 'move': move});
  }

  Future<void> _here() async {
    setState(() => _busy = true);
    final here = await Native.here();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (here == null) _problem = 'Couldn\'t find where you are. Search for a place instead.';
    });
    if (here != null) _use(here.name, here.lat, here.lng);
  }

  Future<void> _done() async {
    // Place reminders can't fire without location, so ask now rather than fail quietly later.
    final allowed = await Native.allowLocation();
    if (!mounted) return;
    if (!allowed) {
      return setState(() {
        _refused = true;
        _problem = 'Location is off for Remindify, so this reminder wouldn\'t go off.';
      });
    }
    Navigator.pop(context, _place!.copyWith(leaving: _leaving));
  }

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final pad = MediaQuery.paddingOf(context);
    final p = _place;
    final known = <String, Place>{for (final r in Kit.of(context).store.all) if (r.place != null) r.place!.name: r.place!}.values.take(6);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(children: [
        Positioned.fill(
          bottom: 250,
          child: p == null
              ? Container(
                  color: g.raised,
                  padding: EdgeInsets.fromLTRB(20, pad.top + 150, 20, 0),
                  child: _found != null ? null : ListView(padding: EdgeInsets.zero, children: [
                    SheetRow('Where I am now', icon: Icons.my_location_rounded, trailing: _busy ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: g.ink)) : null, onTap: _busy ? null : _here),
                    for (final k in known) SheetRow(k.name, icon: Icons.history_rounded, onTap: () => _use(k.name, k.lat, k.lng)),
                  ]),
                )
              : UiKitView(
                  viewType: 'remindify/map',
                  creationParams: {...p.toJson(), 'dark': g.dark},
                  creationParamsCodec: const StandardMessageCodec(),
                  gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
                  onPlatformViewCreated: (id) {
                    _map = MethodChannel('remindify/map/$id')
                      ..setMethodCallHandler((call) async {
                        if (call.method != 'moved' || !mounted) return;
                        final to = call.arguments as Map;
                        HapticFeedback.selectionClick();
                        _use(to['name'] as String, to['lat'] as double, to['lng'] as double, move: false);
                      });
                    _show();
                  },
                ),
        ),
        Positioned(
          left: 12,
          right: 12,
          top: pad.top + 8,
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            decoration: BoxDecoration(color: g.base, borderRadius: BorderRadius.circular(18)),
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                RoundButton(Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)),
                const SizedBox(width: 4),
                Expanded(child: Field(controller: _text, hint: 'Shop, street or town', autofocus: p == null && widget.query.isEmpty, onChanged: _typed)),
              ]),
              if (_found != null)
                Flexible(
                  child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 6, 12, 4), children: [
                    for (final f in _found!) SheetRow(f.name, detail: f.detail, icon: Icons.place_outlined, onTap: () => _use(f.name, f.lat, f.lng)),
                  ]),
                ),
            ]),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            constraints: const BoxConstraints(minHeight: 250),
            color: g.base,
            padding: EdgeInsets.fromLTRB(20, 18, 20, pad.bottom + 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(p?.name ?? 'Pick a place', maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.heading.copyWith(color: g.ink)),
              const SizedBox(height: 12),
              if (_problem != null)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_problem!, style: Type.small.copyWith(color: g.late))),
              Row(children: [
                Pill('Arriving', on: !_leaving, onTap: () => setState(() => _leaving = false)),
                const SizedBox(width: 8),
                Pill('Leaving', on: _leaving, onTap: () => setState(() => _leaving = true)),
                const Spacer(),
                if (widget.place != null)
                  Press(onTap: () => Navigator.pop(context, 'none'), child: Padding(padding: const EdgeInsets.all(10), child: Text('Remove', style: Type.strong.copyWith(color: g.late)))),
              ]),
              if (p != null)
                Row(children: [
                  SizedBox(width: 92, child: Text('Within ${p.radius >= 1000 ? '1 km' : '${p.radius.round()} m'}', style: Type.small.copyWith(color: g.faint))),
                  Expanded(
                    child: Slider(
                      value: p.radius.clamp(100, 1000),
                      min: 100,
                      max: 1000,
                      divisions: 18,
                      activeColor: g.ink,
                      inactiveColor: g.raised,
                      label: '${p.radius.round()} m',
                      onChanged: (v) {
                        setState(() => _place = p.copyWith(radius: v));
                        _show(move: false);
                      },
                      onChangeEnd: (_) => _show(),
                    ),
                  ),
                ]),
              const SizedBox(height: 10),
              if (_refused)
                BigButton('Open Settings', onTap: Native.openSettings)
              else
                BigButton(p == null ? 'Search or use where you are' : 'Remind me when ${_leaving ? 'leaving' : 'arriving'}', onTap: p == null ? null : _done),
            ]),
          ),
        ),
      ]),
    );
  }
}
