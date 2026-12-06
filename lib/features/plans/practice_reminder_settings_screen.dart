import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/practice_reminder_gateway.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../domain/practice_plan/reminder_time.dart';
import 'practice_plan_providers.dart';
import 'practice_reminder_providers.dart';

final _reminderSystemStatusProvider = FutureProvider.autoDispose((ref) async {
  final gateway = ref.watch(practiceReminderGatewayProvider);
  final permission = await gateway.getPermissionStatus();
  return (
    permission: permission,
    canScheduleExactAlarms: permission == ReminderPermissionStatus.granted
        ? await gateway.canScheduleExactAlarms()
        : null,
  );
});

final _reminderClockProvider = Provider.autoDispose<DateTime>((ref) {
  final now = DateTime.now();
  final nextMinute = Duration(
    milliseconds:
        Duration.millisecondsPerMinute -
        now.millisecondsSinceEpoch % Duration.millisecondsPerMinute,
  );
  final timer = Timer(nextMinute, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
});

class PracticeReminderSettingsScreen extends ConsumerStatefulWidget {
  const PracticeReminderSettingsScreen({this.planId, super.key});

  final String? planId;

  @override
  ConsumerState<PracticeReminderSettingsScreen> createState() =>
      _PracticeReminderSettingsScreenState();
}

class _PracticeReminderSettingsScreenState
    extends ConsumerState<PracticeReminderSettingsScreen> {
  late final AppLifecycleListener _lifecycleListener;
  String? _busyPlanId;
  ReminderPermissionStatus? _lastPermissionRequest;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        ref.invalidate(_reminderSystemStatusProvider);
        ref.invalidate(_reminderClockProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _setReminder(
    PracticePlan plan,
    ReminderTime? reminderTime,
  ) async {
    if (_busyPlanId != null) return;
    setState(() => _busyPlanId = plan.id);
    try {
      final saved = await ref
          .read(practicePlanServiceProvider)
          .updateReminder(plan, reminderTime);
      if (!mounted) return;
      if (reminderTime == null) {
        _showMessage('已关闭「${plan.name}」的练习提醒');
        return;
      }

      final gateway = ref.read(practiceReminderGatewayProvider);
      final status = plan.reminderTime == null
          ? await gateway.requestPermission()
          : await gateway.getPermissionStatus() ??
                await gateway.requestPermission();
      if (!mounted) return;
      _lastPermissionRequest = status;
      ref.invalidate(_reminderSystemStatusProvider);
      _showMessage(switch (status) {
        ReminderPermissionStatus.granted =>
          saved.nextReminderAfter(DateTime.now()) == null
              ? '提醒时间已保存，计划有效期内已无可提醒的时间'
              : '已保存 ${reminderTime.hhmm} 的提醒',
        ReminderPermissionStatus.denied ||
        ReminderPermissionStatus.unavailable => '提醒时间已保存，请检查系统通知权限',
        ReminderPermissionStatus.unsupported => '提醒时间已保存，当前设备暂不支持练习提醒',
      });
    } on Object {
      if (mounted) _showMessage('提醒设置保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busyPlanId = null);
    }
  }

  Future<void> _pickReminderTime(PracticePlan plan) async {
    final initial = plan.reminderTime ?? ReminderTime(hour: 20, minute: 0);
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      helpText: '选择练习提醒时间',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (selected == null || !mounted) return;
    await _setReminder(
      plan,
      ReminderTime(hour: selected.hour, minute: selected.minute),
    );
  }

  Future<void> _pickReminderWeekdays(PracticePlan plan) async {
    final selected = Set<int>.of(plan.repeatWeekdays);
    final weekdays = await showDialog<Set<int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('修改重复星期'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('保存后也会更新计划的每周练习日。'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                    FilterChip(
                      key: ValueKey('reminder_weekday_$day'),
                      label: Text(_weekdayNames[day - 1]),
                      selected: selected.contains(day),
                      onSelected: (enabled) => setDialogState(() {
                        if (enabled) {
                          selected.add(day);
                        } else {
                          selected.remove(day);
                        }
                      }),
                    ),
                ],
              ),
              if (selected.isEmpty) const Text('请至少选择一天'),
            ],
          ),
          actions: [
            TextButton(
              key: const Key('cancel_reminder_weekdays'),
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('save_reminder_weekdays'),
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, selected),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || weekdays == null || _busyPlanId != null) return;

    setState(() => _busyPlanId = plan.id);
    try {
      final saved = await ref
          .read(practicePlanServiceProvider)
          .updateReminderWeekdays(plan, weekdays);
      if (!mounted) return;
      ref.invalidate(practicePlanByIdProvider(plan.id));
      ref.invalidate(_reminderClockProvider);
      _showMessage(
        saved.nextReminderAfter(DateTime.now()) == null
            ? '重复星期已保存，计划有效期内已无可提醒的时间'
            : '重复星期已保存',
      );
    } on Object {
      if (mounted) _showMessage('重复星期保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busyPlanId = null);
    }
  }

  Future<void> _openNotificationSettings() async {
    final opened = await ref
        .read(practiceReminderGatewayProvider)
        .openNotificationSettings();
    if (!opened && mounted) _showMessage('请在系统设置中开启应用通知和练习提醒');
  }

  Future<void> _openExactAlarmSettings() async {
    final opened = await ref
        .read(practiceReminderGatewayProvider)
        .openExactAlarmSettings();
    if (!opened && mounted) _showMessage('请在系统设置的「闹钟和提醒」中允许此应用');
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(practicePlansProvider);
    final systemStatus = ref.watch(_reminderSystemStatusProvider).value;
    final permission = systemStatus?.permission ?? _lastPermissionRequest;
    final now = ref.watch(_reminderClockProvider);
    final singlePlan = widget.planId != null;
    return Scaffold(
      appBar: AppBar(title: Text(singlePlan ? '计划提醒' : '练习提醒')),
      body: SafeArea(
        child: plans.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _ReminderMessage(
            message: '暂时无法读取练习计划。',
            actionLabel: '重试',
            onAction: () => ref.invalidate(practicePlansProvider),
          ),
          data: (values) {
            final visible = widget.planId == null
                ? List<PracticePlan>.of(values)
                : values
                      .where((plan) => plan.id == widget.planId)
                      .toList(growable: false);
            visible.sort(
              (left, right) => right.updatedAt.compareTo(left.updatedAt),
            );
            if (visible.isEmpty) {
              return _ReminderMessage(
                message: singlePlan ? '这个练习计划已不存在。' : '还没有可设置提醒的练习计划。',
                actionLabel: singlePlan ? null : '新建计划',
                onAction: singlePlan ? null : () => context.push('/plans/new'),
              );
            }
            final enabledCount = visible
                .where((plan) => plan.reminderTime != null)
                .length;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                _ReminderHeader(
                  planCount: visible.length,
                  enabledCount: enabledCount,
                  singlePlan: singlePlan,
                ),
                const SizedBox(height: 16),
                if (permission == ReminderPermissionStatus.denied ||
                    permission == ReminderPermissionStatus.unavailable) ...[
                  _ReminderSystemSetting(
                    icon: Icons.notifications_off_outlined,
                    message: '请开启系统通知，已保存的练习提醒才会送达。',
                    actionLabel: '打开通知设置',
                    onPressed: _openNotificationSettings,
                  ),
                  const SizedBox(height: 12),
                ],
                if (enabledCount > 0 &&
                    systemStatus?.canScheduleExactAlarms == false) ...[
                  _ReminderSystemSetting(
                    icon: Icons.alarm_outlined,
                    message: '系统可能延后发送练习提醒。允许准点提醒后，系统会按设定时间触发。',
                    actionLabel: '允许准点提醒',
                    onPressed: _openExactAlarmSettings,
                  ),
                  const SizedBox(height: 12),
                ],
                for (final plan in visible) ...[
                  _ReminderPlanCard(
                    plan: plan,
                    busy: _busyPlanId == plan.id,
                    nextReminder: plan.nextReminderAfter(now),
                    onToggle: _busyPlanId != null
                        ? null
                        : (enabled) => _setReminder(
                            plan,
                            enabled ? ReminderTime(hour: 20, minute: 0) : null,
                          ),
                    onPickTime: _busyPlanId != null
                        ? null
                        : () => _pickReminderTime(plan),
                    onPickWeekdays: _busyPlanId != null
                        ? null
                        : () => _pickReminderWeekdays(plan),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReminderHeader extends StatelessWidget {
  const _ReminderHeader({
    required this.planCount,
    required this.enabledCount,
    required this.singlePlan,
  });

  final int planCount;
  final int enabledCount;
  final bool singlePlan;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.notifications_active_outlined),
                const SizedBox(width: 10),
                Text(
                  singlePlan ? '随时调整这个计划' : '$enabledCount / $planCount 个计划已开启',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('提醒按计划设定的练习日和有效期发送。'),
          ],
        ),
      ),
    );
  }
}

class _ReminderSystemSetting extends StatelessWidget {
  const _ReminderSystemSetting({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 12),
                Expanded(child: Text(message)),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onPressed, child: Text(actionLabel)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReminderPlanCard extends StatelessWidget {
  const _ReminderPlanCard({
    required this.plan,
    required this.busy,
    required this.nextReminder,
    required this.onToggle,
    required this.onPickTime,
    required this.onPickWeekdays,
  });

  final PracticePlan plan;
  final bool busy;
  final DateTime? nextReminder;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onPickTime;
  final VoidCallback? onPickWeekdays;

  @override
  Widget build(BuildContext context) {
    final reminder = plan.reminderTime;
    return Card(
      key: ValueKey('reminder_plan_${plan.id}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: ValueKey('plan_reminder_switch_${plan.id}'),
              value: reminder != null,
              onChanged: onToggle,
              title: Text(
                plan.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                reminder == null
                    ? '提醒已关闭'
                    : '${reminder.hhmm} · ${_weekdayLabel(plan.repeatWeekdays)}',
              ),
              secondary: busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      reminder == null
                          ? Icons.notifications_none_rounded
                          : Icons.notifications_active_rounded,
                    ),
            ),
            if (reminder != null) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  nextReminder == null
                      ? '计划有效期内已无可提醒的时间'
                      : '下次预定提醒 · '
                            '${_formatDate(CalendarDate.fromDateTime(nextReminder!))} '
                            '${TimeOfDay.fromDateTime(nextReminder!).format(context)}',
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                '${_formatDate(plan.startDate)}–${_formatDate(plan.endDate)} · '
                '${_weekdayLabel(plan.repeatWeekdays)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (reminder != null)
                    OutlinedButton.icon(
                      key: ValueKey('plan_reminder_weekdays_${plan.id}'),
                      onPressed: onPickWeekdays,
                      icon: const Icon(Icons.date_range_outlined),
                      label: const Text('修改重复星期'),
                    ),
                  OutlinedButton.icon(
                    key: ValueKey('plan_reminder_time_${plan.id}'),
                    onPressed: onPickTime,
                    icon: const Icon(Icons.schedule_rounded),
                    label: Text(
                      reminder == null ? '选择时间并开启' : '修改时间 ${reminder.hhmm}',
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

class _ReminderMessage extends StatelessWidget {
  const _ReminderMessage({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

const _weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _weekdayLabel(Set<int> weekdays) {
  if (weekdays.length == 7) return '每天';
  final sorted = weekdays.toList()..sort();
  return sorted.map((day) => _weekdayNames[day - 1]).join('、');
}

String _formatDate(CalendarDate date) =>
    '${date.year}/${date.month}/${date.day}';
