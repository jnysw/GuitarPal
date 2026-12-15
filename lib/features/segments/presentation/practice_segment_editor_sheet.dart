import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../app/practice_design/practice_sheet.dart';
import '../../../media/playback/playback_speed.dart';
import '../../player/widgets/precise_playback_speed_control.dart';
import 'practice_segment_timecode.dart';

enum PracticeSegmentEditorMode { create, edit, note }

/// The validated, presentation-layer value returned by the segment editor.
///
/// This deliberately does not contain persistence identifiers or timestamps,
/// so both the player and the detail page can decide whether to create or
/// update a domain object after the sheet closes.
final class PracticeSegmentEditorResult {
  const PracticeSegmentEditorResult({
    required this.title,
    required this.start,
    required this.end,
    this.preferredSpeed = 1.0,
    this.note,
  });

  final String title;
  final Duration start;
  final Duration end;
  final double preferredSpeed;
  final String? note;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PracticeSegmentEditorResult &&
            other.title == title &&
            other.start == start &&
            other.end == end &&
            other.preferredSpeed == preferredSpeed &&
            other.note == note;
  }

  @override
  int get hashCode => Object.hash(title, start, end, preferredSpeed, note);

  @override
  String toString() {
    return 'PracticeSegmentEditorResult('
        'title: $title, start: $start, end: $end, '
        'preferredSpeed: $preferredSpeed, note: $note)';
  }
}

/// Stable keys shared by integration and widget tests.
abstract final class PracticeSegmentEditorKeys {
  static const sheet = Key('practice_segment_editor_sheet');
  static const title = Key('practice_segment_editor_title');
  static const start = Key('practice_segment_editor_start');
  static const end = Key('practice_segment_editor_end');
  static const preferredSpeed = Key('practice_segment_editor_speed');
  static const note = Key('practice_segment_editor_note');
  static const cancel = Key('practice_segment_editor_cancel');
  static const save = Key('practice_segment_editor_save');
}

Future<PracticeSegmentEditorResult?> showPracticeSegmentEditorSheet({
  required BuildContext context,
  required PracticeSegmentEditorMode mode,
  PracticeSegmentEditorResult? initialValue,
}) {
  if (mode != PracticeSegmentEditorMode.create && initialValue == null) {
    throw ArgumentError.notNull('initialValue');
  }

  return showPracticeSheet<PracticeSegmentEditorResult>(
    context: context,
    title: switch (mode) {
      PracticeSegmentEditorMode.note => '片段笔记',
      PracticeSegmentEditorMode.edit => '编辑练习片段',
      PracticeSegmentEditorMode.create =>
        initialValue == null ? '新建练习片段' : '保存为片段',
    },
    builder: (_) =>
        PracticeSegmentEditorSheet(mode: mode, initialValue: initialValue),
  );
}

class PracticeSegmentEditorSheet extends StatefulWidget {
  PracticeSegmentEditorSheet({
    required this.mode,
    this.initialValue,
    super.key,
  }) {
    if (mode != PracticeSegmentEditorMode.create && initialValue == null) {
      throw ArgumentError.notNull('initialValue');
    }
  }

  final PracticeSegmentEditorMode mode;
  final PracticeSegmentEditorResult? initialValue;

  @override
  State<PracticeSegmentEditorSheet> createState() =>
      _PracticeSegmentEditorSheetState();
}

class _PracticeSegmentEditorSheetState
    extends State<PracticeSegmentEditorSheet> {
  static const _defaultValue = PracticeSegmentEditorResult(
    title: '',
    start: Duration.zero,
    end: Duration(seconds: 30),
  );
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  late final TextEditingController _noteController;
  late double _preferredSpeed;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialValue ?? _defaultValue;
    _titleController = TextEditingController(text: initial.title);
    _startController = TextEditingController(
      text: formatPracticeTimecode(initial.start),
    );
    _endController = TextEditingController(
      text: formatPracticeTimecode(initial.end),
    );
    _noteController = TextEditingController(text: initial.note ?? '');
    _preferredSpeed = initial.preferredSpeed.isFinite
        ? normalizePlaybackSpeed(initial.preferredSpeed)
        : 1.0;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _startController.dispose();
    _endController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String? _validateTitle(String? value) {
    final title = value?.trim() ?? '';
    if (title.isEmpty) return '请输入片段名称';
    if (title.length > 120) return '片段名称不能超过 120 个字符';
    return null;
  }

  String? _validateStart(String? value) {
    if (tryParsePracticeTimecode(value ?? '') == null) {
      return '请输入 m:ss.SSS 或 h:mm:ss.SSS';
    }
    return null;
  }

  String? _validateEnd(String? value) {
    final end = tryParsePracticeTimecode(value ?? '');
    if (end == null) return '请输入 m:ss.SSS 或 h:mm:ss.SSS';
    final start = tryParsePracticeTimecode(_startController.text);
    if (start != null && end <= start) return 'B 点必须晚于 A 点';
    return null;
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final note = _noteController.text.trim();
    Navigator.of(context).pop(
      PracticeSegmentEditorResult(
        title: _titleController.text.trim(),
        start: tryParsePracticeTimecode(_startController.text)!,
        end: tryParsePracticeTimecode(_endController.text)!,
        preferredSpeed: _preferredSpeed,
        note: note.isEmpty ? null : note,
      ),
    );
  }

  bool _expanded = false;

  InputDecoration _input(String label, String hint) => InputDecoration(
    filled: true,
    fillColor: const Color(0xcf1c1b25),
    labelText: label,
    hintText: hint,
    errorMaxLines: 3,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide.none,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  );

  Widget _time(bool first) => TextFormField(
    key: first
        ? PracticeSegmentEditorKeys.start
        : PracticeSegmentEditorKeys.end,
    controller: first ? _startController : _endController,
    keyboardType: TextInputType.datetime,
    textInputAction: TextInputAction.next,
    validator: first ? _validateStart : _validateEnd,
    decoration: _input(first ? 'A 点' : 'B 点', first ? '0:00' : '0:30'),
  );

  @override
  Widget build(BuildContext context) {
    final editing = widget.mode == PracticeSegmentEditorMode.edit;
    final noteOnly = widget.mode == PracticeSegmentEditorMode.note;
    final quick = !editing && !noteOnly && widget.initialValue != null;
    final narrow =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 20;
    final range = '${_startController.text} – ${_endController.text}';
    return KeyedSubtree(
      key: PracticeSegmentEditorKeys.sheet,
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (noteOnly) ...[
              Text(
                _titleController.text,
                style: practiceText(20, weight: FontWeight.w700),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Text(
                range,
                style: practiceText(14, color: PracticeColors.subtle),
              ),
              const SizedBox(height: 18),
            ] else ...[
              if (quick && !_expanded) ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text('循环区间', style: practiceText(15)),
                    Text(
                      range,
                      style: practiceText(16, weight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
              TextFormField(
                key: PracticeSegmentEditorKeys.title,
                controller: _titleController,
                maxLength: 120,
                validator: _validateTitle,
                textInputAction: quick && !_expanded
                    ? TextInputAction.done
                    : TextInputAction.next,
                decoration: _input('片段名称', '例如主歌扫弦').copyWith(counterText: ''),
              ),
              if (quick && !_expanded)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const Key('segment_more_options'),
                    onPressed: () => setState(() => _expanded = true),
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: const Text('调整时间、倍速和笔记'),
                  ),
                ),
              if (!quick || _expanded) ...[
                const SizedBox(height: 16),
                if (narrow) ...[
                  _time(true),
                  const SizedBox(height: 12),
                  _time(false),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _time(true)),
                      const SizedBox(width: 12),
                      Expanded(child: _time(false)),
                    ],
                  ),
                const SizedBox(height: 8),
                Text(
                  '可精确到毫秒，例如 1:23.500。',
                  style: practiceText(12, color: PracticeColors.subtle),
                ),
                const SizedBox(height: 16),
                PrecisePlaybackSpeedControl(
                  key: PracticeSegmentEditorKeys.preferredSpeed,
                  value: _preferredSpeed,
                  enabled: true,
                  label: '推荐练习倍速',
                  onChanged: (value) => setState(() => _preferredSpeed = value),
                ),
                const SizedBox(height: 16),
              ],
            ],
            if (noteOnly || !quick || _expanded)
              TextFormField(
                key: PracticeSegmentEditorKeys.note,
                controller: _noteController,
                minLines: 3,
                maxLines: 6,
                maxLength: 2000,
                textInputAction: TextInputAction.newline,
                decoration: _input(
                  noteOnly ? '笔记' : '练习笔记（可选）',
                  '记录指法、节奏或需要注意的地方',
                ).copyWith(alignLabelWithHint: true),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (!quick && !noteOnly) ...[
                  Expanded(
                    child: PracticePill(
                      '取消',
                      () => Navigator.pop(context),
                      key: PracticeSegmentEditorKeys.cancel,
                      height: 44,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 2,
                  child: PracticePill(
                    noteOnly
                        ? '保存笔记'
                        : quick
                        ? '保存片段'
                        : editing
                        ? '保存修改'
                        : '创建片段',
                    _submit,
                    key: PracticeSegmentEditorKeys.save,
                    height: 46,
                    arrow: true,
                    color: const Color(0xff212828),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
