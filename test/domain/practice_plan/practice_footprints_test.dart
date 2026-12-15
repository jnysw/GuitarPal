import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/domain/practice_plan/calendar_date.dart';
import 'package:guitar_pal/domain/practice_plan/practice_footprints.dart';
import 'package:guitar_pal/domain/practice_session/practice_session.dart';

void main() {
  final today = CalendarDate(2028, 3, 1);
  PracticeSession activity(int day, {int seconds = 0, int loops = 0}) {
    final date = today.addDays(day);
    return PracticeSession(
      id: '$day-$seconds-$loops',
      sourceId: 'song',
      practiceDate: date,
      startedAt: date.toLocalDateTime(),
      activeDuration: Duration(seconds: seconds),
      loopCount: loops,
      completed: false,
    );
  }

  test(
    'footprints aggregate session checkpoints by local day across leap months',
    () {
      final leapDay = CalendarDate(2028, 2, 29);
      final totals = PracticeFootprints([
        activity(-1, seconds: 600),
        activity(-1, seconds: 601, loops: 3),
        activity(-2, loops: 2),
        activity(-3),
        activity(0, seconds: 45),
        activity(1, seconds: 90),
      ], today);
      expect(today.addDays(-1), leapDay);
      expect(totals.onDay(leapDay), (
        duration: const Duration(seconds: 1201),
        count: 2,
        loops: 3,
      ));
      expect(totals.monthly[CalendarDate(2028, 2, 1)], (
        duration: const Duration(seconds: 1201),
        days: 2,
      ));
      expect(totals.monthly[today], (
        duration: const Duration(seconds: 45),
        days: 1,
      ));
      expect(totals.activeDates, {today, leapDay, leapDay.addDays(-1)});
      expect(totals.onDay(today.addDays(-2)).duration, Duration.zero);
      expect(totals.heat(today.addDays(-2)), 1);
      expect(totals.heat(today.addDays(-3)), 0);
    },
  );

  test('heat thresholds change exactly at ten and twenty minutes', () {
    for (final (seconds, expected) in [
      (0, 0),
      (1, 1),
      (599, 1),
      (600, 2),
      (1199, 2),
      (1200, 3),
    ]) {
      final totals = PracticeFootprints([activity(0, seconds: seconds)], today);
      expect(totals.heat(today), expected, reason: '$seconds seconds');
    }
  });
  test('calendar arithmetic is stable across year and DST boundaries', () {
    expect(CalendarDate(2027, 1, 1).addDays(-1), CalendarDate(2026, 12, 31));
    expect(CalendarDate(2026, 11, 1).addDays(1), CalendarDate(2026, 11, 2));
    expect(CalendarDate(2026, 3, 9).addDays(-1), CalendarDate(2026, 3, 8));
  });
}
