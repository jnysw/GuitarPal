import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/practice_design/studio.dart';
import '../../../domain/practice_plan/calendar_date.dart';
import '../../../domain/practice_plan/practice_plan.dart';
import '../../../domain/practice_plan/practice_plan_progress.dart';

const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
String shortDay(CalendarDate date) => '${date.month}月${date.day}日';
String practiceMinutes(Duration duration) =>
    duration > Duration.zero && duration.inMinutes == 0
    ? '<1'
    : '${duration.inMinutes}';
String goalLabel(PracticeGoal goal) => goal.type == PracticeGoalType.loops
    ? '${goal.targetLoops} 次'
    : '${goal.targetDuration!.inMinutes} 分钟';
String progressLabel(PracticePlanProgress progress) {
  final loops = progress.plan.goal.type == PracticeGoalType.loops;
  return '${loops ? progress.completedLoops : practiceMinutes(progress.completedDuration)}/${goalLabel(progress.plan.goal)}';
}

String repeatLabel(Set<int> days) {
  final sorted = days.toList()..sort();
  return switch (sorted.join()) {
    '1234567' => '每天',
    '12345' => '工作日',
    '67' => '周末',
    '' => '请选择练习日',
    _ => sorted.map((v) => '周${weekdays[v - 1]}').join('、'),
  };
}

String planPlayerLocation(PracticePlan plan) => Uri(
  pathSegments: ['', 'practice', plan.sourceId],
  queryParameters: {
    if (plan.segmentId != null) 'segmentId': plan.segmentId!,
    'planId': plan.id,
  },
).toString();

class PlanNumbers extends StatelessWidget {
  const PlanNumbers(this.a, this.b, {super.key});
  final (String, String) a, b;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (index, stat) in [a, b].indexed) ...[
        if (index > 0) const SizedBox(width: 10),
        Expanded(
          child: StudioCard(
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    stat.$1,
                    style: practiceText(
                      30,
                      height: 1.15,
                      weight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(stat.$2, style: practiceText(13, color: Studio.quiet)),
              ],
            ),
          ),
        ),
      ],
    ],
  );
}

/// Both the history view and the date picker start weeks on Monday.
class PlanCalendar extends StatelessWidget {
  const PlanCalendar({required this.month, required this.day, super.key});
  final CalendarDate month;
  final Widget Function(CalendarDate date) day;
  @override
  Widget build(BuildContext context) {
    final start = CalendarDate(month.year, month.month, 1);
    final length = DateTime(month.year, month.month + 1, 0).day;
    final leading = start.weekday - 1;
    return Column(
      children: [
        Row(
          children: [
            for (final label in weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    label,
                    style: practiceText(13, color: Studio.quiet),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (int row = 0; row < length + leading; row += 7)
          Row(
            children: [
              for (int i = row; i < row + 7; i++)
                Expanded(
                  child: i < leading || i - leading >= length
                      ? const SizedBox.shrink()
                      : day(
                          CalendarDate(
                            start.year,
                            start.month,
                            1 + i - leading,
                          ),
                        ),
                ),
            ],
          ),
      ],
    );
  }
}

class PlanNumberField extends StatelessWidget {
  const PlanNumberField({
    required this.controller,
    required this.unit,
    this.fieldKey,
    this.onChanged,
    this.hint = '0',
    this.enabled = true,
    super.key,
  });
  final TextEditingController controller;
  final String unit, hint;
  final Key? fieldKey;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Flexible(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 155),
          child: TextField(
            key: fieldKey,
            controller: controller,
            enabled: enabled,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            style: practiceText(33, weight: FontWeight.w800),
            onTap: () => controller.selection = TextSelection(
              baseOffset: 0,
              extentOffset: controller.text.length,
            ),
            cursorColor: Studio.lime,
            onChanged: onChanged,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(5),
            ],
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: practiceText(33, color: Colors.white38),
              fillColor: const Color(0x66090711),
              filled: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Text(unit, style: practiceText(16)),
    ],
  );
}

class PlanProgressBar extends StatelessWidget {
  const PlanProgressBar(this.fraction, {super.key});
  final double fraction;
  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: fraction.clamp(0, 1),
    color: Studio.lime,
    backgroundColor: const Color(0x44c6c2e4),
    minHeight: 7,
    borderRadius: BorderRadius.circular(20),
  );
}
