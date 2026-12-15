import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation/practice_dock.dart';
import '../../app/practice_design/companion.dart';
import '../../app/practice_design/studio.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../domain/practice_plan/practice_plan_progress.dart';
import '../../domain/practice_plan/practice_week_summary.dart';
import '../../media/adapters/online_video_links.dart';
import '../library/practice_source_providers.dart';
import '../profile/domain/practice_insights.dart';
import '../profile/practice_insights_providers.dart';
import '../segments/practice_segment_providers.dart';
import 'plan_manual_entry_screen.dart';
import 'practice_footprints_screen.dart';
import 'practice_plan_providers.dart';
import 'practice_week_summary_providers.dart';
import 'widgets/plan_components.dart';

class PlanOverviewScreen extends ConsumerStatefulWidget {
  const PlanOverviewScreen({super.key});
  @override
  ConsumerState<PlanOverviewScreen> createState() => _OverviewState();
}

class _OverviewState extends ConsumerState<PlanOverviewScreen> {
  final _scroll = ScrollController();
  int _tab = 0;
  bool _ended = false;
  String? _notice;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(practicePlansProvider);
    ref.invalidate(allPracticeSessionsProvider);
    ref.invalidate(practiceSessionsForWeekProvider);
    ref.invalidate(practiceSessionsForDateProvider);
    ref.invalidate(scheduledPracticePlansProvider);
    try {
      await ref.read(practicePlansProvider.future);
    } on Object {
      /* error card offers retry */
    }
  }

  Future<void> _record(
    PracticePlanProgress progress,
    CalendarDate today,
  ) async {
    final complete = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute(
            builder: (_) =>
                PlanManualEntryScreen(progress: progress, date: today),
          ),
        );
    if (!mounted || complete == null) return;
    setState(() {
      _tab = complete ? 1 : 0;
      _notice = complete ? '已补记练习，今日目标已完成' : '已补记练习，今日进度已更新';
    });
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(practicePlansProvider);
    final today = ref.watch(currentCalendarDateProvider);
    final progress = ref.watch(todayPlanProgressProvider);
    final week = ref.watch(thisWeekPracticeSummaryProvider);
    final items = plans.asData?.value ?? const <PracticePlan>[];
    final byId = {
      for (final item
          in progress.asData?.value ?? const <PracticePlanProgress>[])
        item.plan.id: item,
    };
    bool done(PracticePlan plan) => byId[plan.id]?.isComplete == true;
    final due = items.where((plan) => plan.isScheduledOn(today));
    final completed = due.where(done).length;
    final error = plans.hasError || week.hasError || progress.hasError;
    final loading = plans.isLoading || progress.isLoading;
    final visible =
        items
            .where(
              (plan) => switch (_tab) {
                0 => plan.isScheduledOn(today) && !done(plan),
                1 => plan.isScheduledOn(today) && done(plan),
                _ => (plan.endDate < today) == _ended,
              },
            )
            .toList()
          ..sort((a, b) {
            int rank(PracticePlan p) => p.isScheduledOn(today)
                ? 0
                : p.startDate > today
                ? 2
                : 1;
            final order = rank(a).compareTo(rank(b));
            return order == 0 ? b.updatedAt.compareTo(a.updatedAt) : order;
          });
    final weekData = week.asData?.value;
    final day = weekData?.days.where((e) => e.date == today).firstOrNull;
    return StudioRoot(
      path: '/plans',
      controller: _scroll,
      onRefresh: _refresh,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '练习计划',
            leading: false,
            titleAction: () => showMainDestinations(context, '/plans'),
            trailing: [
              RoundAction(
                Icons.notifications_none_rounded,
                '管理练习提醒',
                () => context.push('/plans/reminders'),
                key: const Key('plans_reminders_button'),
              ),
              RoundAction(
                Icons.add_rounded,
                '新建计划',
                () => context.push('/plans/new'),
                key: const Key('plans_create_button'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (items.isEmpty && !loading && !plans.hasError) ...[
            const _EmptyPlans(),
            if (weekData != null && weekData.sessionCount > 0)
              _WeekSummary(summary: weekData, today: today),
          ] else ...[
            PlanNumbers(
              (progress.hasValue ? '$completed / ${due.length}' : '—', '今日完成'),
              (
                day == null ? '—' : practiceMinutes(day.activeDuration),
                '今日已练 · 分钟',
              ),
            ),
            const SizedBox(height: 12),
            if (weekData != null) _WeekSummary(summary: weekData, today: today),
            const SizedBox(height: 16),
            PracticeTabs(
              labels: [
                '待完成 ${due.length - completed}',
                '已完成 $completed',
                '全部计划',
              ],
              index: _tab,
              height: 46,
              keys: const [
                Key('plans_pending'),
                Key('plans_done'),
                Key('plans_all'),
              ],
              accent: true,
              background: Studio.panel,
              onSelected: (v) => setState(() {
                _tab = v;
                _notice = null;
              }),
            ),
            if (_tab == 2) ...[
              const SizedBox(height: 10),
              PracticeTabs(
                labels: const ['进行中', '已结束'],
                accent: true,
                background: Studio.panel,
                index: _ended ? 1 : 0,
                onSelected: (i) => setState(() => _ended = i == 1),
              ),
            ],
            const SizedBox(height: 12),
            if (_notice case final notice?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: StudioCard(
                  padding: const EdgeInsets.only(left: 14, right: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Studio.lime,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(notice, style: practiceText(14))),
                      RoundAction(
                        Icons.close_rounded,
                        '关闭提示',
                        () => setState(() => _notice = null),
                        plain: true,
                        iconSize: 20,
                      ),
                    ],
                  ),
                ),
              ),
            if (!loading && !error && visible.isEmpty)
              StudioCard(
                child: Column(
                  children: [
                    const Companion(size: 74),
                    const SizedBox(height: 10),
                    Text(switch (_tab) {
                      0 => completed > 0 ? '今天的计划都完成啦' : '今天没有待练计划',
                      1 => '今天还没有完成的计划',
                      _ => _ended ? '还没有已结束的计划' : '还没有进行中的计划',
                    }, style: practiceText(16, weight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    if (_tab != 2)
                      PracticePill(
                        _tab == 0 && completed > 0 ? '查看已完成' : '查看全部计划',
                        () => setState(
                          () => _tab = _tab == 0 && completed > 0 ? 1 : 2,
                        ),
                      )
                    else
                      PracticePill(
                        '新建计划',
                        () => context.push('/plans/new'),
                        arrow: true,
                      ),
                  ],
                ),
              ),
          ],
          if (error) StudioAction('读取失败，重新加载', _refresh),
          if (loading) const Center(child: CircularProgressIndicator()),
        ],
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final plan = visible[index];
        final current = byId[plan.id];
        return _PlanCard(
          key: ValueKey('plan_${plan.id}'),
          plan: plan,
          today: today,
          progress: current,
          onRecord: current == null ? null : () => _record(current, today),
        );
      },
    );
  }
}

class _WeekSummary extends ConsumerWidget {
  const _WeekSummary({required this.summary, required this.today});
  final PracticeWeekSummary summary;
  final CalendarDate today;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(footprintsProvider).asData?.value;
    final streak = activity == null
        ? null
        : currentPracticeStreak(today, activity.activeDates);
    final days = summary.days
        .where((d) => d.sessionCount > 0 && d.date <= today)
        .length;
    return StudioCard(
      key: const Key('practice_week_summary'),
      padding: const EdgeInsets.fromLTRB(15, 10, 15, 13),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: StudioTitle('本周足迹')),
              PracticePill(
                '查看总览',
                () => context.push('/plans/footprints'),
                key: const Key('plans_footprints'),
                height: 38,
                fontSize: 13,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (i, day) in summary.days.indexed)
                Expanded(
                  child: Semantics(
                    label: day.sessionCount > 0 ? '已练习' : '未练习',
                    child: Column(
                      children: [
                        Text(
                          weekdays[i],
                          style: practiceText(
                            13,
                            color: day.date == today
                                ? Studio.lime
                                : Studio.quiet,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Companion(
                          size: 32,
                          active: day.sessionCount > 0 && day.date <= today,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            [
              '已练 $days 天',
              if (streak != null) '连续 $streak 天',
              '本周 ${practiceMinutes(summary.activeDuration)} 分钟',
            ].join('   ·   '),
            textAlign: TextAlign.center,
            style: practiceText(13, color: Studio.quiet),
          ),
        ],
      ),
    );
  }
}

class _EmptyPlans extends StatelessWidget {
  const _EmptyPlans();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 22),
    child: Column(
      children: [
        Text('让练习成为习惯', style: practiceText(25, weight: FontWeight.w800)),
        const SizedBox(height: 20),
        const Companion(size: 172),
        const SizedBox(height: 18),
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StudioTitle('还没有练习计划', subtitle: '从练习库选择一首曲目，设置一个轻松的小目标。'),
              const SizedBox(height: 20),
              StudioAction(
                '新建计划',
                () => context.push('/plans/new'),
                key: const Key('plans_empty_create'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _PlanCard extends ConsumerWidget {
  const _PlanCard({
    required this.plan,
    required this.today,
    required this.progress,
    this.onRecord,
    super.key,
  });
  final PracticePlan plan;
  final CalendarDate today;
  final PracticePlanProgress? progress;
  final VoidCallback? onRecord;
  String get path => '/plans/${Uri.encodeComponent(plan.id)}';

  Future<void> _manage(BuildContext context, WidgetRef ref) async {
    final action = await studioSheet<String>(
      context,
      title: '管理计划',
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(plan.name, style: practiceText(14, color: Studio.quiet)),
          for (final (id, label, icon) in [
            ('edit', '编辑计划', Icons.edit_outlined),
            ('reminder', '提醒设置', Icons.notifications_outlined),
            ('delete', '删除计划', Icons.delete_outline_rounded),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon, color: id == 'delete' ? Studio.danger : null),
              title: Text(
                label,
                style: practiceText(
                  16,
                  color: id == 'delete' ? Studio.danger : PracticeColors.paper,
                ),
              ),
              onTap: () => Navigator.pop(sheet, id),
            ),
          const SizedBox(height: 8),
          StudioAction('取消', () => Navigator.pop(sheet), secondary: true),
        ],
      ),
    );
    if (!context.mounted || action == null) return;
    if (action != 'delete') {
      context.push('$path/$action');
      return;
    }
    final confirmed = await studioSheet<bool>(
      context,
      title: '删除练习计划？',
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '「${plan.name}」将从计划列表移除，已有练习记录和录音仍会保留。',
            style: practiceText(15, color: Studio.quiet, height: 1.5),
          ),
          const SizedBox(height: 22),
          StudioAction('保留计划', () => Navigator.pop(sheet), secondary: true),
          const SizedBox(height: 10),
          StudioAction(
            '删除计划',
            () => Navigator.pop(sheet, true),
            danger: true,
            key: const Key('plan_confirm_delete'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(practicePlanServiceProvider).delete(plan);
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text('已删除「${plan.name}」')));
      }
    } on Object {
      if (messenger.mounted) {
        messenger.showSnackBar(const SnackBar(content: Text('删除失败，请稍后重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(practiceSourceByIdProvider(plan.sourceId));
    final media = source.asData?.value;
    final segmentId = plan.segmentId;
    final segment = segmentId == null
        ? null
        : ref.watch(practiceSegmentByIdProvider(segmentId));
    final section = segment?.asData?.value;
    final scope = segmentId == null
        ? '整曲'
        : section == null
        ? segment!.isLoading
              ? '正在读取片段'
              : '片段不可用'
        : '${section.title} · ${songRange(section.start, section.end)}';
    final completed = progress?.isComplete == true;
    final active = progress?.sessions.isNotEmpty == true;
    final inline = media?.canPracticeInApp != false;
    final disabled = media == null || segmentId != null && section == null;
    final date =
        plan.startDate.year == plan.endDate.year &&
            today.year == plan.startDate.year
        ? '${shortDay(plan.startDate)} – ${shortDay(plan.endDate)}'
        : '${plan.startDate} – ${plan.endDate}';
    Future<void> start() async {
      if (media == null) return;
      if (inline) {
        context.push(planPlayerLocation(plan));
        return;
      }
      try {
        if (await ref.read(sourceLauncherProvider).open(media)) return;
      } on Object {
        /* keep the plan available for another attempt */
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂时无法打开原内容')));
      }
    }

    return StudioCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.name,
                  style: practiceText(18, weight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              PracticePill(
                '更多',
                () => _manage(context, ref),
                key: ValueKey('plan_actions_${plan.id}'),
                icon: Icons.more_horiz_rounded,
                border: Colors.transparent,
                color: Colors.transparent,
                padding: 5,
              ),
            ],
          ),
          Text(
            '${media?.title ?? (source.isLoading ? '练习内容' : '练习内容不可用')} · $scope',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: practiceText(14, color: Studio.quiet),
          ),
          const SizedBox(height: 4),
          Text(
            '${repeatLabel(plan.repeatWeekdays)} · $date',
            style: practiceText(13, color: Studio.quiet),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  progress != null
                      ? '今日已练'
                      : plan.endDate < today
                      ? '已结束'
                      : plan.startDate > today
                      ? '尚未开始'
                      : '今天休息',
                  style: practiceText(14),
                ),
              ),
              Text(
                progress == null
                    ? goalLabel(plan.goal)
                    : progressLabel(progress!),
                style: practiceText(
                  14,
                  color: Studio.lime,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              PracticePill(
                plan.reminderTime == null ? '设置提醒' : plan.reminderTime!.hhmm,
                () => context.push('$path/reminder'),
                key: ValueKey('plan_reminder_${plan.id}'),
                icon: plan.reminderTime == null
                    ? Icons.notifications_none_rounded
                    : Icons.notifications_active_outlined,
                fontSize: 12,
                padding: 4,
                color: Colors.transparent,
                border: Colors.transparent,
              ),
            ],
          ),
          if (progress != null) PlanProgressBar(progress!.fraction),
          const SizedBox(height: 14),
          StudioAction(
            !inline
                ? '打开原内容'
                : completed
                ? '再练一次'
                : active
                ? '继续练习'
                : '开始练习',
            disabled ? null : start,
            key: ValueKey('plan_start_${plan.id}'),
            height: 46,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PracticePill(
                  '成果录音',
                  () => context.push('$path/recordings'),
                  key: ValueKey('plan_outcomes_${plan.id}'),
                  icon: Icons.mic_none_rounded,
                  height: 42,
                ),
              ),
              if (onRecord != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: PracticePill(
                    '补记练习',
                    onRecord,
                    key: ValueKey('plan_record_${plan.id}'),
                    icon: Icons.edit_note_rounded,
                    height: 42,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
