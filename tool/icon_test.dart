// Draws the app icon: flutter test tool/icon_test.dart
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/ui/look.dart';

void main() {
  testWidgets('icon', (tester) async {
    await tester.runAsync(() async {
      final recorder = PictureRecorder();
      final c = Canvas(recorder);
      const s = 1024.0, horizon = 740.0;
      const sun = Offset(512, 500);
      c.drawRect(const Rect.fromLTWH(0, 0, s, s), Paint()..shader = Gradient.linear(Offset.zero, const Offset(0, horizon), const [Color(0xFF3A2A78), Color(0xFFFF7A4F)]));
      c.drawCircle(sun, 520, Paint()..shader = Gradient.radial(sun, 520, [const Color(0xFFFFE2A0).withValues(alpha: 0.75), const Color(0x00FFE2A0)]));
      c.drawCircle(sun, 286, Paint()..color = sunColor);
      // The hands of a clock, cut into the sun.
      final hand = Paint()..color = const Color(0xFF0D1229)..style = PaintingStyle.stroke..strokeWidth = 54..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
      c.drawPath(Path()..moveTo(512, 330)..lineTo(512, 500)..lineTo(630, 568), hand);
      final hill = Path()..moveTo(0, s)..lineTo(0, 760)..cubicTo(260, 670, 420, 700, 560, 750)..cubicTo(720, 806, 880, 790, s, 720)..lineTo(s, s)..close();
      c.drawPath(hill, Paint()..color = const Color(0xFF0D1229));
      final image = await recorder.endRecording().toImage(1024, 1024);
      File('assets/icon.png').writeAsBytesSync((await image.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
    });
  });
}
