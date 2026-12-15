import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/practice_segment/practice_segment.dart';
import '../../../media/playback/local_video_playback_controller.dart';
import '../../../app/practice_design/practice_design.dart';
import 'practice_segment_panel.dart';
import 'practice_transport_bar.dart';
import '../../recordings/presentation/practice_recording_panel.dart';
import 'practice_volume_button.dart';
import '../presentation/fullscreen_practice_actions.dart';
import 'precise_playback_speed_control.dart';
import 'video_analysis_activity.dart';
import 'chord_track_provider.dart';
import 'loop_waveform.dart';
import '../../audio_tools/domain/legacy_algorithm_models.dart';

/// One transport and persistent in-page tools; switching tools never replaces a player.
class PracticeWorkspace extends StatefulWidget {
  const PracticeWorkspace({
    super.key,
    required this.controller,
    required this.segments,
    required this.selectedSection,
    required this.onSelectSection,
    required this.onSaveSegment,
    required this.onActivateSegment,
    required this.onEditSegment,
    required this.onDeleteSegment,
    this.analysisPanel,
    this.analysisActivity,
    this.onOpenAnalysisActivity,
    this.recordingPanel,
    this.chordStrip,
    this.tracks = const [],
    this.recordingActive = false,
    this.keyboardVisible = false,
    this.showTransport = true,
    this.onPlaySegment,
  });
  final LocalVideoPlaybackController controller;
  final AsyncValue<List<PracticeSegment>> segments;
  final int selectedSection;
  final ValueChanged<int> onSelectSection;
  final Widget? recordingPanel, analysisPanel, chordStrip;
  final List<ChordTrack> tracks;
  final ValueListenable<VideoAnalysisActivity?>? analysisActivity;
  final VoidCallback? onOpenAnalysisActivity;
  final bool recordingActive, keyboardVisible, showTransport;
  final VoidCallback onSaveSegment;
  final ValueChanged<PracticeSegment>? onPlaySegment;
  final ValueChanged<PracticeSegment> onActivateSegment,
      onEditSegment,
      onDeleteSegment;

  @override
  State<PracticeWorkspace> createState() => _PracticeWorkspaceState();
}

class _PracticeWorkspaceState extends State<PracticeWorkspace> {
  // Keep each panel's position in its own mounted ScrollPosition. Avoid sharing
  // PageStorage identifiers with ExpansionTiles inside analysis and recording.
  final _scrollControllers = List.generate(
    4,
    (_) => ScrollController(keepScrollOffset: false),
  );
  @override
  void dispose() {
    for (final controller in _scrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final sections = [
      0,
      if (widget.analysisPanel != null) 1,
      if (widget.recordingPanel != null) 2,
      3,
    ];
    final index = sections.contains(widget.selectedSection)
        ? widget.selectedSection
        : 0;
    final labels = const ['循环', '音频', '录音', '片段'];
    Widget scroll(int i, String key, Widget child) => SingleChildScrollView(
      key: ValueKey(key),
      controller: _scrollControllers[i],
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: child,
    );
    final layout = LayoutBuilder(
      builder: (context, box) {
        final showTransport =
            widget.showTransport &&
            box.maxHeight >= 170 &&
            !(box.maxHeight < 240 && widget.keyboardVisible);
        final compact = box.maxHeight < 330;
        final waves = widget.tracks
            .map((track) => track.playback.binding)
            .where((b) => b.waveform.isNotEmpty);
        final range = c.loopController.range;
        final waveform =
            waves
                .where(
                  (b) =>
                      range != null &&
                      b.startMs <= range.start.inMilliseconds &&
                      b.endMs >= range.end.inMilliseconds,
                )
                .firstOrNull ??
            waves
                .where(
                  (b) =>
                      c.position.inMilliseconds >= b.startMs &&
                      c.position.inMilliseconds <= b.endMs,
                )
                .firstOrNull;
        final showChords =
            widget.chordStrip != null &&
            !widget.keyboardVisible &&
            box.maxHeight >= 328;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showChords)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: widget.chordStrip,
              ),
            if (box.maxHeight >= 100)
              PracticeTabs(
                labels: [for (final i in sections) labels[i]],
                keys: [for (final i in sections) Key('practice_section_$i')],
                index: sections.indexOf(index),
                accent: !widget.showTransport,
                disabled: {
                  if (widget.recordingActive)
                    for (final (position, i) in sections.indexed)
                      if (i != 2) position,
                },
                onSelected: (position) =>
                    widget.onSelectSection(sections[position]),
              ),
            if (widget.analysisPanel != null &&
                !widget.keyboardVisible &&
                box.maxHeight >= 236 &&
                widget.analysisActivity != null)
              ValueListenableBuilder<VideoAnalysisActivity?>(
                valueListenable: widget.analysisActivity!,
                builder: (context, current, _) {
                  if (current == null ||
                      (current.stage ==
                              VideoAnalysisActivityStage.resultAvailable &&
                          current.operation == AlgorithmOperation.chords &&
                          widget.tracks.any(
                            (t) => t.task.id == current.taskId,
                          ))) {
                    return const SizedBox.shrink();
                  }
                  return Semantics(
                    liveRegion: true,
                    child: SizedBox(
                      height: 36,
                      child: TextButton(
                        key: const Key('practice_audio_activity'),
                        onPressed: widget.recordingActive
                            ? null
                            : widget.onOpenAnalysisActivity ??
                                  () => widget.onSelectSection(1),
                        child: Row(
                          children: [
                            const Icon(Icons.graphic_eq_rounded, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                current.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (!widget.recordingActive)
                              const Icon(Icons.chevron_right_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            Expanded(
              child: IndexedStack(
                key: const ValueKey('persistent_practice_panels'),
                index: index,
                sizing: StackFit.expand,
                children: [
                  scroll(
                    0,
                    'practice_loop_scroll',
                    PracticeLoopPanel(
                      loop: c.loopController,
                      ready: c.isReady && c.duration > Duration.zero,
                      onSetA: c.setLoopStart,
                      onSetB: c.setLoopEnd,
                      onToggle: c.setLoopEnabled,
                      onClear: c.clearLoop,
                      onSave: widget.onSaveSegment,
                      waveform:
                          waveform != null &&
                              widget.showTransport &&
                              box.maxHeight >= 396
                          ? LoopWaveform(binding: waveform, controller: c)
                          : null,
                      landscape: !widget.showTransport,
                    ),
                  ),
                  scroll(
                    1,
                    'practice_audio_scroll',
                    widget.analysisPanel ?? const SizedBox.shrink(),
                  ),
                  TickerMode(
                    enabled: index == 2,
                    child:
                        widget.recordingPanel is PracticeRecordingPanel &&
                            (widget.recordingPanel! as PracticeRecordingPanel)
                                .studio
                        ? Padding(
                            padding: const EdgeInsets.only(top: 9, bottom: 5),
                            child: widget.recordingPanel,
                          )
                        : scroll(
                            2,
                            'practice_recording_scroll',
                            widget.recordingPanel ?? const SizedBox.shrink(),
                          ),
                  ),
                  scroll(
                    3,
                    'practice_segments_scroll',
                    PracticeSegmentPanel(
                      loop: c.loopController,
                      duration: c.duration,
                      playing: c.isPlaying,
                      onPause: c.pause,
                      segments: widget.segments,
                      onSave: widget.onSaveSegment,
                      onActivate: widget.onActivateSegment,
                      onPlay: widget.onPlaySegment,
                      onEdit: widget.onEditSegment,
                      onDelete: widget.onDeleteSegment,
                      landscape: !widget.showTransport,
                    ),
                  ),
                ],
              ),
            ),
            if (showTransport) ...[
              const SizedBox(height: 6),
              PracticeTransport(
                controller: c,
                segments: widget.segments.asData?.value ?? const [],
                compact: compact,
                onActivateSegment: widget.onActivateSegment,
              ),
            ],
          ],
        );
      },
    );
    return layout;
  }
}

class PracticeTransport extends StatelessWidget {
  const PracticeTransport({
    super.key,
    this.landscape = false,
    this.inline = false,
    this.compact = false,
    required this.controller,
    required this.segments,
    required this.onActivateSegment,
  });
  final bool landscape, inline, compact;
  final LocalVideoPlaybackController controller;
  final List<PracticeSegment> segments;
  final ValueChanged<PracticeSegment> onActivateSegment;
  @override
  Widget build(BuildContext context) {
    final ready = controller.isReady && controller.duration > Duration.zero;
    return PracticeTransportBar(
      id: 'local_video',
      ready: ready,
      loopController: controller.loopController,
      position: controller.position,
      duration: controller.duration,
      segments: segments,
      onActivateSegment: onActivateSegment,
      onPlayPause: !ready
          ? null
          : (controller.isPlaying ? controller.pause : controller.play),
      isPlaying: controller.isPlaying,
      speed: controller.speed,
      playerError: controller.playerError,
      seek: controller.seek,
      previewPosition: controller.previewPosition,
      extraAction: PracticeVolumeButton(
        player: controller,
        enabled: () =>
            controller.isReady && controller.duration > Duration.zero,
        volume: () => controller.volume,
        onChanged: controller.previewVolume,
        onChangeEnd: (v) => unawaited(controller.setVolume(v)),
      ),
      onSpeed: () => showPracticeSpeedSheet(
        context: context,
        player: controller,
        buildControl: (_) => PrecisePlaybackSpeedControl(
          value: controller.speed,
          enabled: controller.isReady,
          onChanged: (_) {},
          onChangeEnd: (v) => unawaited(controller.setSpeed(v)),
        ),
      ),
      compact: compact,
      inline: inline,
      landscape: landscape,
    );
  }
}
