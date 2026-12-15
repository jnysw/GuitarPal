import '../practice_session/practice_session.dart';
import 'calendar_date.dart';

typedef PracticeTotal = ({Duration duration, int count, int loops});

/// Local calendar buckets. A loop-only session counts as an active day but
/// never contributes an invented minute. Ignore future and empty snapshots.
class PracticeFootprints {
  PracticeFootprints(Iterable<PracticeSession> sessions, this.today) {
    for (final session in sessions) {
      final day = session.practiceDate;
      if (!session.hasPracticeActivity || day > today) continue;
      final existing = onDay(day);
      _days[day] = (
        duration: existing.duration + session.activeDuration,
        count: existing.count + 1,
        loops: existing.loops + session.loopCount,
      );
      final month = monthOf(day);
      final previous = monthly[month];
      monthly[month] = (
        days: (previous?.days ?? 0) + (existing.count == 0 ? 1 : 0),
        duration:
            (previous?.duration ?? Duration.zero) + session.activeDuration,
      );
    }
  }

  static CalendarDate monthOf(CalendarDate date) =>
      CalendarDate(date.year, date.month, 1);
  final CalendarDate today;
  final _days = <CalendarDate, PracticeTotal>{};
  final monthly = <CalendarDate, ({int days, Duration duration})>{};
  Set<CalendarDate> get activeDates => _days.keys.toSet();
  PracticeTotal onDay(CalendarDate date) =>
      _days[date] ?? const (duration: Duration.zero, count: 0, loops: 0);
  int heat(CalendarDate date) {
    final total = onDay(date);
    if (total.count == 0) return 0;
    return switch (total.duration.inMinutes) {
      >= 20 => 3,
      >= 10 => 2,
      _ => 1,
    };
  }
}
