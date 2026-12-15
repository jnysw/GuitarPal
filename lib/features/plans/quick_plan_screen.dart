import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/practice_design.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../library/data/song_collections.dart';
import '../library/domain/song_progress.dart';
import '../library/practice_source_providers.dart';
import '../segments/practice_segment_providers.dart';
import 'practice_plan_providers.dart';

/// The library shortcut creates a single practice day. Repeat schedules,
/// loop goals and reminders remain available in the full editor.
class QuickPlanScreen extends ConsumerStatefulWidget {
  const QuickPlanScreen({required this.sourceId, this.segmentId, super.key});
  final String sourceId;
  final String? segmentId;
  @override
  ConsumerState<QuickPlanScreen> createState() => _QuickPlanScreenState();
}

class _QuickPlanScreenState extends ConsumerState<QuickPlanScreen> {
  late CalendarDate _day = ref.read(currentCalendarDateProvider);
  late String? _segmentId = widget.segmentId;
  int _minutes = 15;
  bool _busy = false;
  static const _days = '一二三四五六日';
  CalendarDate _shift(CalendarDate date, int offset) =>
      CalendarDate.fromDateTime(
        DateTime(date.year, date.month, date.day + offset),
      );
  String _name(PracticeSource source, PracticeSegment? item) {
    final value = [source.title, ?item?.title].join(' · ');
    if (value.length <= 120) return value;
    // Do not cut a grapheme (including an emoji) in half at the storage limit.
    final result = StringBuffer();
    for (final c in value.characters) {
      if (result.length + c.length > 119) break;
      result.write(c);
    }
    return '$result…';
  }

  Future<void> _save(PracticeSource song, PracticeSegment? segment) async {
    if (_busy) return;
    if (_segmentId != null && segment == null) {
      _message('该片段已不存在，请重新选择练习范围。');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(practicePlanServiceProvider)
          .create(
            name: _name(song, segment),
            sourceId: song.id,
            segmentId: segment?.id,
            goal: PracticeGoal.duration(Duration(minutes: _minutes)),
            startDate: _day,
            endDate: _day,
            repeatWeekdays: {_day.weekday},
          );
      if (!mounted) return;
      ref.invalidate(practicePlansProvider);
      ref.invalidate(scheduledPracticePlansProvider(_day));
      _message('已加入 ${_day.month} 月 ${_day.day} 日的练习计划', saved: true);
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/plans');
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _message(e is FormatException ? e.message : '保存计划失败，请重试');
      }
    }
  }

  void _message(String text, {bool saved = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: Duration(seconds: saved ? 2 : 4),
        ),
      );
  }

  Future<void> _custom() async {
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _MinutesDialog(_minutes),
    );
    if (result != null && mounted) setState(() => _minutes = result);
  }

  Future<void> _chooseSegment(List<PracticeSegment> items) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final segment in items)
              ListTile(
                title: Text(segment.title),
                subtitle: Text(songRange(segment.start, segment.end)),
                trailing: segment.id == _segmentId
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, segment.id),
              ),
          ],
        ),
      ),
    );
    if (id != null && mounted) setState(() => _segmentId = id);
  }

  Widget _week(CalendarDate today) {
    final start = _shift(_day, 1 - _day.weekday);
    return PracticeSurface(
      color: const Color(0xdbf1eff8),
      radius: 28,
      borderColor: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                  ),
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      firstDate: today.toLocalDateTime(),
                      lastDate: DateTime(today.year + 100, 12, 31),
                      initialDate: _day.toLocalDateTime(),
                    );
                    if (mounted && date != null) {
                      setState(() => _day = CalendarDate.fromDateTime(date));
                    }
                  },
                  child: Text(
                    '${_day.year} 年 ${_day.month} 月',
                    style: practiceText(
                      16,
                      color: PracticeColors.ink,
                      weight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              RoundAction(
                Icons.chevron_left_rounded,
                '上一周',
                start <= today
                    ? null
                    : () => setState(() {
                        final before = _shift(_day, -7);
                        _day = before < today ? today : before;
                      }),
                plain: true,
                dark: false,
              ),
              RoundAction(
                Icons.chevron_right_rounded,
                '下一周',
                () => setState(() => _day = _shift(_day, 7)),
                plain: true,
                dark: false,
              ),
            ],
          ),
          Row(
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final date = _shift(start, i);
                      final selected = date == _day;
                      final color = selected
                          ? PracticeColors.paper
                          : date < today
                          ? const Color(0xff878299)
                          : PracticeColors.ink;
                      return Semantics(
                        label: '${date.month} 月 ${date.day} 日',
                        child: PracticeSurface(
                          key: ValueKey('plan_day_${date.dayKey}'),
                          selected: selected,
                          radius: 30,
                          borderColor: Colors.transparent,
                          color: selected
                              ? PracticeColors.violet
                              : Colors.transparent,
                          onTap: date < today
                              ? null
                              : () => setState(() => _day = date),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Column(
                            children: [
                              Text(
                                _days[i],
                                style: practiceText(13, color: color),
                              ),
                              const SizedBox(height: 10),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${date.day}',
                                  style: practiceText(
                                    20,
                                    color: color,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(currentCalendarDateProvider);
    final source = ref.watch(practiceSourceByIdProvider(widget.sourceId));
    final song = source.asData?.value;
    final segments = ref.watch(practiceSegmentsProvider(widget.sourceId));
    final items = segments.asData?.value ?? const <PracticeSegment>[];
    final segment = items.where((s) => s.id == _segmentId).firstOrNull;
    if (song == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('加入练习计划')),
        body: Center(
          child: source.isLoading
              ? const CircularProgressIndicator()
              : const Text('曲目暂不可用，请返回练习库重试。'),
        ),
      );
    }
    final folder = ref
        .watch(songCollectionsProvider)
        .asData
        ?.value
        .folders
        .where((f) => f.sourceIds.contains(song.id))
        .firstOrNull;
    final valid = _segmentId == null || segment != null;
    final heading = practiceText(
      18,
      color: PracticeColors.ink,
      weight: FontWeight.w700,
    );
    final summary =
        '${_day.month} 月 ${_day.day} 日（周${_days[_day.weekday - 1]}） · ${segment?.title ?? '整首曲目'} · $_minutes 分钟';
    return PopScope(
      canPop: !_busy,
      child: PracticePage(
        scene: PracticeScene.quickPlan,
        dark: false,
        footer: Column(
          children: [
            Text(
              valid ? summary : '请选择有效的练习片段',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: practiceText(14, color: PracticeColors.secondary),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 240,
              child: PracticePill(
                _busy ? '保存中…' : '保存到练习计划',
                _busy || !valid ? null : () => _save(song, segment),
                key: const Key('quick_plan_save'),
                color: PracticeColors.ink,
                border: Colors.transparent,
                height: 52,
                fontSize: 16,
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PracticeHeading(
              '加入练习计划',
              trailing: [
                RoundAction(
                  Icons.tune_rounded,
                  '重复、提醒与循环目标',
                  !valid || _busy
                      ? null
                      : () {
                          context.pushReplacement(
                            Uri(
                              path: '/plans/new',
                              queryParameters: {
                                'sourceId': song.id,
                                if (segment != null) 'segmentId': segment.id,
                              },
                            ).toString(),
                            extra: (
                              day: _day,
                              minutes: _minutes,
                              name: _name(song, segment),
                            ),
                          );
                        },
                  plain: true,
                ),
              ],
            ),
            const SizedBox(height: 14),
            PracticeSurface(
              color: const Color(0xeef1eff8),
              radius: 16,
              borderColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 22,
                    backgroundColor: PracticeColors.ink,
                    child: Icon(
                      Icons.music_note_rounded,
                      color: PracticeColors.lime,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: practiceText(
                            16,
                            color: PracticeColors.ink,
                            weight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          [
                            ?folder?.name,
                            songPlatform(song.platform),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: practiceText(
                            12,
                            color: PracticeColors.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            Text('练习日期', style: heading),
            const SizedBox(height: 16),
            _week(today),
            const SizedBox(height: 24),
            Text('目标时长', style: heading),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final minutes in const [10, 15, 30, 0]) ...[
                  if (minutes != 10) const SizedBox(width: 8),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final active =
                            minutes == _minutes ||
                            (minutes == 0 && ![10, 15, 30].contains(_minutes));
                        return PracticePill(
                          minutes == 0
                              ? (active ? '$_minutes 分钟' : '自定义')
                              : '$minutes 分钟',
                          minutes == 0
                              ? _custom
                              : () => setState(() => _minutes = minutes),
                          height: 36,
                          padding: 6,
                          border: Colors.transparent,
                          foreground: active
                              ? PracticeColors.paper
                              : PracticeColors.ink,
                          color: active
                              ? PracticeColors.violet
                              : const Color(0xffeeecf5),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 26),
            Text('练习范围', style: heading),
            const SizedBox(height: 16),
            PracticeSurface(
              color: const Color(0xffeeecf5),
              borderColor: Colors.transparent,
              radius: 28,
              child: Column(
                children: [
                  ListTile(
                    key: const Key('plan_full_song'),
                    onTap: () => setState(() => _segmentId = null),
                    leading: Icon(
                      _segmentId == null
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: _segmentId == null
                          ? PracticeColors.violet
                          : PracticeColors.secondary,
                    ),
                    title: const Text('整首曲目'),
                    trailing: Text(songTime(song.duration)),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    key: const Key('plan_choose_segment'),
                    onTap: items.isEmpty ? null : () => _chooseSegment(items),
                    leading: Icon(
                      segment != null
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: segment != null
                          ? PracticeColors.violet
                          : PracticeColors.secondary,
                    ),
                    title: Text(
                      segment?.title ?? (items.isEmpty ? '暂无已存片段' : '选择练习片段'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: segment == null
                        ? null
                        : Text(songRange(segment.start, segment.end)),
                    trailing: items.isEmpty
                        ? null
                        : const Icon(
                            Icons.chevron_right_rounded,
                            color: PracticeColors.violet,
                          ),
                  ),
                ],
              ),
            ),
            if (segments.hasError)
              TextButton(
                onPressed: () =>
                    ref.invalidate(practiceSegmentsProvider(song.id)),
                child: const Text('重新加载片段'),
              ),
          ],
        ),
      ),
    );
  }
}

class _MinutesDialog extends StatefulWidget {
  const _MinutesDialog(this.initial);
  final int initial;
  @override
  State<_MinutesDialog> createState() => _MinutesDialogState();
}

class _MinutesDialogState extends State<_MinutesDialog> {
  late final c = TextEditingController(text: '${widget.initial}');
  String? error;
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(c.text);
    if (value == null || value < 1 || value > 1440) {
      setState(() => error = '请输入 1 – 1440 分钟');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('自定义时长'),
    content: TextField(
      controller: c,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(suffixText: '分钟', errorText: error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('确定')),
    ],
  );
}
