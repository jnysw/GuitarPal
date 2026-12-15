import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../media/playback/local_video_playback_controller.dart';
import '../../audio_tools/domain/legacy_algorithm_models.dart';
import 'chord_practice_sheet.dart';
import 'chord_track_provider.dart';
import 'scrolling_chord_lane.dart';

enum ChordBoardLayout { video, dual, compact, current, next, focus, teaching }

class ChordPrompt extends StatelessWidget {
  const ChordPrompt({
    required this.layout,
    this.onAnalyse,
    this.onTogglePreview,
    super.key,
  });
  final ChordBoardLayout layout;
  final VoidCallback? onAnalyse, onTogglePreview;
  @override
  Widget build(BuildContext context) => PracticeSurface(
    radius: 24,
    color: const Color(0xa619182e),
    borderColor: const Color(0x5aebe4ff),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < 38) return const SizedBox.shrink();
        if (box.maxHeight < 112) {
          return Row(
            children: [
              Expanded(
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: TextButton.icon(
                    key: const Key('start_chord_analysis'),
                    onPressed: onAnalyse,
                    icon: const Icon(Icons.graphic_eq_rounded),
                    label: const Text('扒和弦 · 跟随练习'),
                  ),
                ),
              ),
              if (onTogglePreview != null)
                PracticePill('展开预览', onTogglePreview, height: 34),
            ],
          );
        }
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.graphic_eq_rounded,
                  color: PracticeColors.lime,
                  size: 28,
                ),
                const SizedBox(height: 8),
                Text(
                  '分析后，和弦与指法会随播放更新',
                  style: practiceText(14, color: PracticeColors.subtle),
                ),
                const SizedBox(height: 12),
                PracticePill(
                  '去扒和弦',
                  onAnalyse,
                  key: const Key('start_chord_analysis'),
                  color: PracticeColors.violet,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Current and next chord always use the original media clock, including
/// A–B loops, slow playback, scrubbing, and the saved calibration offset.
class PracticeChordBoard extends StatelessWidget {
  const PracticeChordBoard({
    super.key,
    required this.layout,
    required this.track,
    this.segmentTitle,
    required this.controller,
    required this.enabled,
    required this.onCalibrate,
    required this.onSeek,
    required this.showDiagrams,
    required this.expanded,
    this.onToggleExpanded,
    this.onTogglePreview,
    this.onFingering,
  });
  final ChordBoardLayout layout;
  final ChordTrack track;
  final String? segmentTitle;
  final LocalVideoPlaybackController controller;
  final bool enabled, showDiagrams, expanded;
  final VoidCallback onCalibrate;
  final VoidCallback? onTogglePreview, onToggleExpanded, onFingering;
  final ValueChanged<int> onSeek;

  @override
  Widget build(BuildContext context) {
    final playback = track.playback;
    final pos = controller.position.inMilliseconds;
    final current = playback.current(pos);
    final loop = controller.loopController;
    final range = loop.enabled ? loop.range : null;
    final following = playback.next(pos);
    final next =
        range != null &&
            pos >= range.start.inMilliseconds &&
            pos < range.end.inMilliseconds &&
            (following == null ||
                playback.sourceStart(following) >= range.end.inMilliseconds)
        ? playback.current(range.start.inMilliseconds) ??
              playback.next(range.start.inMilliseconds)
        : following;
    final key = playback.result.keyEstimate.trim();
    final title = key
        .replaceFirst(RegExp(r' major$', caseSensitive: false), ' 大调')
        .replaceFirst(RegExp(r' minor$', caseSensitive: false), ' 小调');
    final live = current?.displayLabel ?? '—',
        upcoming = next?.displayLabel ?? '—';

    void fingering() {
      if (onFingering != null) {
        onFingering!();
        return;
      }
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) =>
            ChordPracticeSheet(playback: playback, controller: controller),
      );
    }

    Widget settings() => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: Tooltip(
            message: playback.alignmentLabel,
            child: PracticePill(
              '校准',
              enabled ? onCalibrate : null,
              height: 32,
              padding: 20,
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: PracticePill(
            '指法',
            enabled ? fingering : null,
            key: const Key('video_chord_settings'),
            height: 32,
            padding: 20,
            fontSize: 13,
          ),
        ),
      ],
    );
    Widget lane() => ScrollingChordLane(
      playback: playback,
      positionMs: pos,
      playing: controller.isPlaying,
      compact: true,
      pills: true,
      enabled: enabled,
      onSeek: onSeek,
    );
    Widget text(
      String value,
      double size, {
      Color color = PracticeColors.paper,
    }) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        value,
        style: practiceText(
          size,
          color: color,
          weight: size >= 20 ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
    Widget diagram(LegacyChordSegment? chord, Color tint) => FittedBox(
      fit: BoxFit.contain,
      child: ChordVoicingCard(
        rawLabel: chord?.rawLabel,
        displayLabel: chord?.displayLabel ?? '—',
        thumbnail: true,
        previewColor: tint,
      ),
    );
    Widget value(bool active, {bool large = false}) {
      final label = active ? '当前和弦' : '下一和弦';
      final chord = active ? current : next;
      final tint = active ? PracticeColors.lime : PracticeColors.paper;
      final name = active ? live : upcoming;
      return Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: text(
                    label,
                    large ? 16 : 12,
                    color: PracticeColors.subtle,
                  ),
                ),
                const SizedBox(height: 2),
                Flexible(
                  flex: 3,
                  child: text(name, large ? 46 : 34, color: tint),
                ),
                if (active && layout == ChordBoardLayout.focus)
                  Flexible(child: text('下一和弦    $upcoming', 18))
                else if (active && title.isNotEmpty)
                  Flexible(
                    child: text(title, 12, color: PracticeColors.subtle),
                  ),
              ],
            ),
          ),
          if (showDiagrams)
            Expanded(
              flex: large ? 6 : 5,
              child: SizedBox.expand(child: diagram(chord, tint)),
            ),
        ],
      );
    }

    Widget pair(bool active) => Expanded(
      child: PracticeSurface(
        color: active ? const Color(0x444d3bc9) : Colors.transparent,
        borderColor: Colors.transparent,
        padding: const EdgeInsets.all(6),
        radius: 20,
        child: Column(
          children: [
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    text(active ? '当前' : '下一个', 14),
                    const SizedBox(width: 8),
                    text(
                      active ? live : upcoming,
                      showDiagrams ? 26 : 48,
                      color: active
                          ? PracticeColors.lime
                          : PracticeColors.paper,
                    ),
                  ],
                ),
              ),
            ),
            if (showDiagrams)
              Expanded(
                flex: 6,
                child: diagram(
                  active ? current : next,
                  active ? PracticeColors.lime : PracticeColors.paper,
                ),
              ),
          ],
        ),
      ),
    );
    Widget toggle() => IconButton(
      key: const Key('video_chord_display_toggle'),
      tooltip: expanded ? '收起和弦显示' : '展开和弦显示',
      onPressed: onToggleExpanded,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 36),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(
        expanded
            ? Icons.keyboard_arrow_up_rounded
            : Icons.keyboard_arrow_down_rounded,
        size: 20,
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final compact =
            layout == ChordBoardLayout.compact ||
            !expanded ||
            box.maxHeight < 88;
        if (compact) {
          return PracticeSurface(
            radius: 22,
            color: const Color(0xc8101017),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        text('当前和弦', 12),
                        const SizedBox(width: 7),
                        Semantics(
                          label: '当前和弦 $live',
                          child: text(live, 26, color: PracticeColors.lime),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            color: PracticeColors.pale,
                            size: 20,
                          ),
                        ),
                        text('下一和弦', 12),
                        const SizedBox(width: 7),
                        text(upcoming, 24),
                      ],
                    ),
                  ),
                ),
                if (onTogglePreview != null)
                  PracticePill(
                    '展开预览',
                    onTogglePreview,
                    height: 34,
                    fontSize: 13,
                  ),
                if (onToggleExpanded != null) toggle(),
              ],
            ),
          );
        }
        final dual = layout == ChordBoardLayout.dual;
        if (layout == ChordBoardLayout.video || dual) {
          final showLane = box.maxHeight >= 145;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: PracticeSurface(
                  color: dual
                      ? const Color(0xd11c1931)
                      : const Color(0x99222143),
                  borderColor: const Color(0x55ddd9eb),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
                  child: Column(
                    children: [
                      if (dual && box.maxHeight > 208)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                segmentTitle ?? '和弦转换',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: practiceText(
                                  16,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Flexible(
                              child: text(
                                title,
                                12,
                                color: PracticeColors.subtle,
                              ),
                            ),
                          ],
                        ),
                      Expanded(
                        child: Row(
                          children: [
                            if (dual)
                              pair(true)
                            else
                              Expanded(child: value(true)),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                color: PracticeColors.pale,
                                size: 19,
                              ),
                            ),
                            if (dual)
                              pair(false)
                            else
                              Expanded(child: value(false)),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (onToggleExpanded != null)
                            const SizedBox(width: 32),
                          Expanded(child: settings()),
                          if (onToggleExpanded != null) toggle(),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (showLane) ...[const SizedBox(height: 7), lane()],
            ],
          );
        }
        if (layout == ChordBoardLayout.teaching ||
            layout == ChordBoardLayout.current) {
          final teaching = layout == ChordBoardLayout.teaching;
          final withTitle = teaching && segmentTitle != null;
          Widget tag() => PracticeSurface(
            radius: 16,
            borderColor: Colors.transparent,
            color: const Color(0xff4c38ba),
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (segmentTitle != null)
                  Flexible(child: text(segmentTitle!, 13)),
                if (!teaching && title.isNotEmpty)
                  Flexible(child: text(title, 12)),
                const SizedBox(height: 6),
                Flexible(child: text(teaching ? '和弦转换' : '当前和弦', 15)),
                if (!teaching)
                  Flexible(
                    flex: 3,
                    child: text(live, 50, color: PracticeColors.lime),
                  ),
              ],
            ),
          );
          Widget diagramSlot(bool active) => Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  flex: showDiagrams ? 2 : 6,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          text(active ? '当前' : '下一个', 12),
                          const SizedBox(width: 6),
                          text(
                            active ? live : upcoming,
                            showDiagrams ? 24 : 36,
                            color: active
                                ? PracticeColors.lime
                                : PracticeColors.paper,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (showDiagrams)
                  Expanded(
                    flex: 6,
                    child: SizedBox.expand(
                      child: diagram(
                        active ? current : next,
                        active ? PracticeColors.lime : PracticeColors.paper,
                      ),
                    ),
                  ),
              ],
            ),
          );
          return PracticeSurface(
            radius: 24,
            color: const Color(0xff1c1c2d),
            padding: const EdgeInsets.all(8),
            child: teaching
                ? Row(
                    children: [
                      if (withTitle && box.maxWidth > 274) ...[
                        SizedBox(width: box.maxWidth * .26, child: tag()),
                        const SizedBox(width: 6),
                      ],
                      diagramSlot(true),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: PracticeColors.subtle,
                      ),
                      diagramSlot(false),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(flex: 4, child: SizedBox.expand(child: tag())),
                      if (showDiagrams)
                        Expanded(
                          flex: 6,
                          child: SizedBox.expand(
                            child: diagram(current, PracticeColors.lime),
                          ),
                        ),
                    ],
                  ),
          );
        }
        final focus = layout == ChordBoardLayout.focus;
        final controls = Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (focus)
              Align(
                alignment: Alignment.centerLeft,
                child: text(title, 16, color: PracticeColors.subtle),
              ),
            lane(),
            const SizedBox(height: 6),
            settings(),
          ],
        );
        return PracticeSurface(
          radius: 26,
          color: const Color(0xa00c091b),
          padding: const EdgeInsets.all(14),
          child: focus
              ? Row(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(child: controls),
                      ),
                    ),
                    const VerticalDivider(width: 26),
                    Expanded(child: value(true, large: true)),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: value(false, large: true)),
                    if (box.maxHeight > 156) ...[
                      const Divider(height: 14),
                      controls,
                    ] else
                      settings(),
                  ],
                ),
        );
      },
    );
  }
}
