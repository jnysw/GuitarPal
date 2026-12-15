import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../../player/application/practice_resume.dart';
import '../domain/song_progress.dart';

class ResumeSongCard extends StatelessWidget {
  const ResumeSongCard({
    required this.song,
    required this.bookmark,
    required this.progress,
    required this.start,
    required this.more,
    super.key,
  });
  final PracticeSource? song;
  final PracticeResumeBookmark? bookmark;
  final SongProgress progress;
  final VoidCallback start;
  final Widget? more;

  @override
  Widget build(BuildContext context) {
    final title = song?.title ?? '开始练习';
    final saved = bookmark?.sourceId == song?.id && song != null;
    final String summary;
    if (song == null) {
      summary = '导入第一首曲目';
    } else if (progress.total > 0) {
      summary = '${progress.practised}/${progress.total}';
    } else if (saved) {
      summary =
          '${songTime(bookmark!.position)} · ${bookmark!.speed.toStringAsFixed(2)}×';
    } else {
      summary = song!.duration == null
          ? songPlatform(song!.platform)
          : songTime(song!.duration);
    }
    final large = MediaQuery.textScalerOf(context).scale(20) > 24;
    return PracticeSurface(
      radius: 32,
      borderColor: Colors.transparent,
      gradient: PracticeColors.cardGradient,
      onTap: start,
      child: SizedBox(
        height: large ? 218 : 188,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const CustomPaint(painter: _PearlArc()),
            const Positioned.fill(
              child: ExcludeSemantics(
                child: Image(
                  image: AssetImage('assets/practice/spoonbill.png'),
                  alignment: Alignment.centerRight,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Positioned(
              left: 22,
              top: 19,
              bottom: 20,
              right: 0,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: .51,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      saved
                          ? '已暂存'
                          : song == null
                          ? '我的练习库'
                          : '最近曲目',
                      style: practiceText(13, color: const Color(0xccebedf5)),
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: practiceText(22, weight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.circle,
                            size: 16,
                            color: PracticeColors.lime,
                          ),
                          const SizedBox(width: 4),
                          Text(summary, style: practiceText(14)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    PracticePill(
                      song == null ? '导入' : 'Start',
                      start,
                      key: const Key('library_resume_practice'),
                      arrow: true,
                      color: const Color(0x333e423c),
                      fontSize: 16,
                      height: 40,
                      padding: 12,
                    ),
                  ],
                ),
              ),
            ),
            if (more != null) Positioned(top: 2, right: 10, child: more!),
          ],
        ),
      ),
    );
  }
}

/// The violet ellipse from the artboard is independent of the mascot.
class _PearlArc extends CustomPainter {
  const _PearlArc();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.save();
    canvas.transform(
      Float64List.fromList([
        .641 * w,
        -.154 * h,
        0,
        0,
        .039 * w,
        .659 * h,
        0,
        0,
        0,
        0,
        1,
        0,
        .641 * w,
        .032 * h,
        0,
        1,
      ]),
    );
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          const [
            Color(0x521b1f28),
            Color(0xa61b1f28),
            Color(0xf5292047),
            Color(0xff382482),
            Color(0xff523bcc),
            Color(0xff7965e1),
            Color(0xff8c7cea),
            Color(0xa6523bcc),
            Color(0x4d382482),
            Color(0x00292047),
          ],
          const [0, .32, .57, .705, .798, .875, .908, .95, .978, 1],
        ),
    );
    canvas.restore();
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * .5),
          Offset(.86 * w, h * .4),
          const [
            Color(0xed192a2b),
            Color(0xd91b1f28),
            Color(0x8f1b1f28),
            Color(0x331b1f28),
            Color(0x001b1f28),
          ],
          const [0, .22, .45, .64, .78],
        ),
    );
  }

  @override
  bool shouldRepaint(_PearlArc oldDelegate) => false;
}

class PracticeDock extends StatelessWidget {
  const PracticeDock({required this.onPractice, super.key});
  final VoidCallback onPractice;
  @override
  Widget build(BuildContext context) {
    Widget destination(
      String label,
      IconData icon,
      Key key,
      VoidCallback onPressed, {
      bool selected = false,
    }) {
      final color = selected ? PracticeColors.lime : const Color(0xccfcfcfc);
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            key: key,
            onTap: onPressed,
            borderRadius: BorderRadius.circular(30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 25),
                const SizedBox(height: 2),
                Text(label, style: practiceText(12, color: color)),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 324),
            child: PracticeSurface(
              radius: 32,
              color: const Color(0x82453f53),
              borderColor: const Color(0x68fcfcfc),
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    destination(
                      '计划',
                      Icons.article_outlined,
                      const Key('navigation_plans'),
                      () => context.go('/plans'),
                    ),
                    SizedBox.square(
                      dimension: 56,
                      child: IconButton(
                        key: const Key('navigation_create'),
                        style: IconButton.styleFrom(
                          backgroundColor: PracticeColors.paper,
                          foregroundColor: PracticeColors.ink,
                        ),
                        icon: const Icon(Icons.add_rounded, size: 30),
                        onPressed: () => context.push('/create'),
                        tooltip: '导入曲目',
                      ),
                    ),
                    destination(
                      '练习',
                      Icons.queue_music_rounded,
                      const Key('navigation_library'),
                      onPractice,
                      selected: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
