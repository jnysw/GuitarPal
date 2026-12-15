import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/studio.dart';
import '../../core/platform/practice_reminder_gateway.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../../domain/practice_plan/reminder_time.dart';
import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../library/practice_source_providers.dart';
import '../segments/practice_segment_providers.dart';
import 'plan_ready_screen.dart';
import 'practice_plan_providers.dart';
import 'practice_reminder_providers.dart';
import 'widgets/plan_components.dart';
import 'widgets/plan_pickers.dart';

/// Stable widget keys exposed for navigation and widget tests.
abstract final class PlanEditorKeys {
  static const screen = Key('plan_editor_screen');
  static const nameField = Key('plan_name_field');
  static const sourceDropdown = Key('plan_source_dropdown');
  static const segmentDropdown = Key('plan_segment_dropdown');
  static const goalTypeControl = Key('plan_goal_type_control');
  static const loopGoalField = Key('plan_goal_loops_field');
  static const durationGoalField = Key('plan_goal_duration_minutes_field');
  static const startDateButton = Key('plan_start_date_button');
  static const endDateButton = Key('plan_end_date_button');
  static const saveButton = Key('plan_save_button');
  static const reminderSwitch = Key('plan_reminder_switch');
  static const reminderTimeButton = Key('plan_reminder_time_button');
  static const createPracticeButton = Key('plan_editor_create_practice_button');
  static const retryPlanButton = Key('plan_editor_retry_plan_button');
  static const retrySourcesButton = Key('plan_editor_retry_sources_button');
  static const retrySegmentsButton = Key('plan_editor_retry_segments_button');

  static Key weekday(int weekday) => ValueKey('plan_weekday_$weekday');
}

typedef PlanEditorPreset = ({CalendarDate day, int minutes, String name});

/// Creates or edits one single-target practice plan.
///
/// When [planId] is null a new plan is created. [initialSourceId] and
/// [initialSegmentId] can preselect a target for a new plan opened from the
/// library. Persisted values always take precedence while editing.
class PlanEditorScreen extends ConsumerStatefulWidget {
  const PlanEditorScreen({
    this.planId,
    this.initialSourceId,
    this.initialSegmentId,
    this.preset,
    this.fromImport = false,
    super.key,
  });

  final String? planId;
  final String? initialSourceId;
  final String? initialSegmentId;
  final PlanEditorPreset? preset;
  final bool fromImport;

  bool get isEditing => planId != null;

  @override
  ConsumerState<PlanEditorScreen> createState() => _PlanEditorScreenState();
}

class _PlanEditorScreenState extends ConsumerState<PlanEditorScreen> {
  bool _prefilled = false;
  final _nameController = TextEditingController();
  final _loopsController = TextEditingController(text: '10');
  final _minutesController = TextEditingController(text: '10');

  late CalendarDate _startDate;
  late CalendarDate _endDate;
  String? _selectedSourceId;
  String? _selectedSegmentId;
  PracticeGoalType _goalType = PracticeGoalType.loops;
  Set<int> _repeatWeekdays = {1, 2, 3, 4, 5, 6, 7};
  bool _reminderEnabled = false;
  ReminderTime _reminderTime = ReminderTime(hour: 20, minute: 0);
  PracticePlan? _editingPlan;
  bool _didInitializeEditingPlan = false;
  bool _isSaving = false;
  PracticePlan? _ready;

  @override
  void initState() {
    super.initState();
    final today = CalendarDate.fromDateTime(DateTime.now());
    _startDate = today;
    _endDate = today.addDays(6);
    final preset = widget.preset;
    if (!widget.isEditing && preset != null) {
      _startDate = preset.day;
      _endDate = preset.day;
      _repeatWeekdays = {preset.day.weekday};
      _goalType = PracticeGoalType.duration;
      _minutesController.text = preset.minutes.toString();
      _nameController.text = preset.name;
    }
    _selectedSourceId = widget.initialSourceId;
    _selectedSegmentId = widget.initialSegmentId;
  }

  @override
  void didUpdateWidget(covariant PlanEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isEditing &&
        (oldWidget.initialSourceId != widget.initialSourceId ||
            oldWidget.initialSegmentId != widget.initialSegmentId)) {
      _selectedSourceId = widget.initialSourceId;
      _selectedSegmentId = widget.initialSegmentId;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _loopsController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  void _initializeEditingPlan(PracticePlan plan) {
    if (_didInitializeEditingPlan) return;
    _didInitializeEditingPlan = true;
    _editingPlan = plan;
    _nameController.text = plan.name;
    _selectedSourceId = plan.sourceId;
    _selectedSegmentId = plan.segmentId;
    _goalType = plan.goal.type;
    _loopsController.text = (plan.goal.targetLoops ?? 10).toString();
    _minutesController.text = (plan.goal.targetDuration?.inMinutes ?? 10)
        .toString();
    _startDate = plan.startDate;
    _endDate = plan.endDate;
    _repeatWeekdays = Set<int>.of(plan.repeatWeekdays);
    _reminderEnabled = plan.reminderTime != null;
    _reminderTime = plan.reminderTime ?? ReminderTime(hour: 20, minute: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (_ready case final plan?) return PlanReadyScreen(plan: plan);
    final planId = widget.planId;
    if (planId != null) {
      final plan = ref.watch(practicePlanByIdProvider(planId));
      return plan.when(
        loading: () => _EditorScaffold(
          title: '编辑计划',
          child: const Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => _EditorScaffold(
          title: '编辑计划',
          child: _MessageView(
            icon: Icons.error_outline_rounded,
            title: '暂时无法读取计划',
            message: '请检查后重试。',
            action: FilledButton.icon(
              key: PlanEditorKeys.retryPlanButton,
              onPressed: () => ref.invalidate(practicePlanByIdProvider(planId)),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ),
        ),
        data: (plan) {
          if (plan == null) {
            return _EditorScaffold(
              title: '编辑计划',
              child: _MessageView(
                icon: Icons.event_busy_outlined,
                title: '这个计划不存在',
                message: '它可能已经被删除。',
                action: FilledButton(
                  onPressed: () => context.go('/plans'),
                  child: const Text('返回计划列表'),
                ),
              ),
            );
          }
          _initializeEditingPlan(plan);
          return _buildWithSources();
        },
      );
    }
    return _buildWithSources();
  }

  Widget _buildWithSources() {
    final sources = ref.watch(practiceSourcesProvider);
    return _EditorScaffold(
      key: PlanEditorKeys.screen,
      editing: widget.isEditing,
      busy: _isSaving,
      title: widget.isEditing ? '编辑计划' : '新建计划',
      child: sources.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => _MessageView(
          icon: Icons.library_music_outlined,
          title: '暂时无法读取练习库',
          message: '计划需要关联一个练习内容，请重试。',
          action: FilledButton.icon(
            key: PlanEditorKeys.retrySourcesButton,
            onPressed: () => ref.invalidate(practiceSourcesProvider),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('重试'),
          ),
        ),
        data: (items) {
          if (items.isEmpty) return const _EmptyLibraryView();
          return _buildForm(items);
        },
      ),
    );
  }

  Widget _buildForm(List<PracticeSource> sources) {
    final media = sources.where((s) => s.id == _selectedSourceId).firstOrNull;
    final segments = media == null
        ? null
        : ref.watch(practiceSegmentsProvider(media.id));
    final available = segments?.asData?.value ?? const <PracticeSegment>[];
    final segment = available
        .where((s) => s.id == _selectedSegmentId)
        .firstOrNull;
    final loops = _goalType == PracticeGoalType.loops;
    final enabled = !_isSaving;
    final missing = _selectedSegmentId != null && segment == null;
    if (!widget.isEditing && media != null && !_prefilled) {
      _prefilled = true;
      if (_nameController.text.isEmpty) {
        _nameController.text = media.title.characters.take(120).toString();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StudioTitle('计划名称'),
              const SizedBox(height: 10),
              StudioField(
                fieldKey: PlanEditorKeys.nameField,
                controller: _nameController,
                hint: '例如，一周指弹强化',
                enabled: enabled,
              ),
              const SizedBox(height: 16),
              const StudioTitle('练习内容'),
              ListTile(
                key: PlanEditorKeys.sourceDropdown,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.library_music_outlined),
                title: Text(
                  media?.title ??
                      (_selectedSourceId == null ? '从练习库选择曲目' : '原曲目已删除，请重新选择'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: practiceText(15),
                ),
                subtitle: media == null
                    ? null
                    : Text(
                        _platformLabel(media.platform),
                        style: practiceText(12, color: Studio.quiet),
                      ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: !enabled ? null : () => _source(sources, media),
              ),
              if (media != null) ...[
                const Divider(color: Studio.edge, height: 1),
                ListTile(
                  key: PlanEditorKeys.segmentDropdown,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.content_cut_rounded),
                  title: Text(
                    segment != null
                        ? '${segment.title} · ${songRange(segment.start, segment.end)}'
                        : missing
                        ? segments?.isLoading == true
                              ? '正在读取片段'
                              : '片段不可用，请重新选择'
                        : '整曲',
                    style: practiceText(15),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: !enabled || segments?.isLoading == true
                      ? null
                      : () async {
                          final selection = await pickPlanScope(
                            context,
                            ref,
                            media,
                            available,
                            _selectedSegmentId,
                          );
                          if (mounted && selection != null) {
                            setState(() => _selectedSegmentId = selection.id);
                          }
                        },
                ),
                if (segments?.hasError == true)
                  PracticePill(
                    '读取片段失败，点击重试',
                    () => ref.invalidate(practiceSegmentsProvider(media.id)),
                    key: PlanEditorKeys.retrySegmentsButton,
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StudioTitle('每次练习目标'),
              const SizedBox(height: 14),
              PracticeTabs(
                labels: const ['循环次数', '练习分钟'],
                key: PlanEditorKeys.goalTypeControl,
                index: loops ? 0 : 1,
                height: 44,
                accent: true,
                onSelected: (i) => setState(
                  () => _goalType = i == 0
                      ? PracticeGoalType.loops
                      : PracticeGoalType.duration,
                ),
              ),
              const SizedBox(height: 14),
              PlanNumberField(
                controller: loops ? _loopsController : _minutesController,
                unit: loops ? '次' : '分钟',
                enabled: enabled,
                fieldKey: loops
                    ? PlanEditorKeys.loopGoalField
                    : PlanEditorKeys.durationGoalField,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StudioTitle('练习日期与提醒'),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _DateButton(
                      key: PlanEditorKeys.startDateButton,
                      label: '开始日期',
                      date: _startDate,
                      onPressed: () => _pickDate(true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _DateButton(
                      key: PlanEditorKeys.endDateButton,
                      label: '截止日期',
                      date: _endDate,
                      onPressed: () => _pickDate(false),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              PracticeDays(
                days: _repeatWeekdays,
                dayKey: PlanEditorKeys.weekday,
                lime: !widget.isEditing,
                update: (days) => setState(() => _repeatWeekdays = days),
              ),
              const Divider(color: Studio.edge, height: 24),
              SwitchListTile(
                key: PlanEditorKeys.reminderSwitch,
                title: Text(
                  '提醒练习',
                  style: practiceText(16, weight: FontWeight.w700),
                ),
                contentPadding: EdgeInsets.zero,
                subtitle: !_reminderEnabled
                    ? Text('未开启', style: practiceText(13, color: Studio.quiet))
                    : null,
                value: _reminderEnabled,
                activeTrackColor: Studio.lime,
                activeThumbColor: Colors.white,
                onChanged: !enabled
                    ? null
                    : (v) => setState(() => _reminderEnabled = v),
              ),
              if (_reminderEnabled)
                PracticePill(
                  '提醒时间  ${_reminderTime.hhmm}',
                  _pickReminderTime,
                  icon: Icons.schedule_rounded,
                  key: PlanEditorKeys.reminderTimeButton,
                  height: 46,
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        StudioAction(
          _isSaving
              ? '正在保存…'
              : widget.isEditing
              ? '保存修改'
              : '创建计划',
          enabled ? () => _save(media != null, !missing) : null,
          key: PlanEditorKeys.saveButton,
        ),
      ],
    );
  }

  Future<void> _source(
    List<PracticeSource> sources,
    PracticeSource? current,
  ) async {
    final picked = await studioSheet<PracticeSource>(
      context,
      title: '选择练习曲目',
      builder: (sheet) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * .6,
        ),
        child: ListView.builder(
          itemCount: sources.length,
          shrinkWrap: true,
          itemBuilder: (context, i) {
            final source = sources[i];
            return ListTile(
              selected: source.id == current?.id,
              leading: const Icon(Icons.music_note_rounded),
              title: Text(source.title),
              subtitle: Text(_platformLabel(source.platform)),
              trailing: source.id == current?.id
                  ? const Icon(Icons.check_circle_rounded)
                  : null,
              onTap: () => Navigator.pop(sheet, source),
            );
          },
        ),
      ),
    );
    if (!mounted || picked == null || picked.id == current?.id) return;
    setState(() {
      if (_nameController.text.trim().isEmpty ||
          _nameController.text == current?.title) {
        _nameController.text = picked.title.characters.take(120).toString();
      }
      _selectedSourceId = picked.id;
      _selectedSegmentId = null;
    });
  }

  Future<void> _pickDate(bool start) async {
    final value = await pickPlanDate(
      context,
      title: start ? '选择开始日期' : '选择截止日期',
      date: start ? _startDate : _endDate,
      minimum: start ? null : _startDate,
    );
    if (!mounted || value == null) return;
    setState(() {
      if (start) {
        _startDate = value;
        if (_endDate < value) _endDate = value;
      } else {
        _endDate = value;
      }
    });
  }

  Future<void> _pickReminderTime() async {
    final selected = await pickStudioTime(context, _reminderTime);
    if (mounted && selected != null) setState(() => _reminderTime = selected);
  }

  Future<void> _save(bool validSource, bool validRange) async {
    if (_isSaving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!validSource) return _showMessage('请选择练习曲目');
    if (!validRange) return _showMessage('请选择有效的练习范围');
    if (_nameController.text.trim().isEmpty) return _showMessage('请输入计划名称');
    if (_repeatWeekdays.isEmpty) return _showMessage('请至少选择一天');
    if (!_repeatWeekdays.any(
      (day) =>
          _startDate.addDays((day - _startDate.weekday + 7) % 7) <= _endDate,
    )) {
      return _showMessage('所选日期范围内没有练习日，请调整重复日期');
    }
    final loops = _goalType == PracticeGoalType.loops;
    final number =
        int.tryParse(loops ? _loopsController.text : _minutesController.text) ??
        0;
    if (number < 1) return _showMessage('请输入大于 0 的${loops ? '循环次数' : '分钟数'}');
    if (!loops && number > 1440) return _showMessage('每天的练习目标不能超过 1440 分钟');

    final sourceId = _selectedSourceId;
    if (sourceId == null) return;
    final goal = switch (_goalType) {
      PracticeGoalType.loops => PracticeGoal.loops(
        int.parse(_loopsController.text),
      ),
      PracticeGoalType.duration => PracticeGoal.duration(
        Duration(minutes: int.parse(_minutesController.text)),
      ),
    };

    final reminderTime = _reminderEnabled ? _reminderTime : null;
    setState(() => _isSaving = true);
    try {
      final service = ref.read(practicePlanServiceProvider);
      final editingPlan = _editingPlan;
      final saved = editingPlan == null
          ? await service.create(
              name: _nameController.text,
              sourceId: sourceId,
              segmentId: _selectedSegmentId,
              goal: goal,
              startDate: _startDate,
              endDate: _endDate,
              repeatWeekdays: Set<int>.of(_repeatWeekdays),
              reminderTime: reminderTime,
            )
          : await service.update(
              editingPlan,
              name: _nameController.text,
              sourceId: sourceId,
              segmentId: _selectedSegmentId,
              goal: goal,
              startDate: _startDate,
              endDate: _endDate,
              repeatWeekdays: Set<int>.of(_repeatWeekdays),
              reminderTime: reminderTime,
            );
      if (!mounted) return;
      ref.invalidate(practicePlanByIdProvider(saved.id));
      ref.invalidate(practicePlansProvider);
      if (reminderTime != null) {
        ReminderPermissionStatus status;
        try {
          status = await ref
              .read(practiceReminderGatewayProvider)
              .requestPermission();
        } on Object {
          status = ReminderPermissionStatus.unavailable;
        }
        if (!mounted) return;
        final message = switch (status) {
          ReminderPermissionStatus.granted =>
            saved.nextReminderAfter(DateTime.now()) == null
                ? '计划已保存，计划有效期内已无可提醒的时间'
                : null,
          ReminderPermissionStatus.denied ||
          ReminderPermissionStatus.unavailable => '计划和提醒时间已保存，请检查系统通知权限',
          ReminderPermissionStatus.unsupported => '计划已保存，当前设备暂不支持练习提醒',
        };
        if (message != null) {
          final router = GoRouter.maybeOf(context);
          _showMessage(
            message,
            action: router == null
                ? null
                : SnackBarAction(
                    label: '提醒设置',
                    onPressed: () => router.push(
                      '/plans/${Uri.encodeComponent(saved.id)}/reminder',
                    ),
                  ),
          );
        }
      }
      if (widget.fromImport) {
        setState(() => _ready = saved);
      } else if (GoRouter.maybeOf(context)?.canPop() == true) {
        if (widget.preset != null) {
          context.pop(true);
        } else {
          context.pop();
        }
      } else if (GoRouter.maybeOf(context) != null) {
        context.go('/plans');
      }
    } on FormatException catch (error) {
      if (mounted) _showMessage(error.message);
    } on Object {
      if (mounted) _showMessage('保存计划失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showMessage(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }
}

class _EditorScaffold extends StatelessWidget {
  const _EditorScaffold({
    required this.title,
    required this.child,
    this.editing = true,
    this.busy = false,
    super.key,
  });
  final String title;
  final Widget child;
  final bool editing, busy;
  @override
  Widget build(BuildContext context) {
    void back() {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).maybePop();
      } else {
        GoRouter.maybeOf(context)?.go('/plans');
      }
    }

    return PopScope(
      canPop: !busy,
      child: PracticePage(
        scene: editing ? PracticeScene.plans : PracticeScene.creation,
        darkHeader: editing,
        child: AbsorbPointer(
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PracticeHeading(
                title,
                dark: editing,
                onBack: back,
                trailing: [
                  RoundAction(Icons.close_rounded, '取消编辑', back, dark: editing),
                ],
              ),
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton({
    required this.label,
    required this.date,
    required this.onPressed,
    super.key,
  });
  final String label;
  final CalendarDate date;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => PracticeSurface(
    radius: 15,
    padding: const EdgeInsets.all(12),
    borderColor: Studio.edge,
    color: const Color(0x55060410),
    onTap: onPressed,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: practiceText(13, color: Studio.quiet)),
            ),
            const Icon(Icons.date_range_rounded, size: 16),
          ],
        ),
        const SizedBox(height: 7),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            date.toString(),
            style: practiceText(15, weight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView();

  @override
  Widget build(BuildContext context) {
    return _MessageView(
      icon: Icons.library_music_outlined,
      title: '还没有可加入计划的练习',
      message: '请先通过链接或本地视频新建练习内容，再回来创建计划。',
      action: FilledButton.icon(
        key: PlanEditorKeys.createPracticeButton,
        onPressed: () => context.push('/create?returnTo=plan'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('新建练习'),
      ),
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return StudioCard(
      child: Column(
        children: [
          Icon(icon, color: PracticeColors.pale, size: 48),
          const SizedBox(height: 14),
          Text(title, style: practiceText(17, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(message, style: practiceText(14, color: Studio.quiet)),
          const SizedBox(height: 18),
          action,
        ],
      ),
    );
  }
}

String _platformLabel(SourcePlatform platform) {
  return switch (platform) {
    SourcePlatform.local => '本地视频',
    SourcePlatform.youtube => 'YouTube',
    SourcePlatform.bilibili => 'Bilibili',
    SourcePlatform.douyin => '抖音',
    SourcePlatform.instagram => 'Instagram',
    SourcePlatform.xiaohongshu => '小红书',
    SourcePlatform.genericWeb => '网页',
  };
}
