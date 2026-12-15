import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../media/playback/local_video_playback_controller.dart';
import '../../audio_tools/domain/video_analysis_binding.dart';

/// A waveform belongs to its captured time range. Never stretch a partial
/// analysis over the whole video, including when an A/B point lies outside it.
class LoopWaveform extends StatelessWidget {
  const LoopWaveform({
    required this.binding,
    required this.controller,
    super.key,
  });
  final VideoAnalysisBinding binding;
  final LocalVideoPlaybackController controller;
  @override
  Widget build(BuildContext context) {
    final loop = controller.loopController;
    return Semantics(
      label:
          '波形，${songPoint(Duration(milliseconds: binding.startMs))} 到 ${songPoint(Duration(milliseconds: binding.endMs))}',
      hint: '点按波形定位',
      child: PracticeSurface(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        color: const Color(0x660b0917),
        borderColor: const Color(0x55534587),
        child: LayoutBuilder(
          builder: (context, box) {
            Duration time(double x) => Duration(
              milliseconds:
                  binding.startMs +
                  ((x / math.max(1.0, box.maxWidth)).clamp(0.0, 1.0) *
                          binding.durationMs)
                      .round(),
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: controller.isReady
                  ? (details) => controller.seek(time(details.localPosition.dx))
                  : null,
              child: CustomPaint(
                size: Size(box.maxWidth, 51),
                painter: _Peaks(
                  binding,
                  controller.position.inMilliseconds,
                  loop.start?.inMilliseconds,
                  loop.end?.inMilliseconds,
                  loop.enabled,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Peaks extends CustomPainter {
  const _Peaks(this.binding, this.current, this.start, this.end, this.enabled);
  final VideoAnalysisBinding binding;
  final int current;
  final int? start, end;
  final bool enabled;
  @override
  void paint(Canvas canvas, Size size) {
    final data = binding.waveform;
    if (data.isEmpty || size.isEmpty) return;
    final count = math.min(data.length, math.max(1, (size.width / 5).floor()));
    double x(int t) => (t - binding.startMs) * size.width / binding.durationMs;
    final middle = size.height / 2;
    final paint = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final a = start, b = end;
    for (var i = 0; i < count; i++) {
      final left = i * data.length ~/ count,
          right = (i + 1) * data.length ~/ count;
      var peak = 0.0;
      for (var j = left; j < right; j++) {
        peak = math.max(peak, data[j]);
      }
      final px = (i + .5) * size.width / count,
          h = math.max(1.25, peak * (middle - 7));
      final selected = a != null && px >= x(a) && (b == null || px <= x(b));
      paint.color = selected
          ? (enabled ? PracticeColors.lime : PracticeColors.pale)
          : const Color(0xff797196);
      canvas.drawLine(Offset(px, middle - h), Offset(px, middle + h), paint);
    }
    bool contains(int ms) => ms >= binding.startMs && ms <= binding.endMs;
    for (final t in [a, b]) {
      if (t == null || !contains(t)) continue;
      final px = x(t);
      paint
        ..strokeWidth = 2
        ..color = PracticeColors.lime;
      canvas.drawLine(Offset(px, 7), Offset(px, size.height - 7), paint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(px, middle), width: 10, height: 25),
          const Radius.circular(5),
        ),
        paint,
      );
      canvas.drawLine(
        Offset(px, middle - 6),
        Offset(px, middle + 6),
        paint..color = PracticeColors.ink,
      );
    }
    if (contains(current)) {
      canvas.drawLine(
        Offset(x(current), 6),
        Offset(x(current), size.height - 6),
        paint
          ..color = PracticeColors.paper
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_Peaks old) =>
      binding != old.binding ||
      current != old.current ||
      start != old.start ||
      end != old.end ||
      enabled != old.enabled;
}
