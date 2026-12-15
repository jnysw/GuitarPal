import 'reminder_time.dart';

/// Optional wall-clock nudges are independent of individual plan schedules.
/// They never create plans or practice history.
class DailyReminders {
  const DailyReminders({
    this.enabled = false,
    this.morning = true,
    this.evening = true,
    this.morningMinute = 8 * 60 + 50,
    this.eveningMinute = 21 * 60 + 30,
  });
  final bool enabled, morning, evening;
  final int morningMinute, eveningMinute;
  static const morningId = 'daily.morning';
  static const eveningId = 'daily.evening';
  static bool isDaily(String id) => id == morningId || id == eveningId;

  ReminderTime get morningTime =>
      ReminderTime.fromMinutesSinceMidnight(morningMinute);
  ReminderTime get eveningTime =>
      ReminderTime.fromMinutesSinceMidnight(eveningMinute);
  String? get validation {
    if (morningMinute < 0 ||
        morningMinute >= ReminderTime.minutesPerDay ||
        eveningMinute < 0 ||
        eveningMinute >= ReminderTime.minutesPerDay) {
      return '提醒时间应在 00:00 到 23:59 之间';
    }
    if (!enabled) return null;
    if (!morning && !evening) return '请至少选择一个时段，或关闭早晚通知';
    if (morning && evening && morningMinute == eveningMinute) {
      return '两个时段请设置不同的提醒时间';
    }
    return null;
  }

  String get summary => enabled
      ? [
          if (morning) morningTime.hhmm,
          if (evening) eveningTime.hhmm,
        ].join(' / ')
      : '未开启';

  DailyReminders copyWith({
    bool? enabled,
    bool? morning,
    bool? evening,
    int? morningMinute,
    int? eveningMinute,
  }) => DailyReminders(
    enabled: enabled ?? this.enabled,
    morning: morning ?? this.morning,
    evening: evening ?? this.evening,
    morningMinute: morningMinute ?? this.morningMinute,
    eveningMinute: eveningMinute ?? this.eveningMinute,
  );

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'morning': morning,
    'evening': evening,
    'morningMinute': morningMinute,
    'eveningMinute': eveningMinute,
  };
  factory DailyReminders.fromJson(Map<String, dynamic> map) {
    int readTime(String key) =>
        ReminderTime.fromMinutesSinceMidnight(map[key] as int)
            .minutesSinceMidnight;
    final result = DailyReminders(
      enabled: map['enabled'] as bool,
      morning: map['morning'] as bool,
      evening: map['evening'] as bool,
      morningMinute: readTime('morningMinute'),
      eveningMinute: readTime('eveningMinute'),
    );
    if (result.validation != null) throw FormatException(result.validation!);
    return result;
  }

  Iterable<Map<String, Object>> get schedules sync* {
    if (!enabled) return;
    for (final (id, title, minute) in [
      if (morning) (morningId, '早安，选一首喜欢的歌开始练习吧', morningMinute),
      if (evening) (eveningId, '今晚想练哪一段？来听听今天的进步', eveningMinute),
    ]) {
      yield {
        'planId': id,
        'title': title,
        'sourceId': 'daily',
        'startDay': 20000101,
        'endDay': 21001231,
        'weekdayMask': 127,
        'minuteOfDay': minute,
        'daily': true,
      };
    }
  }
}
