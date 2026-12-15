import 'package:flutter/cupertino.dart'
    show CupertinoPicker, CupertinoTheme, CupertinoThemeData;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_sheet.dart';
import '../../../app/practice_design/studio.dart';
import '../../../domain/practice_plan/calendar_date.dart';
import '../../../domain/practice_plan/reminder_time.dart';
import '../../../domain/practice_segment/practice_segment.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../../profile/app_settings_providers.dart';
import '../../segments/practice_segment_providers.dart';
import '../../segments/presentation/practice_segment_editor_sheet.dart';
import 'plan_components.dart';

Future<CalendarDate?> pickPlanDate(
  BuildContext context, {
  required String title,
  required CalendarDate date,
  CalendarDate? minimum,
}) {
  final first = minimum ?? CalendarDate(2000, 1, 1);
  final last = CalendarDate(2100, 12, 31);
  var selected = date < first ? first : date;
  var month = DateTime(selected.year, selected.month);
  return studioSheet<CalendarDate>(
    context,
    title: title,
    builder: (sheet) => StatefulBuilder(
      builder: (context, update) {
        final before = CalendarDate.fromDateTime(
          DateTime(month.year, month.month, 0),
        );
        final after = CalendarDate.fromDateTime(
          DateTime(month.year, month.month + 1, 1),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                RoundAction(
                  Icons.chevron_left_rounded,
                  '上个月',
                  before < first
                      ? null
                      : () => update(
                          () => month = DateTime(before.year, before.month),
                        ),
                  plain: true,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${month.year} 年 ${month.month} 月',
                      style: practiceText(17, weight: FontWeight.w700),
                    ),
                  ),
                ),
                RoundAction(
                  Icons.chevron_right_rounded,
                  '下个月',
                  after > last
                      ? null
                      : () => update(() => month = after.toLocalDateTime()),
                  plain: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            PlanCalendar(
              month: CalendarDate.fromDateTime(month),
              day: (d) {
                final enabled = d >= first && d <= last;
                return Center(
                  child: SizedBox.square(
                    dimension: 44,
                    child: PracticeSurface(
                      key: ValueKey('calendar_${d.dayKey}'),
                      selected: d == selected,
                      color: d == selected ? Studio.accent : Colors.transparent,
                      borderColor: Colors.transparent,
                      onTap: enabled ? () => update(() => selected = d) : null,
                      child: Center(
                        child: Text(
                          '${d.day}',
                          style: practiceText(
                            15,
                            color: enabled ? Colors.white : Colors.white30,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            StudioAction(
              '确定日期',
              () => Navigator.pop(sheet, selected),
              arrow: false,
            ),
          ],
        );
      },
    ),
  );
}

Future<ReminderTime?> pickStudioTime(
  BuildContext context,
  ReminderTime initial, {
  bool light = false,
}) => studioSheet<ReminderTime>(
  context,
  title: '设置提醒时间',
  light: light,
  builder: (_) => _TimeWheels(initial: initial, light: light),
);

class _TimeWheels extends StatefulWidget {
  const _TimeWheels({required this.initial, required this.light});
  final ReminderTime initial;
  final bool light;
  @override
  State<_TimeWheels> createState() => _TimeWheelsState();
}

class _TimeWheelsState extends State<_TimeWheels> {
  late final _hour = FixedExtentScrollController(
    initialItem: widget.initial.hour,
  );
  late final _minute = FixedExtentScrollController(
    initialItem: widget.initial.minute,
  );
  ReminderTime get _selected => ReminderTime(
    hour: _hour.selectedItem % 24,
    minute: _minute.selectedItem % 60,
  );

  Future<void> _enterTime() async {
    final value = _selected;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: value.hour, minute: value.minute),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: '输入提醒时间',
      cancelText: '取消',
      confirmText: '确定',
      hourLabelText: '小时',
      minuteLabelText: '分钟',
      errorInvalidText: '请输入有效的 24 小时时间',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (mounted && time != null) {
      Navigator.pop(
        context,
        ReminderTime(hour: time.hour, minute: time.minute),
      );
    }
  }

  @override
  void dispose() {
    _hour.dispose();
    _minute.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.light ? PracticeColors.ink : PracticeColors.paper;
    Widget wheel(
      FixedExtentScrollController controller,
      int length,
      String label,
    ) => Expanded(
      child: Semantics(
        label: label,
        child: CupertinoPicker(
          scrollController: controller,
          itemExtent: (MediaQuery.textScalerOf(context).scale(24) * 1.35).clamp(
            44.0,
            72.0,
          ),
          looping: true,
          onSelectedItemChanged: (_) {},
          children: [
            for (int i = 0; i < length; i++)
              Center(
                child: Text(
                  i.toString().padLeft(2, '0'),
                  style: practiceText(
                    24,
                    color: color,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CupertinoTheme(
          data: CupertinoThemeData(
            brightness: widget.light ? Brightness.light : Brightness.dark,
          ),
          child: SizedBox(
            height: 210,
            child: Row(
              children: [
                wheel(_hour, 24, '小时'),
                Text(':', style: practiceText(24, color: color)),
                wheel(_minute, 60, '分钟'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: PracticePill(
                '手动输入',
                _enterTime,
                key: const Key('reminder_time_input'),
                icon: Icons.keyboard_alt_outlined,
                height: 48,
                color: widget.light ? PracticeColors.mist : Studio.panel,
                foreground: color,
                border: widget.light ? Studio.lightEdge : Studio.edge,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: StudioAction(
                '确定时间',
                () => Navigator.pop(context, _selected),
                arrow: false,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A record distinguishes choosing the whole song (null id) from dismissing.
Future<({String? id})?> pickPlanScope(
  BuildContext context,
  WidgetRef ref,
  PracticeSource song,
  List<PracticeSegment> items,
  String? initial, {
  bool instant = false,
}) async {
  String? value = items.any((e) => e.id == initial) ? initial : null;
  final choice = await studioSheet<({String? id, bool create})>(
    context,
    title: '选择练习范围',
    builder: (sheet) => StatefulBuilder(
      builder: (context, set) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .46,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length + 1,
                itemBuilder: (context, i) {
                  final segment = i == 0 ? null : items[i - 1];
                  final active = segment?.id == value;
                  return ListTile(
                    key: ValueKey('scope_${segment?.id ?? "full"}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    selected: active,
                    leading: Icon(
                      segment == null
                          ? Icons.music_note_rounded
                          : Icons.content_cut_rounded,
                    ),
                    title: Text(segment?.title ?? '整曲'),
                    subtitle: segment == null
                        ? null
                        : Text(songRange(segment.start, segment.end)),
                    trailing: Icon(
                      active
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                    ),
                    onTap: instant
                        ? () => Navigator.pop(sheet, (
                            id: segment?.id,
                            create: false,
                          ))
                        : () => set(() => value = segment?.id),
                  );
                },
              ),
            ),
            if (items.isEmpty)
              Text(
                '还没有片段。可以先输入 A、B 时间，也可以练习整曲。',
                style: practiceText(14, color: Studio.quiet),
              ),
            const SizedBox(height: 16),
            StudioAction(
              '新建 A-B 片段',
              () => Navigator.pop(sheet, (id: null, create: true)),
              key: const Key('plan_create_segment'),
              secondary: !instant,
              icon: Icons.add_rounded,
            ),
            if (!instant) ...[
              const SizedBox(height: 10),
              StudioAction(
                value == null ? '使用整曲' : '使用此片段',
                () => Navigator.pop(sheet, (id: value, create: false)),
              ),
            ],
          ],
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (!choice.create) return (id: choice.id);
  final limit = (song.duration?.inMilliseconds ?? 0) > 0 ? song.duration : null;
  final defaults = ref.read(appSettingsProvider).asData?.value;
  final service = ref.read(practiceSegmentServiceProvider);
  PracticeSegment? created;
  final selected = await showPracticeSheet<PracticeSegmentEditorResult>(
    context: context,
    title: '新建 A-B 片段',
    builder: (_) => PracticeSegmentEditorSheet(
      mode: PracticeSegmentEditorMode.create,
      sourceDuration: limit,
      initialValue: PracticeSegmentEditorResult(
        title: '片段 ${items.length + 1}',
        start: Duration.zero,
        end: limit != null && limit < const Duration(seconds: 30)
            ? limit
            : const Duration(seconds: 30),
        preferredSpeed: defaults?.defaultPlaybackSpeed ?? 1,
      ),
      onCreateInPlan: (input) async {
        created = await service.create(
          sourceId: song.id,
          sourceDuration: limit,
          title: input.title,
          start: input.start,
          end: input.end,
          preferredSpeed: input.preferredSpeed,
          note: input.note,
        );
      },
    ),
  );
  if (!context.mounted || selected == null || created == null) return null;
  ref.invalidate(practiceSegmentsProvider(song.id));
  return (id: created!.id);
}

class PracticeDays extends StatelessWidget {
  const PracticeDays({
    required this.days,
    required this.update,
    this.dayKey,
    this.lime = false,
    super.key,
  });
  final Set<int> days;
  final ValueChanged<Set<int>> update;
  final Key Function(int)? dayKey;
  final bool lime;
  @override
  Widget build(BuildContext context) {
    final color = lime ? Studio.lime : Studio.accent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (i, group) in [
              const {1, 2, 3, 4, 5, 6, 7},
              const {6, 7},
              const {1, 2, 3, 4, 5},
            ].indexed) ...[
              if (i != 0) const SizedBox(width: 8),
              Expanded(
                child: PracticePill(
                  repeatLabel(group),
                  () => update(Set.of(group)),
                  color: days.length == group.length && days.containsAll(group)
                      ? Studio.accent
                      : PracticeColors.glass,
                  key: ValueKey('repeat_$i'),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (int day = 1; day <= 7; day++)
              Expanded(
                child: Center(
                  child: Semantics(
                    label: '周${weekdays[day - 1]}',
                    selected: days.contains(day),
                    child: IconButton(
                      key: dayKey?.call(day),
                      padding: EdgeInsets.zero,
                      icon: CircleAvatar(
                        radius: 19,
                        backgroundColor: days.contains(day)
                            ? color
                            : const Color(0xff424051),
                        child: Text(
                          weekdays[day - 1],
                          style: practiceText(
                            14,
                            color: lime && days.contains(day)
                                ? PracticeColors.ink
                                : Colors.white,
                          ),
                        ),
                      ),
                      onPressed: () {
                        final next = Set<int>.of(days);
                        if (!next.add(day)) next.remove(day);
                        update(next);
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          days.isEmpty
              ? '请至少选择一天'
              : '已选${repeatLabel(days)}，共 ${days.length} 天',
          style: practiceText(
            13,
            color: days.isNotEmpty ? Studio.quiet : Studio.danger,
          ),
        ),
      ],
    );
  }
}
