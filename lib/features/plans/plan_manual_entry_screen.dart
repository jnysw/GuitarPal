import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/practice_design/studio.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../domain/practice_plan/practice_plan_progress.dart';
import 'practice_plan_providers.dart';
import 'widgets/plan_components.dart';

class PlanManualEntryScreen extends ConsumerStatefulWidget {
  const PlanManualEntryScreen({
    required this.progress,
    required this.date,
    super.key,
  });
  final PracticePlanProgress progress;
  final CalendarDate date;
  @override
  ConsumerState<PlanManualEntryScreen> createState() => _ManualEntryState();
}

class _ManualEntryState extends ConsumerState<PlanManualEntryScreen> {
  late final TextEditingController _amount;
  final _minutes = TextEditingController();
  bool _saving = false;
  String? _error;

  bool get loops => widget.progress.plan.goal.type == PracticeGoalType.loops;
  int get amount => int.tryParse(_amount.text) ?? 0;
  int get minutes => loops ? int.tryParse(_minutes.text) ?? 0 : amount;
  @override
  void initState() {
    super.initState();
    final progress = widget.progress;
    final remaining = progress.plan.goal.targetValue - progress.completedValue;
    _amount = TextEditingController(
      text:
          '${math.max(1, loops ? remaining : (remaining / Duration.millisecondsPerMinute).ceil())}',
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (amount < 1 || minutes > 1440) {
      setState(
        () => _error = amount < 1
            ? '请输入大于 0 的${loops ? '循环次数' : '分钟数'}'
            : '一天最多可补记 1440 分钟',
      );
      return;
    }
    if (widget.date != ref.read(currentCalendarDateProvider)) {
      setState(() => _error = '已经跨天，请返回并重新选择今天的计划');
      return;
    }
    setState(() => _saving = true);
    try {
      final plan = widget.progress.plan;
      final session = await ref
          .read(practiceSessionServiceProvider)
          .record(
            plan: plan,
            activeDuration: Duration(minutes: minutes),
            loopCount: loops ? amount : 0,
          );
      final after = PracticePlanProgress(
        plan: plan,
        sessions: [...widget.progress.sessions, session],
      );
      if (mounted) Navigator.pop(context, after.isComplete);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '补记失败，输入已保留，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final before = widget.progress;
    final goal = before.plan.goal;
    final after =
        before.completedValue +
        (loops ? amount : amount * Duration.millisecondsPerMinute);
    final completed = after >= goal.targetValue;
    final suffix = loops ? '次' : '分钟';
    final error = _error;
    final presets = loops ? [1, 3, 5] : [5, 10, 15];
    void update(String _) => setState(() => _error = null);

    return PopScope(
      canPop: !_saving,
      child: PracticePage(
        scene: PracticeScene.plans,
        footer: StudioAction(
          _saving ? '正在保存…' : '保存补记',
          _saving ? null : _save,
          key: const Key('plan_record_confirm'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PracticeHeading('补记练习'),
            const SizedBox(height: 18),
            StudioTitle(before.plan.name, subtitle: '只补记播放器遗漏的部分，保存后计入今天。'),
            const SizedBox(height: 16),
            PlanNumbers(
              (
                '${loops ? before.completedLoops : practiceMinutes(before.completedDuration)} $suffix',
                '今日已练',
              ),
              (goalLabel(goal), '今日目标'),
            ),
            const SizedBox(height: 14),
            StudioCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StudioTitle(loops ? '补记循环次数' : '补记练习时长'),
                  const SizedBox(height: 16),
                  PlanNumberField(
                    controller: _amount,
                    unit: suffix,
                    onChanged: update,
                    enabled: !_saving,
                    fieldKey: const Key('plan_record_value_field'),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (final (i, v) in presets.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: PracticePill(
                            '$v $suffix',
                            _saving
                                ? null
                                : () {
                                    _amount.text = '$v';
                                    update('');
                                  },
                            color: amount == v
                                ? Studio.accent
                                : PracticeColors.glass,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (loops) ...[
                    const SizedBox(height: 18),
                    const StudioTitle('实际用时', subtitle: '选填，不填只累计循环次数'),
                    const SizedBox(height: 10),
                    PlanNumberField(
                      controller: _minutes,
                      unit: '分钟',
                      onChanged: update,
                      enabled: !_saving,
                      fieldKey: const Key('plan_record_duration_field'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            StudioCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '保存后今日已练  ${loops ? after : practiceMinutes(Duration(milliseconds: after))} / ${goalLabel(goal)}',
                    key: const Key('plan_preview'),
                    style: practiceText(15, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  PlanProgressBar(after / goal.targetValue),
                  if (completed || error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        error ?? '将完成今日目标',
                        style: practiceText(
                          14,
                          color: error == null ? Studio.lime : Studio.danger,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
