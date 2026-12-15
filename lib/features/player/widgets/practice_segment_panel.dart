import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_segment/practice_segment.dart';
import '../../../media/playback/loop_controller.dart';
import '../../segments/presentation/practice_segment_note.dart';

class PracticeSegmentPanel extends ConsumerWidget {
  const PracticeSegmentPanel({
    super.key,
    required this.loop,
    required this.duration,
    required this.playing,
    required this.onPause,
    this.id = 'local',
    this.allowNew = false,
    this.canActivate = true,
    required this.segments,
    required this.onSave,
    required this.onActivate,
    required this.onEdit,
    required this.onDelete,
    this.onPlay,
    required this.landscape,
  });
  final LoopController loop;
  final Duration duration;
  final bool playing, allowNew, canActivate;
  final String id;
  final VoidCallback onPause;
  final AsyncValue<List<PracticeSegment>> segments;
  final VoidCallback onSave;
  final ValueChanged<PracticeSegment> onActivate, onEdit, onDelete;
  final ValueChanged<PracticeSegment>? onPlay;
  final bool landscape;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = segments.asData?.value
        .where((s) => loop.start == s.start && loop.end == s.end)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '已存片段',
                style: practiceText(19, weight: FontWeight.w700),
              ),
            ),
            PracticePill(
              allowNew && loop.range == null ? '新建片段' : '保存当前区间',
              loop.range == null && !allowNew ? null : onSave,
              key: Key('${id}_video_save_loop_segment'),
              height: 36,
              color: const Color(0x883e355e),
            ),
          ],
        ),
        const SizedBox(height: 10),
        segments.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => const Text('暂时无法读取已保存片段'),
          data: (items) => items.isEmpty
              ? const PracticeSurface(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.bookmarks_outlined,
                        color: PracticeColors.pale,
                      ),
                      SizedBox(height: 10),
                      Text('还没有练习片段'),
                      SizedBox(height: 6),
                      Text(
                        '在「循环」中设置 A、B 点并保存，下次可直接回到这一段。',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    for (final (i, s) in items.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: PracticeSurface(
                          key: ValueKey('${id}_segment_${s.id}'),
                          radius: landscape ? 16 : 24,
                          color: active == s
                              ? const Color(0xee362780)
                              : const Color(0x89100f19),
                          selected: active == s,
                          borderColor: active == s
                              ? PracticeColors.lime
                              : PracticeColors.outline,
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: landscape ? 4 : 10,
                          ),
                          onTap: canActivate
                              ? () => onActivate(s)
                              : () => onEdit(s),
                          onLongPress: () => onEdit(s),
                          child: Row(
                            children: [
                              if (!landscape) ...[
                                Text(
                                  (i + 1).toString().padLeft(2, '0'),
                                  style: practiceText(
                                    14,
                                    color: active == s
                                        ? PracticeColors.lime
                                        : PracticeColors.subtle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.title,
                                      style: practiceText(
                                        16,
                                        weight: FontWeight.w700,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (!landscape) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        songRange(s.start, s.end),
                                        style: practiceText(
                                          12,
                                          color: PracticeColors.subtle,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (landscape)
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      songRange(s.start, s.end),
                                      style: practiceText(14),
                                    ),
                                  ),
                                )
                              else if (duration > Duration.zero)
                                Flexible(
                                  child: _RangeBar(s, duration, active == s),
                                ),
                              PopupMenuButton<String>(
                                tooltip: '片段操作',
                                icon: const Icon(
                                  Icons.more_horiz_rounded,
                                  size: 20,
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 132,
                                ),
                                onSelected: (v) {
                                  if (v == 'note') {
                                    onPause();
                                    editPracticeSegmentNote(context, ref, s);
                                  } else if (v == 'edit') {
                                    onEdit(s);
                                  } else if (v == 'delete') {
                                    onDelete(s);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'note',
                                    child: Text('片段笔记'),
                                  ),
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('编辑片段'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('删除片段'),
                                  ),
                                ],
                              ),
                              if (canActivate)
                                IconButton(
                                  tooltip: active == s && playing
                                      ? '暂停片段'
                                      : '播放片段',
                                  style: IconButton.styleFrom(
                                    backgroundColor: active == s
                                        ? PracticeColors.lime
                                        : const Color(0x660e0d19),
                                    foregroundColor: active == s
                                        ? PracticeColors.ink
                                        : PracticeColors.paper,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    minimumSize: const Size.square(42),
                                  ),
                                  icon: Icon(
                                    active == s && playing
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_outlined,
                                  ),
                                  onPressed: () {
                                    if (active == s && playing) {
                                      onPause();
                                    } else {
                                      (onPlay ?? onActivate)(s);
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        if (active != null && !landscape)
          PracticeSurface(
            key: const Key('active_segment_note'),
            onTap: () {
              onPause();
              editPracticeSegmentNote(context, ref, active);
            },
            color: const Color(0xc52b254b),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${active.title} 的笔记',
                        style: practiceText(17, weight: FontWeight.w700),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(
                      Icons.edit_note_rounded,
                      color: PracticeColors.paper,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  active.note?.trim().isNotEmpty == true
                      ? active.note!
                      : '点这里记录指法或换和弦的注意事项',
                  style: practiceText(15, color: PracticeColors.subtle),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RangeBar extends StatelessWidget {
  const _RangeBar(this.segment, this.duration, this.selected);
  final PracticeSegment segment;
  final Duration duration;
  final bool selected;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = box.maxWidth / duration.inMilliseconds;
      return SizedBox(
        height: 12,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const SizedBox(
              height: 2,
              width: double.infinity,
              child: ColoredBox(color: Color(0x66ddd9eb)),
            ),
            Positioned(
              left: (segment.start.inMilliseconds * scale).clamp(
                0,
                box.maxWidth,
              ),
              width: ((segment.end - segment.start).inMilliseconds * scale)
                  .clamp(4, double.infinity),
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: selected ? PracticeColors.lime : PracticeColors.paper,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
