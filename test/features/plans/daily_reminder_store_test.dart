import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/domain/practice_plan/daily_reminders.dart';
import 'package:guitar_pal/features/plans/data/daily_reminder_store.dart';

void main() {
  test('daily schedules are opt-in, persist independently and never create duplicate alarms', () async {
    final path = await Directory.systemTemp.createTemp('daily-');
    addTearDown(() => path.delete(recursive: true));
    final store = DailyReminderStore(directory: () async => path);
    final defaults = await store.load();
    expect(defaults.schedules, isEmpty);
    final both = defaults.copyWith(enabled: true);
    expect(both.summary, '08:50 / 21:30');
    expect(both.schedules.map((s) => s['minuteOfDay']), [530, 1290]);
    expect(
      both.schedules.every(
        (s) => s['daily'] == true && s['weekdayMask'] == 127,
      ),
      isTrue,
    );
    final settings = both.copyWith(morning: false, eveningMinute: 1439);
    await store.save(settings);
    final result = await store.load();
    expect(result.summary, '23:59');
    expect(result.schedules.single['planId'], DailyReminders.eveningId);
    for (final invalid in [
      settings.copyWith(evening: false),
      both.copyWith(eveningMinute: both.morningMinute),
      both.copyWith(morningMinute: -1),
      both.copyWith(eveningMinute: 1440),
    ]) {
      await expectLater(store.save(invalid), throwsFormatException);
    }
    expect((await store.load()).summary, '23:59');
    await store.save(settings.copyWith(enabled: false));
    expect((await store.load()).schedules, isEmpty);
    expect((await store.load()).eveningMinute, 1439);
    expect((await path.list().toList()).length, 1);
  });
}
