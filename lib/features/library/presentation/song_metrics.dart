import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';

enum SongMetric { notes, segments, recordings, chords }

class SongMetrics extends StatelessWidget {
  const SongMetrics({
    required this.notes,
    required this.segments,
    required this.recordings,
    required this.recordingTime,
    required this.chords,
    required this.onSelect,
    required this.localVideo,
    required this.canAnalyse,
    super.key,
  });
  final int notes, segments, recordings, chords;
  final Duration recordingTime;
  final bool localVideo, canAnalyse;
  final ValueChanged<SongMetric> onSelect;

  @override
  Widget build(BuildContext context) {
    const curve = Radius.circular(28);
    const corner = Radius.circular(8);
    Widget tile(
      SongMetric tab,
      IconData icon,
      String value,
      String label,
      Color color,
      BorderRadius shape,
    ) {
      return Expanded(
        child: PracticeSurface(
          key: ValueKey('song_metric_${tab.name}'),
          color: color,
          corners: shape,
          onTap: () => onSelect(tab),
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: PracticeColors.paper, size: 29),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: practiceText(22, weight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Text(
                      label,
                      style: practiceText(16, weight: FontWeight.w600),
                    ),
                    const SizedBox(width: 12),
                    if (tab != SongMetric.chords)
                      Text(
                        '管理',
                        style: practiceText(12, color: PracticeColors.subtle),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final ring = Expanded(
      child: Semantics(
        button: true,
        child: InkWell(
          key: const Key('song_metric_recordings'),
          customBorder: const CircleBorder(),
          onTap: () => onSelect(SongMetric.recordings),
          child: AspectRatio(
            aspectRatio: 1,
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xff181524),
                border: Border.all(
                  color: recordings > 0
                      ? PracticeColors.lime
                      : const Color(0xff4b4274),
                  width: 12,
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('练习录音', style: practiceText(15)),
                    const SizedBox(height: 5),
                    Text(
                      '$recordings 条',
                      style: practiceText(
                        22,
                        weight: FontWeight.bold,
                        color: recordings > 0
                            ? PracticeColors.lime
                            : PracticeColors.paper,
                      ),
                    ),
                    if (recordings > 0)
                      Text(
                        songTime(recordingTime),
                        style: practiceText(12, color: PracticeColors.subtle),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return AspectRatio(
      aspectRatio: 1,
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tile(
                  SongMetric.notes,
                  Icons.description_outlined,
                  '$notes 个',
                  '曲目笔记',
                  const Color(0x441b1f28),
                  const BorderRadius.only(
                    topLeft: corner,
                    topRight: curve,
                    bottomLeft: curve,
                    bottomRight: curve,
                  ),
                ),
                const SizedBox(width: 8),
                tile(
                  SongMetric.segments,
                  Icons.data_array_rounded,
                  '$segments 个',
                  '曲目片段',
                  const Color(0x3ba59aca),
                  const BorderRadius.only(
                    topLeft: corner,
                    topRight: Radius.circular(104),
                    bottomLeft: curve,
                    bottomRight: corner,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ring,
                const SizedBox(width: 8),
                tile(
                  SongMetric.chords,
                  Icons.music_note_outlined,
                  canAnalyse
                      ? '$chords 份'
                      : localVideo
                      ? '暂未开放'
                      : '仅本地视频',
                  '扒谱结果',
                  const Color(0xdb170f38),
                  const BorderRadius.only(
                    topLeft: curve,
                    topRight: curve,
                    bottomLeft: curve,
                    bottomRight: corner,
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
