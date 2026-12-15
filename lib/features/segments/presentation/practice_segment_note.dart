import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/practice_segment/practice_segment.dart';
import '../practice_segment_providers.dart';
import 'practice_segment_editor_sheet.dart';

Future<void> editPracticeSegmentNote(
  BuildContext context,
  WidgetRef ref,
  PracticeSegment segment,
) async {
  final value = await showPracticeSegmentEditorSheet(
    context: context,
    mode: PracticeSegmentEditorMode.note,
    initialValue: PracticeSegmentEditorResult(
      title: segment.title,
      start: segment.start,
      end: segment.end,
      note: segment.note,
      preferredSpeed: segment.preferredSpeed,
    ),
  );
  if (value == null || !context.mounted || value.note == segment.note) return;
  String message;
  try {
    await ref
        .read(practiceSegmentServiceProvider)
        .updateNote(segment, value.note);
    message = value.note == null ? '已清除片段笔记' : '已保存片段笔记';
  } on Object catch (error) {
    message = error is FormatException ? error.message : '保存笔记失败，请重试';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
