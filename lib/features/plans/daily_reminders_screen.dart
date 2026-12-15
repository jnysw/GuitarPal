import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/practice_design/studio.dart';
import '../../core/platform/practice_reminder_gateway.dart';
import '../../domain/practice_plan/daily_reminders.dart';
import 'practice_reminder_providers.dart';
import 'widgets/plan_pickers.dart';

class DailyRemindersScreen extends ConsumerStatefulWidget {
  const DailyRemindersScreen({super.key});
  @override
  ConsumerState<DailyRemindersScreen> createState() => _DailyRemindersState();
}

class _DailyRemindersState extends ConsumerState<DailyRemindersScreen> {
  DailyReminders? _draft;
  String? _error;
  bool _saving = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _update(DailyReminders value) => setState(() {
    _draft = value;
    _error = null;
  });

  Future<void> _save(DailyReminders value) async {
    if (_saving || value.validation != null) return;
    final gateway = ref.read(practiceReminderGatewayProvider);
    final store = ref.read(dailyReminderStoreProvider);
    setState(() => _saving = true);
    try {
      await store.save(value);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '未能保存早晚通知，设置已保留，请重试';
        });
      }
      return;
    }
    if (!mounted) return;
    ReminderPermissionStatus? status;
    if (value.enabled) {
      try {
        status = await gateway.getPermissionStatus();
        if (status != ReminderPermissionStatus.granted) {
          status = await gateway.requestPermission();
        }
      } on Object {
        status = ReminderPermissionStatus.unavailable;
      }
    }
    if (!mounted) return;
    // Reload after the permission sheet so the iOS reconciler sees the
    // latest authorization, even if the user never backgrounds the app.
    ref.invalidate(dailyReminderProvider);
    final text = !value.enabled
        ? '已关闭早晚通知，计划提醒不受影响'
        : status == ReminderPermissionStatus.granted
        ? '已保存早晚通知'
        : status == ReminderPermissionStatus.unsupported
        ? '已保存，当前设备暂不支持通知'
        : '时间已保存，请在系统设置中允许通知';
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(dailyReminderProvider);
    final value = _draft ?? result.asData?.value;
    final offset = DateTime.now().timeZoneOffset;
    final zone =
        'UTC${offset.isNegative ? '-' : '+'}${offset.inHours.abs().toString().padLeft(2, '0')}:${offset.inMinutes.abs().remainder(60).toString().padLeft(2, '0')}';
    return PopScope(
      canPop: !_saving,
      child: PracticePage(
        scene: PracticeScene.profile,
        dark: false,
        footer: StudioAction(
          _saving ? '保存中…' : '保存设置',
          value == null || value.validation != null || _saving
              ? null
              : () => _save(value),
          key: const Key('daily_save'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PracticeHeading('早晚通知'),
            const SizedBox(height: 24),
            if (result.hasError)
              StudioAction(
                '读取失败，点击重试',
                () => ref.invalidate(dailyReminderProvider),
              )
            else if (value == null)
              const LinearProgressIndicator()
            else
              AbsorbPointer(
                absorbing: _saving,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudioCard(
                      light: true,
                      child: SwitchListTile.adaptive(
                        key: const Key('daily_enabled'),
                        value: value.enabled,
                        onChanged: (on) => _update(value.copyWith(enabled: on)),
                        title: const Text(
                          '开启提醒',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        contentPadding: EdgeInsets.zero,
                        subtitle: const Text('每天按所选时间提醒。单独设置的计划提醒不受影响。'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final morning in [true, false]) ...[
                      _slot(morning, value),
                      const SizedBox(height: 14),
                    ],
                    StudioCard(
                      light: true,
                      child: StudioTitle(
                        '时区设置',
                        light: true,
                        subtitle: '跟随手机 · $zone',
                      ),
                    ),
                    if (value.validation != null || _error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          value.validation ?? _error!,
                          style: practiceText(
                            14,
                            color: const Color(0xff9b2934),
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

  Widget _slot(bool morning, DailyReminders value) {
    final label = morning ? '早间通知' : '晚间通知';
    final key = morning ? 'morning' : 'evening';
    final enabled = morning ? value.morning : value.evening;
    final time = morning ? value.morningTime : value.eveningTime;
    return StudioCard(
      light: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            key: ValueKey('daily_$key'),
            // Keep the saved choice while reflecting whether this slot can fire.
            value: value.enabled && enabled,
            onChanged: !value.enabled
                ? null
                : (on) => _update(
                    morning
                        ? value.copyWith(morning: on)
                        : value.copyWith(evening: on),
                  ),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              morning ? Icons.wb_sunny_outlined : Icons.nights_stay_outlined,
            ),
            title: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          PracticePill(
            time.hhmm,
            !enabled || !value.enabled
                ? null
                : () async {
                    final picked = await pickStudioTime(
                      context,
                      time,
                      light: true,
                    );
                    if (!mounted || picked == null) return;
                    _update(
                      morning
                          ? value.copyWith(
                              morningMinute: picked.minutesSinceMidnight,
                            )
                          : value.copyWith(
                              eveningMinute: picked.minutesSinceMidnight,
                            ),
                    );
                  },
            key: ValueKey('daily_${key}_time'),
            color: PracticeColors.mist,
            border: Studio.lightEdge,
            foreground: PracticeColors.ink,
            height: 50,
            fontSize: 21,
            icon: Icons.schedule_outlined,
          ),
        ],
      ),
    );
  }
}
