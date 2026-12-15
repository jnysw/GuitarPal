import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../domain/practice_plan/daily_reminders.dart';

class DailyReminderStore {
  const DailyReminderStore({this.directory = getApplicationSupportDirectory});
  final Future<Directory> Function() directory;
  Future<File> _file() async =>
      File('${(await directory()).path}/daily_reminders.json');
  Future<DailyReminders> load() async {
    try {
      final target = await _file();
      if (!await target.exists()) return const DailyReminders();
      return DailyReminders.fromJson(
        jsonDecode(await target.readAsString()) as Map<String, dynamic>,
      );
    } on MissingPluginException {
      if (Platform.isAndroid || Platform.isIOS) rethrow;
      return const DailyReminders();
    }
  }

  Future<void> save(DailyReminders settings) async {
    final issue = settings.validation;
    if (issue != null) throw FormatException(issue);
    final target = await _file();
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.new');
    try {
      await temp.writeAsString(jsonEncode(settings.toJson()), flush: true);
      await temp.rename(target.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
