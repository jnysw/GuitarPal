import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/practice_design/studio.dart';
import '../../../domain/practice_recording/practice_recording.dart';

/// Presentation only. The practice player's recording workflow owns permission,
/// capture, native teardown and durable drafts for both ways of recording.
class PlanCaptureView extends StatelessWidget {
  const PlanCaptureView({
    required this.title,
    required this.countdown,
    required this.isRecording,
    required this.paused,
    required this.elapsed,
    required this.levels,
    required this.onTogglePause,
    required this.message,
    required this.onSettings,
    required this.onBegin,
    required this.onStop,
    required this.onCancel,
    required this.draft,
    required this.previous,
    required this.onResume,
    required this.onDiscardPrevious,
    required this.onRetry,
    required this.isPlaying,
    required this.playPosition,
    required this.onPlay,
    required this.onSeek,
    required this.onTitle,
    required this.onNote,
    required this.onSave,
    required this.onDiscard,
    super.key,
  });

  final String title;
  final String? message;
  final int? countdown;
  final bool isRecording, paused, isPlaying;
  final Duration elapsed, playPosition;
  final List<double> levels;
  final PracticeRecording? draft, previous;
  final VoidCallback? onTogglePause,
      onSettings,
      onBegin,
      onStop,
      onCancel,
      onResume,
      onDiscardPrevious,
      onRetry,
      onSave,
      onDiscard;
  final VoidCallback onPlay;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<String> onTitle, onNote;

  @override
  Widget build(BuildContext context) {
    final take = draft;
    final pending = previous;
    return PracticePage(
      scene: PracticeScene.plans,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (take != null) ...[
            StudioAction(
              onSave == null ? '正在保存…' : '保存为计划成果',
              onSave,
              key: const Key('outcome_save'),
            ),
            const SizedBox(height: 10),
            StudioAction(
              '丢弃并重录',
              onDiscard,
              secondary: true,
              key: const Key('outcome_retake'),
            ),
          ] else if (countdown != null)
            StudioAction('取消倒计时', onCancel, secondary: true)
          else if (isRecording) ...[
            StudioAction(
              '结束录音',
              onStop,
              key: const Key('outcome_stop'),
              icon: Icons.stop_circle_rounded,
              arrow: false,
            ),
            if (onTogglePause != null) ...[
              const SizedBox(height: 10),
              StudioAction(
                paused ? '继续录音' : '暂停录音',
                onTogglePause,
                secondary: true,
                key: const Key('outcome_pause'),
              ),
            ],
          ] else if (onRetry != null)
            StudioAction('读取草稿失败，点击重试', onRetry)
          else if (pending != null) ...[
            StudioAction('继续回听草稿', onResume, key: const Key('outcome_resume')),
            const SizedBox(height: 10),
            StudioAction('丢弃草稿', onDiscardPrevious, secondary: true),
          ] else
            StudioAction(
              onBegin == null ? '正在准备…' : '开始录音',
              onBegin,
              icon: Icons.mic_rounded,
              key: const Key('outcome_start'),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(take == null ? '录制计划成果' : '保存成果录音'),
          const SizedBox(height: 22),
          StudioTitle(
            title,
            subtitle: take == null ? '单独录下这次演奏，不播放原曲。' : '回听后留下这次练习的感受。',
          ),
          const SizedBox(height: 18),
          if (take != null)
            _review(take)
          else if (pending != null)
            StudioCard(
              child: StudioTitle(
                '还有一份草稿',
                subtitle: '${pending.title} · ${songTime(pending.duration)}',
              ),
            )
          else
            StudioCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 32),
              child: Column(
                children: [
                  CircleAvatar(
                    backgroundColor: const Color(0x2d8971fa),
                    radius: 44,
                    child: Icon(
                      paused ? Icons.pause_rounded : Icons.mic_rounded,
                      color: isRecording && !paused
                          ? const Color(0xffff8391)
                          : Studio.lime,
                      size: 48,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    countdown != null
                        ? '准备开始'
                        : paused && isRecording
                        ? '已暂停'
                        : isRecording
                        ? '正在录音'
                        : '准备好了吗？',
                    style: practiceText(16, color: Studio.quiet),
                  ),
                  const SizedBox(height: 12),
                  FittedBox(
                    child: Text(
                      countdown == null ? songTime(elapsed) : '$countdown',
                      key: const Key('outcome_timer'),
                      style: practiceText(44, weight: FontWeight.w700).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 84,
                    width: double.infinity,
                    child: CustomPaint(painter: _Signal(levels)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isRecording ? '点击结束后可以试听、重录或保留草稿。' : '开始后会有 3 秒准备时间。',
                    style: practiceText(13, color: Studio.quiet),
                  ),
                ],
              ),
            ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: StudioCard(
                child: Text(
                  message!,
                  style: practiceText(14, color: Studio.danger),
                ),
              ),
            ),
          if (onSettings != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: StudioAction('打开系统设置', onSettings, secondary: true),
            ),
        ],
      ),
    );
  }

  Widget _review(PracticeRecording take) {
    final length = take.duration.inMilliseconds.toDouble();
    return StudioCard(
      key: ValueKey('outcome_preview_${take.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RoundAction(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                isPlaying ? '暂停回听' : '回听录音',
                onPlay,
                key: const Key('outcome_play'),
              ),
              Expanded(
                child: Slider(
                  min: 0,
                  max: length,
                  value: playPosition.inMilliseconds.toDouble().clamp(
                    0,
                    length,
                  ),
                  onChanged: (value) =>
                      onSeek(Duration(milliseconds: value.round())),
                ),
              ),
            ],
          ),
          Text(
            '${songTime(playPosition)} / ${songTime(take.duration)}',
            textAlign: TextAlign.right,
            style: practiceText(13, color: Studio.quiet),
          ),
          const SizedBox(height: 20),
          const StudioTitle('录音名称'),
          const SizedBox(height: 10),
          TextFormField(
            key: const Key('outcome_name'),
            initialValue: take.title,
            onChanged: onTitle,
            maxLength: 120,
            style: practiceText(16),
            enabled: onSave != null,
            decoration: const InputDecoration(
              fillColor: Color(0x66070610),
              hintText: '为这次演奏命名',
            ),
          ),
          const SizedBox(height: 12),
          const StudioTitle('练习感受（选填）'),
          const SizedBox(height: 10),
          TextFormField(
            key: const Key('outcome_note'),
            initialValue: take.note,
            onChanged: onNote,
            minLines: 3,
            maxLines: 5,
            maxLength: 1000,
            style: practiceText(15),
            enabled: onSave != null,
            decoration: const InputDecoration(
              fillColor: Color(0x66070610),
              hintText: '今天哪里弹得更顺了？',
            ),
          ),
        ],
      ),
    );
  }
}

class _Signal extends CustomPainter {
  const _Signal(this.samples);
  final List<double> samples;
  @override
  void paint(Canvas canvas, Size size) {
    final dx = size.width / 48;
    final paint = Paint()
      ..strokeWidth = math.max(1, dx * .55)
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 48; i++) {
      final index = i - (48 - samples.length);
      final amplitude = index < 0
          ? 0.0
          : math.sqrt(samples[index].clamp(0.0, 1.0));
      paint.color = index < 0 ? Studio.edge : Studio.lime;
      final length = math.max(.5, amplitude * size.height * .45);
      final center = Offset((i + .5) * dx, size.height * .5);
      canvas.drawLine(
        center.translate(0, -length),
        center.translate(0, length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Signal old) => old.samples != samples;
}
