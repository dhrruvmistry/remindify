import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode, CupertinoTheme, CupertinoThemeData;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'look.dart';

/// Shrinks a touch while pressed, so every button answers the finger.
class Press extends StatefulWidget {
  const Press({super.key, required this.onTap, required this.child, this.label, this.selected, this.onLongPress});
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final String? label;
  final bool? selected;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  void _set(bool v) => setState(() => _down = v);

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        enabled: widget.onTap != null,
        selected: widget.selected,
        label: widget.label,
        excludeSemantics: widget.label != null,
        onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onTapDown: widget.onTap == null ? null : (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          child: AnimatedScale(scale: _down ? 0.96 : 1, duration: const Duration(milliseconds: 110), curve: Curves.easeOut, child: widget.child),
        ),
      );
}

/// The one main action on a screen: solid, wide, hard to miss.
class BigButton extends StatelessWidget {
  const BigButton(this.text, {super.key, required this.onTap, this.busy = false, this.color, this.textColor});
  final String text;
  final VoidCallback? onTap;
  final bool busy;
  final Color? color;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final on = onTap != null && !busy;
    return Press(
      onTap: on ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(color: on || busy ? color ?? g.ink : g.raised, borderRadius: BorderRadius.circular(14)),
        child: Center(
          heightFactor: 1,
          child: busy
            ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: textColor ?? g.base))
            : Text(text, textAlign: TextAlign.center, style: Type.strong.copyWith(fontSize: 18, color: on ? textColor ?? g.base : g.faint)),
        ),
      ),
    );
  }
}

/// A quiet action in words. The line sits clear of the letters.
class TextLink extends StatelessWidget {
  const TextLink(this.text, {super.key, required this.onTap, this.color, this.size = 15.5});
  final String text;
  final VoidCallback onTap;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Ground.of(context).ink;
    return Press(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: ink, width: 1.6))),
          child: Text(text, style: Type.strong.copyWith(fontSize: size, color: ink)),
        ),
      ),
    );
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, {super.key, required this.label, required this.onTap, this.color, this.background});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        label: label,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(shape: BoxShape.circle, color: background),
          child: Icon(icon, size: 25, color: color ?? Ground.of(context).ink),
        ),
      );
}

/// A small choice. Filled when it's set.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.icon, required this.onTap, this.on = false});
  final String text;
  final IconData? icon;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final color = on ? g.base : g.ink;
    return Press(
      onTap: onTap,
      label: text,
      selected: on,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(color: on ? g.ink : g.raised, borderRadius: BorderRadius.circular(22)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 19, color: color), const SizedBox(width: 7)],
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.strong.copyWith(fontSize: 15.5, color: color))),
        ]),
      ),
    );
  }
}

/// A solid sheet from the bottom.
Future<T?> openSheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext) builder}) {
  final theme = Theme.of(context);
  final g = Ground.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: g.base,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (context) => Theme(
      data: theme,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(header: true, child: Text(title, style: Type.title.copyWith(fontSize: 26, color: g.ink))),
                const SizedBox(height: 16),
                Builder(builder: builder),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class SheetRow extends StatelessWidget {
  const SheetRow(this.text, {super.key, this.icon, this.trailing, this.detail, required this.onTap, this.on = false, this.color});
  final String text;
  final String? detail;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool on;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 24, color: color ?? g.ink), const SizedBox(width: 16)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(text, style: Type.strong.copyWith(color: color ?? g.ink)),
              if (detail != null && detail!.isNotEmpty) Text(detail!, style: Type.small.copyWith(color: g.faint)),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!] else if (on) Icon(Icons.check_rounded, color: g.ink),
        ]),
      ),
    );
    return onTap == null ? row : Press(onTap: onTap, selected: on ? true : null, child: row);
  }
}

class Field extends StatelessWidget {
  const Field({super.key, required this.controller, required this.hint, this.autofocus = false, this.obscure = false, this.lines = 1, this.type, this.onChanged, this.onSubmitted, this.icon, this.autofill, this.capitals = TextCapitalization.sentences});
  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  final bool obscure;
  final int lines;
  final TextInputType? type;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final IconData? icon;
  final Iterable<String>? autofill;
  final TextCapitalization capitals;

  @override
  Widget build(BuildContext context) {
    final g = Ground.of(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: obscure,
      minLines: 1,
      maxLines: obscure ? 1 : lines,
      keyboardType: type,
      autofillHints: autofill,
      autocorrect: type != TextInputType.emailAddress && !obscure,
      textCapitalization: capitals,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: Type.body.copyWith(color: g.ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: Type.body.copyWith(color: g.faint),
        filled: true,
        fillColor: g.raised,
        prefixIcon: icon == null ? null : Icon(icon, color: g.faint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: g.ink, width: 2)),
      ),
    );
  }
}

/// A wheel for an exact time.
Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay start, {String title = 'Exact time'}) {
  var chosen = start;
  return openSheet<TimeOfDay>(
    context,
    title: title,
    builder: (context) {
      final g = Ground.of(context);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 200,
          child: CupertinoTheme(
            data: CupertinoThemeData(brightness: g.dark ? Brightness.dark : Brightness.light),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.time,
              use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
              initialDateTime: DateTime(2000, 1, 1, start.hour, start.minute),
              onDateTimeChanged: (d) => chosen = TimeOfDay.fromDateTime(d),
            ),
          ),
        ),
        const SizedBox(height: 14),
        BigButton('Set time', onTap: () => Navigator.pop(context, chosen)),
      ]);
    },
  );
}

/// A short message above the bottom button, with a way back.
void toast(BuildContext context, String text, {VoidCallback? undo, double above = 84}) {
  final g = Ground.of(context);
  final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
  messenger.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    elevation: 0,
    backgroundColor: g.raised,
    margin: EdgeInsets.fromLTRB(16, 0, 16, above),
    padding: const EdgeInsets.only(left: 18, right: 6),
    duration: const Duration(seconds: 4),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    content: Row(children: [
      Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: Type.strong.copyWith(fontSize: 16, color: g.ink)))),
      if (undo != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextLink('Undo', onTap: () {
            HapticFeedback.selectionClick();
            messenger.hideCurrentSnackBar();
            undo();
          }),
        ),
    ]),
  ));
}
