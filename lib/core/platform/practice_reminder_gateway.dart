import 'dart:io';

import 'package:flutter/services.dart';

import '../../domain/practice_plan/daily_reminders.dart';
import '../../domain/practice_plan/practice_plan.dart';

enum ReminderPermissionStatus { granted, denied, unsupported, unavailable }

abstract interface class PracticeReminderGateway {
  Future<ReminderPermissionStatus> requestPermission();

  Future<ReminderPermissionStatus?> getPermissionStatus();

  Future<bool?> canScheduleExactAlarms();

  Future<bool> openNotificationSettings();

  Future<bool> openExactAlarmSettings();

  Future<void> synchronize(
    Iterable<PracticePlan> plans, {
    DailyReminders daily = const DailyReminders(),
  });

  Future<void> cancelAll();
}

class MethodChannelPracticeReminderGateway implements PracticeReminderGateway {
  const MethodChannelPracticeReminderGateway();

  static const _channel = MethodChannel('com.guitarpal/practice_reminders');

  @override
  Future<ReminderPermissionStatus> requestPermission() async {
    if (!Platform.isAndroid) return ReminderPermissionStatus.unsupported;
    try {
      return _permissionFrom(
        await _channel.invokeMethod<bool>('requestPermission') ?? false,
      );
    } on MissingPluginException {
      return ReminderPermissionStatus.unsupported;
    } on PlatformException {
      return ReminderPermissionStatus.unavailable;
    }
  }

  @override
  Future<ReminderPermissionStatus?> getPermissionStatus() async {
    if (!Platform.isAndroid) return ReminderPermissionStatus.unsupported;
    final granted = await _checkSetting('getPermissionStatus');
    return granted == null ? null : _permissionFrom(granted);
  }

  @override
  Future<bool?> canScheduleExactAlarms() async {
    if (!Platform.isAndroid) return null;
    return _checkSetting('canScheduleExactAlarms');
  }

  @override
  Future<bool> openNotificationSettings() =>
      _openSystemSettings('openNotificationSettings');

  @override
  Future<bool> openExactAlarmSettings() =>
      _openSystemSettings('openExactAlarmSettings');

  static ReminderPermissionStatus _permissionFrom(bool granted) => granted
      ? ReminderPermissionStatus.granted
      : ReminderPermissionStatus.denied;

  Future<bool?> _checkSetting(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> _openSystemSettings(String method) async {
    if (!Platform.isAndroid) return false;
    try {
      await _channel.invokeMethod<void>(method);
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> synchronize(
    Iterable<PracticePlan> plans, {
    DailyReminders daily = const DailyReminders(),
  }) async {
    if (!Platform.isAndroid) return;
    final reminders = plans
        .where((plan) => plan.reminderTime != null)
        .map(
          (plan) => <String, Object>{
            'planId': plan.id,
            'title': plan.name,
            'sourceId': plan.sourceId,
            'startDay': plan.startDate.dayKey,
            'endDay': plan.endDate.dayKey,
            'weekdayMask': plan.repeatWeekdays.fold<int>(
              0,
              (mask, day) => mask | (1 << (day - 1)),
            ),
            'minuteOfDay': plan.reminderTime!.minutesSinceMidnight,
          },
        )
        .toList(growable: false);
    await _channel.invokeMethod<void>('synchronize', {
      'reminders': [...reminders, ...daily.schedules],
    });
  }

  @override
  Future<void> cancelAll() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod<void>('cancelAll');
  }
}
