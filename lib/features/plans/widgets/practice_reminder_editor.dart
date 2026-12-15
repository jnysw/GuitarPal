import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/practice_design/studio.dart';
import '../../../domain/practice_plan/practice_plan.dart';
import '../../../domain/practice_plan/reminder_time.dart';
import 'plan_pickers.dart';

const _weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

Future<({ReminderTime time, Set<int> weekdays})?> showPracticeReminderEditor(
  BuildContext context, {
  required PracticePlan plan,
}) => studioSheet<({ReminderTime time, Set<int> weekdays})>(
  context,
  light: true,
  title: plan.reminderTime == null ? '设置练习提醒' : '编辑练习提醒',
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
    final picked = await pickStudioTime(context, _time, light: true);
    if (!mounted || picked == null) return;
    setState(() => _time = picked);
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
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.plan.name, style: practiceText(15, color: Studio.muted)),
        const SizedBox(height: 16),
        PracticePill(
          '提醒时间    ${_time.hhmm}',
          _pickTime,
          key: const Key('reminder_editor_time'),
          icon: Icons.schedule_rounded,
          height: 52,
          color: PracticeColors.mist,
          foreground: PracticeColors.ink,
          border: Studio.lightEdge,
          fontSize: 18,
        ),
        const SizedBox(height: 20),
        const StudioTitle('重复星期', subtitle: '保存后也会更新计划的每周练习日。', light: true),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final compact =
                box.maxWidth >= 360 &&
                MediaQuery.textScalerOf(context).scale(14) <= 18;
            return Wrap(
              alignment: compact
                  ? WrapAlignment.spaceBetween
                  : WrapAlignment.center,
              spacing: compact ? 4 : 8,
              runSpacing: 4,
              children: [
                for (int day = DateTime.monday; day <= DateTime.sunday; day++)
                  FilterChip(
                    key: ValueKey('reminder_weekday_$day'),
                    label: Text(
                      compact
                          ? _weekdayNames[day - 1].substring(1)
                          : _weekdayNames[day - 1],
                      semanticsLabel: _weekdayNames[day - 1],
                    ),
                    labelStyle: practiceText(
                      14,
                      weight: FontWeight.w700,
                      color: _weekdays.contains(day)
                          ? colors.onPrimary
                          : colors.onSurface,
                    ),
                    selected: _weekdays.contains(day),
                    selectedColor: colors.primary,
                    backgroundColor: PracticeColors.mist,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 8,
                    ),
                    showCheckmark: false,
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _weekdays.add(day);
                      } else {
                        _weekdays.remove(day);
                      }
                    }),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Semantics(
          liveRegion: true,
          child: Text(
            _preview(),
            style: practiceText(
              14,
              color: _weekdays.isEmpty ? colors.error : Studio.muted,
            ),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('cancel_reminder_settings'),
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('取消'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                key: const Key('save_reminder_settings'),
                onPressed: _weekdays.isEmpty
                    ? null
                    : () => Navigator.pop(context, (
                        time: _time,
                        weekdays: Set<int>.unmodifiable(_weekdays),
                      )),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: Studio.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('保存提醒'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
