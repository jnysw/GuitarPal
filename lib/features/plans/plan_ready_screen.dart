import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/studio.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../media/adapters/online_video_links.dart';
import '../library/practice_source_providers.dart';
import '../segments/practice_segment_providers.dart';
import 'practice_plan_providers.dart';
import 'widgets/plan_components.dart';

/// A saved plan remains a single record when returning from "重新修改练习".
class PlanReadyScreen extends ConsumerWidget {
  const PlanReadyScreen({required this.plan, super.key});
  final PracticePlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref.watch(practicePlanByIdProvider(plan.id)).asData?.value ?? plan;
    final source = ref
        .watch(practiceSourceByIdProvider(current.sourceId))
        .asData
        ?.value;
    final section = current.segmentId == null
        ? null
        : ref
              .watch(practiceSegmentByIdProvider(current.segmentId!))
              .asData
              ?.value;
    final scope = current.segmentId == null
        ? '整曲'
        : section == null
        ? '练习片段'
        : '${section.title} · ${songRange(section.start, section.end)}';
    return PracticePage(
      scene: PracticeScene.creation,
      darkHeader: false,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StudioAction(
            source?.canPracticeInApp == false ? '打开曲目详情' : '开始练习',
            source == null
                ? null
                : () {
                    final router = GoRouter.of(context);
                    router.go('/library');
                    router.push(
                      source.canPracticeInApp
                          ? planPlayerLocation(current)
                          : '/library/source/${Uri.encodeComponent(current.sourceId)}',
                    );
                  },
            key: const Key('plan_ready_start'),
          ),
          const SizedBox(height: 10),
          StudioAction('返回练习库', () => context.go('/library'), secondary: true),
          const SizedBox(height: 10),
          StudioAction(
            '重新修改练习',
            () async {
              await context.push('/plans/${Uri.encodeComponent(plan.id)}/edit');
              if (context.mounted) {
                ref.invalidate(practicePlanByIdProvider(plan.id));
              }
            },
            secondary: true,
            key: const Key('plan_ready_edit'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '练习准备完成！',
            dark: false,
            leading: false,
            trailing: [
              RoundAction(
                Icons.close_rounded,
                '返回练习库',
                () => context.go('/library'),
                dark: false,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '每一次练习，都让你离喜欢的声音更近一步。',
                  style: practiceText(
                    16,
                    color: PracticeColors.ink,
                    height: 1.5,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Image.asset(
                'assets/practice/stage-player.png',
                height: 148,
                excludeFromSemantics: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioTitle(current.name),
                const Divider(height: 24, color: Studio.edge),
                for (final (label, value) in [
                  ('曲目', source?.title ?? '正在读取…'),
                  ('目标', goalLabel(current.goal)),
                  ('范围', scope),
                  ('日期', '${current.startDate} – ${current.endDate}'),
                  ('重复', repeatLabel(current.repeatWeekdays)),
                  ('提醒', current.reminderTime?.hhmm ?? '未开启'),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 54,
                          child: Text(
                            label,
                            style: practiceText(14, color: Studio.quiet),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            value,
                            textAlign: TextAlign.end,
                            style: practiceText(14, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
