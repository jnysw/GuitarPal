import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../core/platform/practice_audio_analyzer.dart';
import '../../../core/platform/practice_audio_recorder.dart';
import '../../../domain/practice_recording/practice_recording.dart';

/// Owns the microphone file player while the review is open. A stop waits for
/// an in-flight native start before releasing the channel to the next take.
class RecordingReviewPlayer extends ChangeNotifier {
  RecordingReviewPlayer({
    required this.take,
    required this.audio,
    required this.referenceIsPlaying,
  });
  final PracticeRecording take;
  final PracticeAudioRecorder audio;
  final bool Function() referenceIsPlaying;
  Timer? _timer;
  Future<void>? _pending;
  Future<void>? _releasing;
  int _revision = 0;
  bool _loaded = false, _disposed = false;
  bool playing = false;
  bool get busy => _pending != null || _releasing != null;
  String? error;
  int position = 0;
  int get length => take.duration.inMilliseconds;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _poll(int revision) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 180), () async {
      if (_disposed || revision != _revision) return;
      if (referenceIsPlaying()) {
        await stop();
        return;
      }
      try {
        final snapshot = await audio.playbackSnapshot();
        if (_disposed || revision != _revision) return;
        playing = snapshot.isPlaying;
        position = playing
            ? snapshot.position.inMilliseconds.clamp(0, length)
            : 0;
        _notify();
        if (playing) _poll(revision);
      } on Object {
        if (_disposed || revision != _revision) return;
        error = '读取回听进度失败，请重试';
        await stop();
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || _disposed) return;
    final token = ++_revision;
    _timer?.cancel();
    error = null;
    final pending = _pending = Future<void>.sync(action);
    _notify();
    try {
      await pending;
      if (!_disposed && token == _revision && playing) _poll(token);
    } on Object {
      if (!_disposed && token == _revision) {
        error = '这条录音暂时无法播放，请重试';
        playing = false;
        await audio.stopPlayback().catchError((Object _) {});
        _loaded = false;
      }
    } finally {
      _pending = null;
      _notify();
    }
  }

  Future<void> toggle() => _run(() async {
    if (playing) {
      await audio.pausePlayback();
      playing = false;
      final snapshot = await audio.playbackSnapshot();
      position = snapshot.position.inMilliseconds.clamp(0, length);
    } else {
      if (position >= length) position = 0;
      await audio.playRecording(
        take.filePath,
        position: Duration(milliseconds: position),
      );
      _loaded = playing = true;
    }
  });

  Future<void> seek(int target) => _run(() async {
    final ms = target.clamp(0, length);
    if (playing) {
      if (ms == length) {
        await audio.pausePlayback();
        playing = false;
      } else {
        await audio.seekPlayback(Duration(milliseconds: ms));
      }
    }
    position = ms;
  });

  Future<void> stop() {
    if (_disposed) return Future.value();
    return _releasing ??= _release().whenComplete(() {
      _releasing = null;
      _notify();
    });
  }

  Future<void> _release() async {
    ++_revision;
    _timer?.cancel();
    try {
      await _pending;
    } on Object {
      // The active action handles playback errors.
    }
    if (_loaded) await audio.stopPlayback().catchError((Object _) {});
    _loaded = playing = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class RecordingReviewSheet extends StatefulWidget {
  const RecordingReviewSheet({
    super.key,
    required this.player,
    required this.analyzer,
    required this.autoPlay,
  });
  final RecordingReviewPlayer player;
  final PracticeAudioAnalyzer analyzer;
  final bool autoPlay;
  @override
  State<RecordingReviewSheet> createState() => _RecordingReviewSheetState();
}

class _RecordingReviewSheetState extends State<RecordingReviewSheet> {
  List<double> _peaks = const [];
  int? _drag;
  @override
  void initState() {
    super.initState();
    unawaited(_waveform());
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(widget.player.toggle());
        }
      });
    }
  }

  Future<void> _waveform() async {
    try {
      final analysis = await widget.analyzer.analyzeRecording(
        widget.player.take.filePath,
      );
      if (mounted) setState(() => _peaks = analysis.waveform);
    } on Object {
      // Unsupported formats or an unavailable native analyzer keep the seek bar.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player, t = p.take;
    final end = t.referenceEnd;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final at = _drag ?? p.position;
        final enabled = !p.busy && p.length > 0;
        final subtle = practiceText(13, color: PracticeColors.subtle);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.title,
              style: practiceText(20, weight: FontWeight.w700),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Text(
              '${songPoint(t.referenceStart)}${end == null ? "" : " – ${songPoint(end)}"}  ·  ${t.referenceSpeed.toStringAsFixed(2)}×',
              style: subtle,
            ),
            const SizedBox(height: 20),
            PracticeSurface(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              radius: 20,
              child: Column(
                children: [
                  SizedBox(
                    height: 58,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_peaks.isNotEmpty)
                          CustomPaint(
                            key: const Key('review_waveform'),
                            painter: _Envelope(
                              _peaks,
                              at / math.max(p.length, 1),
                            ),
                          ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            padding: EdgeInsets.zero,
                            trackHeight: _peaks.isEmpty ? 4 : 0,
                            thumbShape: _peaks.isEmpty
                                ? const RoundSliderThumbShape(
                                    enabledThumbRadius: 8,
                                  )
                                : SliderComponentShape.noThumb,
                            overlayShape: SliderComponentShape.noOverlay,
                          ),
                          child: Semantics(
                            label: '录音回听进度',
                            child: Slider(
                              key: const Key('review_recording_position'),
                              value: at.toDouble(),
                              max: math.max(p.length.toDouble(), 1.0),
                              semanticFormatterCallback: (v) =>
                                  songTime(Duration(milliseconds: v.round())),
                              onChanged: enabled
                                  ? (v) => setState(() => _drag = v.round())
                                  : null,
                              onChangeEnd: (v) {
                                setState(() => _drag = null);
                                unawaited(p.seek(v.round()));
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            songTime(Duration(milliseconds: at)),
                            style: subtle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(songTime(t.duration), style: subtle),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (p.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(p.error!),
              ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Flexible(
                  child: PracticePill(
                    '−5 秒',
                    enabled ? () => p.seek(at - 5000) : null,
                    key: const Key('review_back_5'),
                  ),
                ),
                const SizedBox(width: 12),
                RoundAction(
                  p.playing ? Icons.pause_rounded : Icons.play_arrow_outlined,
                  p.playing ? '暂停录音' : '播放录音',
                  enabled ? p.toggle : null,
                  key: const Key('review_toggle'),
                  size: 56,
                  iconSize: 32,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: PracticePill(
                    '+5 秒',
                    enabled ? () => p.seek(at + 5000) : null,
                    key: const Key('review_forward_5'),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Envelope extends CustomPainter {
  const _Envelope(this.peaks, this.progress);
  final List<double> peaks;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || peaks.isEmpty) return;
    final bars = math.min(peaks.length, math.max(1, (size.width / 6).floor()));
    final step = size.width / bars;
    final brush = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.min(3.0, step * .6);
    for (int i = 0; i < bars; i++) {
      var level = 0.0;
      for (
        int j = i * peaks.length ~/ bars;
        j < (i + 1) * peaks.length ~/ bars;
        j++
      ) {
        level = math.max(level, peaks[j]);
      }
      final height = math.max(1.6, level.clamp(0, 1) * (size.height - 6) * .5);
      final x = step * (i + .5);
      brush.color = x <= size.width * progress
          ? PracticeColors.lime
          : const Color(0xffa28dff);
      canvas.drawLine(
        Offset(x, size.height * .5 - height),
        Offset(x, size.height * .5 + height),
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_Envelope oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.peaks != peaks;
}
