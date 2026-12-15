import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_segment/practice_segment.dart';
import '../../../media/playback/loop_controller.dart';
import '../../segments/presentation/practice_segment_progress_slider.dart';
import '../../segments/presentation/practice_segment_timecode.dart';

/// The same controls can drive a platform view or an embedded video.
/// Each source keeps its own clock, rate limits and seek semantics.
class PracticeTransportBar extends StatelessWidget {
  const PracticeTransportBar({
    super.key,
    required this.id,
    required this.loopController,
    required this.position,
    required this.duration,
    required this.segments,
    required this.ready,
    required this.speed,
    required this.isPlaying,
    required this.onActivateSegment,
    required this.onPlayPause,
    required this.onSpeed,
    required this.seek,
    required this.previewPosition,
    required this.extraAction,
    this.playerError,
    this.landscape = false,
    this.inline = false,
    this.compact = false,
  });

  final String id;
  final LoopController loopController;
  final Duration position, duration;
  final bool ready, isPlaying, landscape, inline, compact;
  final double speed;
  final String? playerError;
  final List<PracticeSegment> segments;
  final ValueChanged<PracticeSegment> onActivateSegment;
  final ValueChanged<Duration> seek, previewPosition;
  final VoidCallback? onPlayPause, onSpeed;
  final Widget extraAction;

  @override
  Widget build(BuildContext context) {
    final controlSize = compact ? 42.0 : 56.0;
    Widget label(String text) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, style: practiceText(12)),
    );
    final timeline = Row(
      children: [
        SizedBox(
          width: duration.inHours > 0 ? 54 : 34,
          child: label(songTime(position)),
        ),
        Expanded(
          child: SizedBox(
            height: compact ? 30 : 36,
            child: PracticeSegmentProgressSlider(
              duration: duration,
              position: position,
              segments: segments,
              enabled: ready,
              activeLoop: loopController,
              sliderKey: Key('${id}_position_slider'),
              onChanged: (v) =>
                  previewPosition(Duration(milliseconds: v.round())),
              onChangeEnd: (v) => seek(Duration(milliseconds: v.round())),
              onSegmentTap: onActivateSegment,
            ),
          ),
        ),
        SizedBox(
          width: duration.inHours > 0 ? 54 : 34,
          child: label(songTime(duration)),
        ),
      ],
    );
    final volume = extraAction;
    final rate = Tooltip(
      message: '调节练习倍速',
      child: PracticePill(
        '${speed.toStringAsFixed(2)}×',
        ready ? onSpeed : null,
        key: const Key('practice_speed_settings'),
        color: Colors.transparent,
        border: Colors.transparent,
        padding: 3,
        height: 40,
      ),
    );
    Widget skip(bool forward) => Tooltip(
      message: forward ? '前进 5 秒' : '后退 5 秒',
      child: PracticePill(
        forward ? '+5 秒' : '−5 秒',
        ready
            ? () => seek(position + Duration(seconds: forward ? 5 : -5))
            : null,
        height: 34,
        padding: 6,
        color: const Color(0x0dfcfcfc),
        fontSize: 14,
      ),
    );
    final play = SizedBox.square(
      dimension: controlSize,
      child: IconButton(
        key: Key('${id}_play_pause'),
        tooltip: isPlaying ? '暂停' : '播放',
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: PracticeColors.lime,
          foregroundColor: PracticeColors.ink,
          disabledBackgroundColor: const Color(0x668fce83),
        ),
        icon: Icon(
          isPlaying ? Icons.pause_rounded : Icons.play_arrow_outlined,
          size: 32,
        ),
        onPressed: onPlayPause,
      ),
    );
    final buttons = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!inline) Expanded(child: landscape ? rate : volume),
        const SizedBox(width: 4),
        Flexible(child: skip(false)),
        const SizedBox(width: 7),
        play,
        const SizedBox(width: 7),
        Flexible(child: skip(true)),
        const SizedBox(width: 4),
        if (!inline) Expanded(child: landscape ? volume : rate),
      ],
    );
    if (inline) {
      return Row(
        children: [
          SizedBox(width: 188, child: buttons),
          const SizedBox(width: 10),
          Expanded(child: timeline),
          const SizedBox(width: 8),
          rate,
          const SizedBox(width: 8),
          volume,
        ],
      );
    }
    return PracticeSurface(
      radius: 28,
      color: landscape ? const Color(0x330c091b) : const Color(0xd9101017),
      borderColor: landscape ? Colors.transparent : const Color(0x61fcfcfc),
      padding: EdgeInsets.fromLTRB(
        landscape ? 6 : 12,
        compact ? 0 : 4,
        landscape ? 6 : 12,
        compact ? 2 : 7,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playerError case final error?)
            Tooltip(
              message: error,
              child: Text(
                error,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: practiceText(12, color: const Color(0xffffb8ae)),
              ),
            ),
          timeline,
          buttons,
        ],
      ),
    );
  }
}

class PracticeLoopPanel extends StatelessWidget {
  const PracticeLoopPanel({
    required this.loop,
    required this.ready,
    required this.onSetA,
    required this.onSetB,
    required this.onToggle,
    required this.onClear,
    required this.onSave,
    this.waveform,
    this.landscape = false,
    this.id = 'local_video',
    this.saveKey,
    super.key,
  });
  final String id;
  final Key? saveKey;
  final LoopController loop;
  final bool ready;
  final VoidCallback onSave, onSetA, onClear;
  final bool Function() onSetB;
  final ValueChanged<bool> onToggle;
  final Widget? waveform;
  final bool landscape;
  @override
  Widget build(BuildContext context) {
    final waiting = loop.start != null && loop.end == null;
    Widget point(bool first) {
      final time = first ? loop.start : loop.end;
      final label = first ? 'A 起点' : 'B 终点';
      return Expanded(
        child: PracticeSurface(
          key: Key(first ? '${id}_set_loop_a' : '${id}_set_loop_b'),
          onTap: ready
              ? () {
                  if (first) {
                    onSetA();
                  } else if (!onSetB()) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            loop.start == null ? '请先设置 A 起点' : 'B 点必须晚于 A 点',
                          ),
                        ),
                      );
                  }
                }
              : null,
          radius: 12,
          color: waiting && !first
              ? const Color(0xff392979)
              : const Color(0xb3090812),
          borderColor: waiting && !first
              ? PracticeColors.lime
              : PracticeColors.outline,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SizedBox(
            height: landscape ? 66 : 55,
            child: LayoutBuilder(
              builder: (context, box) {
                final stacked =
                    box.maxWidth < 105 ||
                    MediaQuery.textScalerOf(context).scale(12) > 16;
                return Flex(
                  direction: stacked ? Axis.vertical : Axis.horizontal,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      flex: 4,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: practiceText(12, color: PracticeColors.subtle),
                        ),
                      ),
                    ),
                    SizedBox(width: stacked ? 0 : 6, height: stacked ? 3 : 0),
                    Expanded(
                      flex: 7,
                      child: Align(
                        alignment: stacked
                            ? Alignment.center
                            : Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            time == null
                                ? '设为 ${first ? 'A' : 'B'}'
                                : formatPracticeTimecode(time),
                            style: practiceText(
                              time == null ? 15 : 19,
                              weight: FontWeight.w600,
                              color: time == null
                                  ? PracticeColors.lime
                                  : PracticeColors.paper,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    }

    return PracticeSurface(
      radius: 26,
      color: landscape ? Colors.transparent : const Color(0x33282747),
      borderColor: landscape ? Colors.transparent : PracticeColors.outline,
      padding: landscape
          ? const EdgeInsets.only(top: 2)
          : const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      Text(
                        'A–B 循环',
                        style: practiceText(17, weight: FontWeight.w700),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        waiting ? '播放到终点，点设为 B' : '已练 ${loop.completedLoops} 遍',
                        style: practiceText(12, color: PracticeColors.subtle),
                      ),
                    ],
                  ),
                ),
              ),
              Semantics(
                label: '循环播放区间',
                child: Switch(
                  key: const Key('practice_loop_switch'),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  value: loop.enabled,
                  activeTrackColor: PracticeColors.lime,
                  activeThumbColor: PracticeColors.paper,
                  onChanged: ready && loop.range != null ? onToggle : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (waveform case final data?) ...[data, const SizedBox(height: 8)],
          Row(children: [point(true), const SizedBox(width: 8), point(false)]),
          SizedBox(height: landscape ? 18 : 10),
          Row(
            children: [
              Expanded(
                flex: 4,
                child: PracticePill(
                  '清除区间',
                  loop.start == null ? null : onClear,
                  color: Colors.transparent,
                  border: landscape
                      ? PracticeColors.outline
                      : Colors.transparent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 7,
                child: PracticePill(
                  '保存为片段',
                  loop.range == null ? null : onSave,
                  key: saveKey ?? Key('${id}_save_loop_segment'),
                  color: landscape
                      ? PracticeColors.violet
                      : const Color(0xff382d65),
                  border: Colors.transparent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
