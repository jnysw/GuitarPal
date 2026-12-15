import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/studio.dart';
import '../../core/platform/practice_reminder_gateway.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../domain/practice_plan/reminder_time.dart';
import 'practice_plan_providers.dart';
import 'practice_reminder_providers.dart';
import 'widgets/practice_reminder_editor.dart';
import 'widgets/plan_components.dart';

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
    ReminderTime? reminderTime, {
    Set<int>? weekdays,
  }) async {
    if (_busyPlanId != null) return;
    setState(() => _busyPlanId = plan.id);
    try {
      final saved = await ref
          .read(practicePlanServiceProvider)
          .updateReminder(plan, reminderTime, repeatWeekdays: weekdays);
      if (!mounted) return;
      ref.invalidate(practicePlanByIdProvider(plan.id));
      ref.invalidate(_reminderClockProvider);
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
              ? '提醒已保存，计划有效期内已无可提醒的时间'
              : '练习提醒已保存',
        ReminderPermissionStatus.denied ||
        ReminderPermissionStatus.unavailable => '提醒已保存，请检查系统通知权限',
        ReminderPermissionStatus.unsupported => '提醒已保存，当前设备暂不支持练习提醒',
      });
    } on Object {
      if (mounted) _showMessage('提醒设置保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busyPlanId = null);
    }
  }

  Future<void> _editReminder(PracticePlan plan) async {
    final schedule = await showPracticeReminderEditor(context, plan: plan);
    if (!mounted || schedule == null) return;
    await _setReminder(plan, schedule.time, weekdays: schedule.weekdays);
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
    final daily = ref.watch(dailyReminderProvider);
    final visible =
        (plans.asData?.value ?? const <PracticePlan>[])
            .where((plan) => !singlePlan || plan.id == widget.planId)
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final count = visible.where((plan) => plan.reminderTime != null).length;
    final enabled = count != 0 || daily.asData?.value.enabled == true;
    final denied =
        permission == ReminderPermissionStatus.denied ||
        permission == ReminderPermissionStatus.unavailable;
    final exact = enabled && systemStatus?.canScheduleExactAlarms == false;
    final permissionLabel = switch (permission) {
      ReminderPermissionStatus.granted => '已允许',
      ReminderPermissionStatus.denied => '未允许',
      ReminderPermissionStatus.unsupported => '暂不支持',
      _ => '检查权限',
    };
    return PracticePage(
      scene: PracticeScene.profile,
      dark: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(singlePlan ? '计划提醒' : '提醒设置'),
          const SizedBox(height: 22),
          StudioCard(
            light: true,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notifications_none_rounded),
                  title: const Text(
                    '通知权限',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: denied ? const Text('系统未允许通知，提醒时间仍会保留。') : null,
                  trailing: denied ? null : Text(permissionLabel),
                  onTap: _openNotificationSettings,
                ),
                if (denied)
                  PracticePill(
                    '打开通知设置',
                    _openNotificationSettings,
                    color: PracticeColors.violet,
                  ),
                if (exact) ...[
                  const SizedBox(height: 10),
                  Text(
                    '系统可能延后发送通知。如需准点提醒，请在系统中允许闹钟和提醒。',
                    style: practiceText(13, color: Studio.muted),
                  ),
                  const SizedBox(height: 8),
                  PracticePill(
                    '允许准点提醒',
                    _openExactAlarmSettings,
                    color: PracticeColors.violet,
                  ),
                ],
                if (!singlePlan) ...[
                  const Divider(height: 14, color: Studio.lightEdge),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    key: const Key('daily_entry'),
                    leading: const Icon(Icons.wb_twilight_rounded),
                    title: const Text(
                      '早晚通知',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      daily.asData?.value.summary ??
                          (daily.hasError ? '读取失败，点击重试' : '正在读取…'),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      if (daily.hasError) {
                        ref.invalidate(dailyReminderProvider);
                        return;
                      }
                      final message = await context.push<String>(
                        '/plans/daily',
                      );
                      if (!mounted) return;
                      ref.invalidate(_reminderSystemStatusProvider);
                      if (message != null) _showMessage(message);
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (plans.isLoading)
            const Center(child: CircularProgressIndicator())
          else if (plans.hasError)
            StudioAction('读取失败，重试', () => ref.invalidate(practicePlansProvider))
          else if (visible.isEmpty)
            StudioCard(
              light: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StudioTitle(
                    singlePlan ? '这个练习计划已不存在。' : '还没有可设置提醒的练习计划。',
                    light: true,
                  ),
                  if (!singlePlan) ...[
                    const SizedBox(height: 16),
                    StudioAction('新建计划', () => context.push('/plans/new')),
                  ],
                ],
              ),
            )
          else ...[
            if (!singlePlan)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: StudioCard(
                  light: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Expanded(child: StudioTitle('计划提醒', light: true)),
                      Flexible(
                        child: Text(
                          '$count / ${visible.length} 个计划已开启',
                          style: practiceText(13, color: Studio.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            for (final plan in visible) ...[
              _ReminderPlanCard(
                plan: plan,
                busy: _busyPlanId == plan.id,
                nextReminder: plan.nextReminderAfter(now),
                onToggle: _busyPlanId != null
                    ? null
                    : (on) =>
                          on ? _editReminder(plan) : _setReminder(plan, null),
                onEdit: _busyPlanId == null ? () => _editReminder(plan) : null,
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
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
    required this.onEdit,
  });

  final PracticePlan plan;
  final bool busy;
  final DateTime? nextReminder;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final reminder = plan.reminderTime;
    final upcoming = nextReminder;
    return StudioCard(
      key: ValueKey('reminder_plan_${plan.id}'),
      light: true,
      padding: EdgeInsets.zero,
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
                    : '${reminder.hhmm} · ${repeatLabel(plan.repeatWeekdays)}',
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
                  upcoming == null
                      ? '计划有效期内已无可提醒的时间'
                      : '下次预定提醒 · '
                            '${formatPracticeReminderOccurrence(upcoming)}',
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                '${_formatDate(plan.startDate)}–${_formatDate(plan.endDate)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  key: ValueKey('plan_reminder_edit_${plan.id}'),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: Text(reminder == null ? '设置提醒' : '编辑提醒'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDate(CalendarDate date) =>
    '${date.year}/${date.month}/${date.day}';
