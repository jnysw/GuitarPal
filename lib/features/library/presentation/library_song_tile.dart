import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../domain/song_progress.dart';

class LibrarySongTile extends StatelessWidget {
  const LibrarySongTile({
    required this.source,
    required this.progress,
    required this.index,
    required this.onTap,
    this.onLongPress,
    this.checked,
    this.light = false,
    this.selected = false,
    super.key,
  });
  final PracticeSource source;
  final SongProgress progress;
  final int index;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool? checked;
  final bool light, selected;

  @override
  Widget build(BuildContext context) {
    final color = light ? PracticeColors.ink : PracticeColors.paper;
    final tint = light
        ? (selected ? PracticeColors.violet : PracticeColors.secondary)
        : source.isCompleted
        ? const Color(0xffb0c7ff)
        : PracticeColors.lime;
    return PracticeSurface(
      onTap: onTap,
      onLongPress: onLongPress,
      selected: checked ?? (light ? selected : null),
      radius: 16,
      color: light
          ? (selected ? const Color(0xffebe8fd) : const Color(0xeff2f1f7))
          : checked != null
          ? const Color(0x610f1021)
          : const Color(0x0cfcfcfc),
      borderColor: light ? const Color(0x11523bcc) : PracticeColors.outline,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Center(
                child: Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: practiceText(14, color: tint, weight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    source.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: practiceText(
                      16,
                      color: color,
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    progress.summary(source),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: practiceText(
                      12,
                      color: light
                          ? PracticeColors.secondary
                          : source.isCompleted
                          ? tint
                          : const Color(0xccebedf5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              songTime(source.duration),
              style: practiceText(
                12,
                color: light ? PracticeColors.secondary : color,
              ),
            ),
            const SizedBox(width: 12),
            if (checked != null)
              Icon(
                checked! ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: checked! ? PracticeColors.lime : PracticeColors.subtle,
                size: 25,
              )
            else
              Icon(
                Icons.chevron_right_rounded,
                size: 24,
                color: light ? tint : const Color(0xffbeb4d8),
              ),
          ],
        ),
      ),
    );
  }
}
