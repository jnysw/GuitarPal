import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../app/practice_design/practice_sheet.dart';
import 'recording_review_sheet.dart';
import '../../../domain/practice_recording/practice_recording.dart';
import '../practice_recording_providers.dart';

/// History shares the recorder with draft review. It owns playback only while
/// its tab is visible and gives up the channel before starting a new take.
class PracticeTakeHistory extends ConsumerStatefulWidget {
  const PracticeTakeHistory({
    super.key,
    required this.sourceId,
    required this.pauseReference,
    required this.referenceIsPlaying,
    required this.wide,
  });
  final String sourceId;
  final Future<void> Function() pauseReference;
  final bool Function() referenceIsPlaying;
  final bool wide;
  @override
  ConsumerState<PracticeTakeHistory> createState() =>
      PracticeTakeHistoryState();
}

class PracticeTakeHistoryState extends ConsumerState<PracticeTakeHistory>
    with WidgetsBindingObserver {
  RecordingReviewPlayer? _player;
  bool _opening = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) unawaited(stop());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(stop());
  }

  Future<void> stop() async {
    _revision++;
    await _player?.stop();
  }

  Future<void> _open(PracticeRecording take, {required bool autoPlay}) async {
    if (_opening || !TickerMode.valuesOf(context).enabled) return;
    _opening = true;
    final token = ++_revision;
    try {
      await widget.pauseReference();
      if (!mounted || token != _revision) return;
      final player = _player = RecordingReviewPlayer(
        take: take,
        audio: ref.read(practiceAudioRecorderProvider),
        referenceIsPlaying: widget.referenceIsPlaying,
      );
      final analyzer = ref.read(practiceAudioAnalyzerProvider);
      try {
        await showPracticeSheet<void>(
          context: context,
          title: '录音回听',
          builder: (_) => RecordingReviewSheet(
            player: player,
            autoPlay: autoPlay,
            analyzer: analyzer,
          ),
        );
      } finally {
        await player.stop();
        _player = null;
        player.dispose();
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('未能打开录音回听，请重试')));
      }
    } finally {
      _opening = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(
      practiceRecordingsForSourceProvider(widget.sourceId),
    );
    return state.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => TextButton(
        onPressed: () => ref.invalidate(
          practiceRecordingsForSourceProvider(widget.sourceId),
        ),
        child: const Text('重新读取历史录音'),
      ),
      data: (items) {
        final takes = items.where(
          (take) => take.kind == PracticeRecordingKind.segmentTake,
        );
        final wide = widget.wide;
        if (takes.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '录音保存后，可以在这里回听。',
              style: practiceText(13, color: PracticeColors.subtle),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final t in takes.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: PracticeSurface(
                  onTap: () => _open(t, autoPlay: false),
                  key: Key('history_review_${t.id}'),
                  color: wide ? Colors.transparent : const Color(0xb317142e),
                  borderColor: wide
                      ? Colors.transparent
                      : PracticeColors.outline,
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? 0 : 14,
                    vertical: wide ? 2 : 11,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: practiceText(16, weight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${songTime(t.duration)} · ${t.referenceSpeed.toStringAsFixed(2)}×',
                              style: practiceText(
                                12,
                                color: PracticeColors.subtle,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filled(
                        key: Key('history_play_${t.id}'),
                        tooltip: '播放录音',
                        onPressed: () => _open(t, autoPlay: true),
                        icon: const Icon(Icons.play_arrow_outlined, size: 28),
                      ),
                    ],
                  ),
                ),
              ),
            if (takes.length > 5)
              Text(
                '此处显示最近 5 条，曲目详情可查看全部录音。',
                style: practiceText(12, color: PracticeColors.subtle),
              ),
          ],
        );
      },
    );
  }
}
