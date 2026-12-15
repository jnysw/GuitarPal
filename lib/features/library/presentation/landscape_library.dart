import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../../player/practice_resume_providers.dart';
import '../../recordings/practice_recording_providers.dart';
import '../../segments/practice_segment_providers.dart';
import '../domain/song_progress.dart';

class LandscapeLibrary extends ConsumerWidget {
  const LandscapeLibrary({
    required this.list,
    required this.selected,
    required this.progress,
    required this.onDetail,
    required this.onPractice,
    required this.menu,
    super.key,
  });
  final Widget list;
  final PracticeSource? selected;
  final SongProgress progress;
  final VoidCallback onDetail, onPractice;
  final Widget? menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = selected;
    final saved = ref.watch(practiceResumeProvider).asData?.value;
    final last = saved?.sourceId == song?.id ? saved : null;
    final segment = last?.segmentId == null
        ? null
        : ref
              .watch(practiceSegmentByIdProvider(last!.segmentId!))
              .asData
              ?.value;
    final recordings = song == null
        ? null
        : ref.watch(practiceRecordingsForSourceProvider(song.id)).asData?.value;
    final notes =
        progress.noteCount + (song?.note?.trim().isNotEmpty == true ? 1 : 0);
    final width = MediaQuery.sizeOf(context).width;
    final gap = width >= 800 ? 44.0 : 18.0;
    final sub = song == null
        ? ''
        : [
            if (segment != null && segment.sourceId == song.id) segment.title,
            if (last?.loopStart != null && last?.loopEnd != null)
              songRange(last!.loopStart, last.loopEnd)
            else if (last != null)
              songTime(last.position)
            else
              songPlatform(song.platform),
          ].join(' · ');
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: PracticeColors.theme(context, dark: false),
        child: Scaffold(
          body: PracticeBackdrop(
            PracticeScene.landscape,
            child: SafeArea(
              minimum: EdgeInsets.fromLTRB(gap, 14, gap, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 45, child: list),
                  SizedBox(width: gap),
                  Expanded(
                    flex: 55,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '曲目详情',
                                  style: practiceText(
                                    20,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              ?menu,
                            ],
                          ),
                          const SizedBox(height: 18),
                          if (song != null) ...[
                            PracticeSurface(
                              onTap: onDetail,
                              radius: 32,
                              color: const Color(0xbdf0eef9),
                              borderColor: PracticeColors.paper,
                              child: Stack(
                                children: [
                                  const Positioned(
                                    right: 10,
                                    top: 4,
                                    height: 100,
                                    width: 190,
                                    child: ExcludeSemantics(
                                      child: Image(
                                        image: AssetImage(
                                          'assets/practice/spoonbill.png',
                                        ),
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 100,
                                          ),
                                          child: Text(
                                            song.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: practiceText(
                                              22,
                                              color: PracticeColors.ink,
                                              weight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 88,
                                          ),
                                          child: Text(
                                            sub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: practiceText(
                                              14,
                                              color: PracticeColors.secondary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                        Row(
                                          children: [
                                            const Expanded(
                                              child: SongMotif(
                                                height: 44,
                                                color: PracticeColors.violet,
                                              ),
                                            ),
                                            const SizedBox(width: 14),
                                            Flexible(
                                              child: PracticePill(
                                                progress.started
                                                    ? '继续练习'
                                                    : '开始练习',
                                                onPractice,
                                                color: PracticeColors.ink,
                                                fontSize: 16,
                                                arrow: true,
                                                height: 48,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                for (final (index, stat) in [
                                  ('${progress.total}', '曲目片段'),
                                  ('$notes', '曲目笔记'),
                                  (
                                    recordings == null
                                        ? '—'
                                        : '${recordings.length}',
                                    '练习录音',
                                  ),
                                ].indexed) ...[
                                  if (index > 0) const SizedBox(width: 10),
                                  Expanded(
                                    child: PracticeSurface(
                                      onTap: onDetail,
                                      color: const Color(0xc9edeaf8),
                                      radius: 20,
                                      borderColor: Colors.transparent,
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            stat.$1,
                                            style: practiceText(
                                              18,
                                              color: index == 2
                                                  ? PracticeColors.ink
                                                  : PracticeColors.violet,
                                              weight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 20),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              stat.$2,
                                              style: practiceText(
                                                15,
                                                color: PracticeColors.ink,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ] else
                            const Center(
                              child: Image(
                                image: AssetImage(
                                  'assets/practice/spoonbill.png',
                                ),
                                height: 170,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
