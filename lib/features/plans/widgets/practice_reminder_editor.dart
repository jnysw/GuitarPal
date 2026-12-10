import 'dart:async';

import 'package:flutter/material.dart';

import '../../../domain/practice_plan/practice_plan.dart';
import '../../../domain/practice_plan/reminder_time.dart';

const _weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

Future<({ReminderTime time, Set<int> weekdays})?> showPracticeReminderEditor(
  BuildContext context, {
  required PracticePlan plan,
}) => showDialog<({ReminderTime time, Set<int> weekdays})>(
  context: context,
  builder: (_) => _PracticeReminderEditor(plan: plan),
);

String formatPracticeReminderOccurrence(DateTime date) {
  final time = ReminderTime(hour: date.hour, minute: date.minute);
  return '${date.year}/${date.month}/${date.day} '
      '${_weekdayNames[date.weekday - 1]} ${time.hhmm}';
}

class _PracticeReminderEditor extends StatefulWidget {
  const _PracticeReminderEditor({required this.plan});

  final PracticePlan plan;

  @override
  State<_PracticeReminderEditor> createState() =>
      _PracticeReminderEditorState();
}

class _PracticeReminderEditorState extends State<_PracticeReminderEditor> {
  late ReminderTime _time;
  late final Set<int> _weekdays;
  Timer? _previewTimer;

  @override
  void initState() {
    super.initState();
    _time = widget.plan.reminderTime ?? ReminderTime(hour: 20, minute: 0);
    _weekdays = Set<int>.of(widget.plan.repeatWeekdays);
    _schedulePreviewRefresh();
  }

  void _schedulePreviewRefresh() {
    final now = DateTime.now();
    final remaining =
        Duration.millisecondsPerMinute -
        now.millisecondsSinceEpoch % Duration.millisecondsPerMinute;
    _previewTimer = Timer(Duration(milliseconds: remaining), () {
      setState(() {});
      _schedulePreviewRefresh();
    });
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _time.hour, minute: _time.minute),
      helpText: '选择提醒时间',
      cancelText: '取消',
      confirmText: '确定',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _time = ReminderTime(hour: picked.hour, minute: picked.minute);
    });
  }

  String _preview() {
    if (_weekdays.isEmpty) return '请至少选择一天';
    final next = widget.plan
        .copyWith(reminderTime: _time, repeatWeekdays: _weekdays)
        .nextReminderAfter(DateTime.now());
    return next == null
        ? '计划有效期内已无可提醒的时间'
        : '下次预定提醒 · ${formatPracticeReminderOccurrence(next)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.plan.reminderTime == null ? '设置练习提醒' : '编辑练习提醒'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton.icon(
            key: const Key('reminder_editor_time'),
            icon: const Icon(Icons.schedule_rounded),
            label: Text('提醒时间 ${_time.hhmm}'),
            onPressed: _pickTime,
          ),
          const SizedBox(height: 12),
          Text('重复星期', style: theme.textTheme.titleSmall),
          Text('保存后也会更新计划的每周练习日。', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                FilterChip(
                  key: ValueKey('reminder_weekday_$day'),
                  label: Text(_weekdayNames[day - 1]),
                  selected: _weekdays.contains(day),
                  onSelected: (selected) => setState(() {
                    if (selected) {
                      _weekdays.add(day);
                    } else {
                      _weekdays.remove(day);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(_preview(), style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('cancel_reminder_settings'),
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('save_reminder_settings'),
          onPressed: _weekdays.isEmpty
              ? null
              : () => Navigator.pop(context, (
                  time: _time,
                  weekdays: Set<int>.unmodifiable(_weekdays),
                )),
          child: const Text('保存提醒'),
        ),
      ],
    );
  }
}
