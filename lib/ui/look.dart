import 'package:flutter/material.dart';

import '../model/reminder.dart';

const sunColor = Color(0xFFFFB81F);

/// The colours of the ground: everything below the horizon.
class Ground extends ThemeExtension<Ground> {
  const Ground({required this.dark, required this.base, required this.raised, required this.ink, required this.faint, required this.late});

  final bool dark;
  final Color base;
  final Color raised;
  final Color ink;
  final Color faint;
  final Color late;

  static const day = Ground(
    dark: false,
    base: Color(0xFFFFFFFF),
    raised: Color(0xFFEDF1F7),
    ink: Color(0xFF0B1020),
    faint: Color(0xFF596175),
    late: Color(0xFFBF2A17),
  );
  static const night = Ground(
    dark: true,
    base: Color(0xFF0D1229),
    raised: Color(0xFF1D2444),
    ink: Color(0xFFF4F5FC),
    faint: Color(0xFFA5ADCB),
    late: Color(0xFFFF9580),
  );

  static Ground of(BuildContext context) => Theme.of(context).extension<Ground>()!;

  @override
  Ground copyWith() => this;

  @override
  Ground lerp(Ground? other, double t) => other == null
      ? this
      : Ground(
          dark: t < 0.5 ? dark : other.dark,
          base: Color.lerp(base, other.base, t)!,
          raised: Color.lerp(raised, other.raised, t)!,
          ink: Color.lerp(ink, other.ink, t)!,
          faint: Color.lerp(faint, other.faint, t)!,
          late: Color.lerp(late, other.late, t)!,
        );
}

ThemeData themeFor(Ground g) => ThemeData(
      brightness: g.dark ? Brightness.dark : Brightness.light,
      fontFamily: 'Schibsted',
      scaffoldBackgroundColor: g.base,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3E7BD6), brightness: g.dark ? Brightness.dark : Brightness.light)
          .copyWith(primary: g.ink, onPrimary: g.base, surface: g.base, onSurface: g.ink),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      textSelectionTheme: TextSelectionThemeData(cursorColor: g.ink, selectionColor: sunColor.withValues(alpha: 0.4), selectionHandleColor: g.ink),
      extensions: [g],
    );

/// Type sizes. One family; weight and size do the work.
abstract final class Type {
  static const display = TextStyle(fontFamily: 'Schibsted', fontSize: 44, height: 1.02, fontVariations: [FontVariation('wght', 800)], fontWeight: FontWeight.w800, letterSpacing: -1.6);
  static const title = TextStyle(fontFamily: 'Schibsted', fontSize: 30, height: 1.12, fontVariations: [FontVariation('wght', 760)], fontWeight: FontWeight.w700, letterSpacing: -0.8);
  static const heading = TextStyle(fontFamily: 'Schibsted', fontSize: 21, height: 1.2, fontVariations: [FontVariation('wght', 720)], fontWeight: FontWeight.w700, letterSpacing: -0.4);
  static const strong = TextStyle(fontFamily: 'Schibsted', fontSize: 17, height: 1.28, fontVariations: [FontVariation('wght', 620)], fontWeight: FontWeight.w600, letterSpacing: -0.15);
  static const body = TextStyle(fontFamily: 'Schibsted', fontSize: 17, height: 1.35, fontVariations: [FontVariation('wght', 440)], fontWeight: FontWeight.w400, letterSpacing: -0.1);
  static const small = TextStyle(fontFamily: 'Schibsted', fontSize: 14.5, height: 1.3, fontVariations: [FontVariation('wght', 480)], fontWeight: FontWeight.w500);
}

String clock(BuildContext context, DateTime t) {
  final minutes = t.minute.toString().padLeft(2, '0');
  if (MediaQuery.alwaysUse24HourFormatOf(context)) return '${t.hour.toString().padLeft(2, '0')}:$minutes';
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$hour:$minutes ${t.hour < 12 ? 'am' : 'pm'}';
}

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

int daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// "Today", "Tomorrow", "Friday", "3 March".
String dayName(DateTime day, DateTime now) {
  final ahead = daysBetween(now, day);
  if (ahead == 0) return 'Today';
  if (ahead == 1) return 'Tomorrow';
  if (ahead == -1) return 'Yesterday';
  if (ahead > 1 && ahead < 7) return weekdayNames[day.weekday - 1];
  return '${day.day} ${monthNames[day.month - 1]}${day.year == now.year ? '' : ' ${day.year}'}';
}

/// "today at 6:40 pm", for the middle of a sentence.
String whenText(BuildContext context, DateTime t, DateTime now) {
  final day = dayName(t, now);
  final word = sameDay(t, now) || daysBetween(now, t).abs() == 1 ? day.toLowerCase() : 'on $day';
  return '$word at ${clock(context, t)}';
}

String until(Duration d) {
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return 'in ${d.inMinutes} min';
  final hours = d.inHours, minutes = d.inMinutes % 60;
  if (hours < 24) return minutes == 0 || hours > 5 ? 'in $hours hr' : 'in $hours hr $minutes min';
  return 'in ${d.inDays} ${d.inDays == 1 ? 'day' : 'days'}';
}
