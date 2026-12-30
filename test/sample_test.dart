import 'package:flutter_test/flutter_test.dart';
import 'package:remindify/logic/sample.dart';

void main() {
  test('the sample day never starts with anything late', () {
    for (var hour = 0; hour < 24; hour++) {
      final now = DateTime(2026, 12, 30, hour, 45);
      var n = 0;
      final day = sampleDay(now, () => '${n++}');
      expect(day.map((r) => r.id).toSet().length, day.length);
      for (final r in day.where((r) => r.open)) {
        expect(r.rings!.isAfter(now), isTrue, reason: '${r.title} at $hour:45');
      }
    }
  });
}
