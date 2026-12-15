import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/practice_design/companion.dart';
import '../../app/practice_design/studio.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_footprints.dart';
import '../profile/practice_insights_providers.dart';
import 'practice_plan_providers.dart';
import 'widgets/plan_components.dart';

final footprintsProvider = Provider.autoDispose<AsyncValue<PracticeFootprints>>(
  (ref) {
    final today = ref.watch(currentCalendarDateProvider);
    return ref
        .watch(allPracticeSessionsProvider)
        .whenData((sessions) => PracticeFootprints(sessions, today));
  },
);

class PracticeFootprintsScreen extends ConsumerStatefulWidget {
  const PracticeFootprintsScreen({super.key});
  @override
  ConsumerState<PracticeFootprintsScreen> createState() => _FootprintsState();
}

class _FootprintsState extends ConsumerState<PracticeFootprintsScreen> {
  static const colors = [
    Color(0xff4a485f),
    Color(0xffae9ef6),
    Color(0xff8867ed),
    Color(0xff593bca),
  ];
  CalendarDate? _selected;
  bool _heat = false;

  Future<void> _months(PracticeFootprints values, CalendarDate selected) async {
    final first = PracticeFootprints.monthOf(values.today);
    final earliest = values.monthly.keys.fold(first, (a, b) => a < b ? a : b);
    final count =
        ((first.year - earliest.year) * 12 + first.month - earliest.month + 1)
            .clamp(12, first.year * 12);
    final result = await studioSheet<CalendarDate>(
      context,
      title: '选择月份',
      builder: (sheet) => Column(
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .46,
            child: ListView.builder(
              itemCount: count,
              itemBuilder: (_, i) {
                final month = CalendarDate.fromDateTime(
                  DateTime(first.year, first.month - i, 1),
                );
                final summary = values.monthly[month];
                return ListTile(
                  key: ValueKey('month_${month.dayKey}'),
                  selected: month == selected,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text('${month.year} 年 ${month.month} 月'),
                  trailing: Text(
                    '${summary?.days ?? 0} 天 · ${practiceMinutes(summary?.duration ?? Duration.zero)} 分钟',
                  ),
                  onTap: () => Navigator.pop(sheet, month),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          StudioAction('取消', () => Navigator.pop(sheet), secondary: true),
        ],
      ),
    );
    if (!mounted || result == null || selected == result) return;
    final days =
        values.activeDates
            .where((date) => PracticeFootprints.monthOf(date) == result)
            .toList()
          ..sort();
    setState(
      () => _selected = result == first
          ? values.today
          : days.lastOrNull ?? result,
    );
  }

  @override
  Widget build(BuildContext context) => PracticePage(
    scene: PracticeScene.plans,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PracticeHeading('练习总览'),
        const SizedBox(height: 18),
        PracticeTabs(
          labels: const ['练习足迹', '热力视图'],
          height: 46,
          accent: true,
          index: _heat ? 1 : 0,
          onSelected: (index) => setState(() => _heat = index == 1),
        ),
        const SizedBox(height: 16),
        ref
            .watch(footprintsProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => StudioAction(
                '读取失败，重新加载',
                () => ref.invalidate(allPracticeSessionsProvider),
              ),
              data: _content,
            ),
      ],
    ),
  );

  Widget _content(PracticeFootprints values) {
    final date = _selected ?? values.today;
    final month = PracticeFootprints.monthOf(date);
    final monthly = values.monthly[month];
    final daily = values.onDay(date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlanNumbers(
          ('${monthly?.days ?? 0}', '本月已练 · 天'),
          (practiceMinutes(monthly?.duration ?? Duration.zero), '本月已练 · 分钟'),
        ),
        const SizedBox(height: 12),
        StudioCard(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PracticePill(
                        '${month.year} 年 ${month.month} 月',
                        () => _months(values, month),
                        key: const Key('footprints_month'),
                        icon: Icons.expand_more_rounded,
                        border: Colors.transparent,
                        color: Colors.transparent,
                        fontSize: 16,
                        padding: 6,
                      ),
                    ),
                  ),
                  if (date != values.today)
                    PracticePill('今天', () => setState(() => _selected = null)),
                ],
              ),
              const SizedBox(height: 12),
              PlanCalendar(
                month: month,
                day: (d) {
                  final heat = values.heat(d);
                  final future = d > values.today;
                  final selected = d == date;
                  return Semantics(
                    label:
                        '${shortDay(d)}，${future
                            ? "未到"
                            : heat == 0
                            ? "未练"
                            : "已练习"}',
                    selected: selected,
                    button: !future,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 1,
                        vertical: 2,
                      ),
                      child: PracticeSurface(
                        key: ValueKey('footprint_${d.dayKey}'),
                        radius: 12,
                        color: future
                            ? Colors.transparent
                            : _heat
                            ? colors[heat]
                            : selected
                            ? Studio.accent
                            : Colors.transparent,
                        borderColor: selected
                            ? Studio.lime
                            : Colors.transparent,
                        onTap: future
                            ? null
                            : () => setState(() => _selected = d),
                        child: SizedBox(
                          height: 48,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${d.day}',
                                    style: practiceText(
                                      13,
                                      color: future
                                          ? Colors.white38
                                          : _heat && heat == 1
                                          ? PracticeColors.ink
                                          : Colors.white,
                                      weight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                              if (!_heat)
                                future
                                    ? const SizedBox(height: 24)
                                    : Companion(size: 24, active: heat != 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (_heat) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    for (final (i, label) in [
                      '未练',
                      '<10',
                      '10–19',
                      '20+ 分钟',
                    ].indexed)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: colors[i],
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            label,
                            style: practiceText(12, color: Studio.quiet),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        StudioCard(
          child: StudioTitle(
            '${shortDay(date)} · 周${weekdays[date.weekday - 1]}',
            subtitle: daily.count == 0
                ? '当天没有练习记录'
                : '${practiceMinutes(daily.duration)} 分钟  ·  ${daily.count} 次练习  ·  ${daily.loops} 次循环',
          ),
        ),
      ],
    );
  }
}
