import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import 'playback_volume_control.dart';

/// The S01 fader sits above the transport without covering the whole lesson.
class PracticeVolumeButton extends StatefulWidget {
  const PracticeVolumeButton({
    super.key,
    required this.player,
    required this.enabled,
    required this.volume,
    required this.onChanged,
    required this.onChangeEnd,
  });
  final Listenable player;
  final bool Function() enabled;
  final double Function() volume;
  final ValueChanged<double> onChanged, onChangeEnd;

  @override
  State<PracticeVolumeButton> createState() => _PracticeVolumeButtonState();
}

class _PracticeVolumeButtonState extends State<PracticeVolumeButton> {
  double _audible = 1;

  Future<void> _open() {
    final button = context.findRenderObject()! as RenderBox;
    final rect = button.localToGlobal(Offset.zero) & button.size;
    final viewport =
        (Navigator.of(
                  context,
                  rootNavigator: true,
                ).overlay!.context.findRenderObject()!
                as RenderBox)
            .size;
    final fraction = rect.center.dx / viewport.width;
    final bottom = viewport.height - rect.top + 6;
    if (widget.volume() > 0) _audible = widget.volume();
    final control = widget;
    return showDialog<void>(
      context: context,
      useSafeArea: false,
      barrierColor: const Color(0x1607070c),
      barrierLabel: '关闭音量设置',
      builder: (dialog) {
        final media = MediaQuery.of(dialog);
        final insets = media.padding;
        final size = media.size;
        final width = math.max(54.0, media.textScaler.scale(14) * 3.7);
        final height = math.min(205.0, size.height - insets.vertical - 12);
        // Keep the entire hit target reachable after rotation or multi-window resizing.
        return Theme(
          data: PracticeColors.theme(dialog),
          child: Stack(
            children: [
              Positioned(
                width: width,
                height: height,
                left: (fraction * size.width - width / 2).clamp(
                  insets.left + 6,
                  math.max(
                    insets.left + 6,
                    size.width - insets.right - width - 6,
                  ),
                ),
                bottom: bottom.clamp(
                  insets.bottom + 6,
                  math.max(
                    insets.bottom + 6,
                    size.height - insets.top - height - 6,
                  ),
                ),
                child: Material(
                  color: const Color(0xed534d63),
                  elevation: 5,
                  shape: const StadiumBorder(
                    side: BorderSide(color: PracticeColors.outline),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: ListenableBuilder(
                      listenable: control.player,
                      builder: (context, _) => PlaybackVolumeControl(
                        vertical: true,
                        value: control.volume(),
                        enabled: control.enabled(),
                        restoreVolume: _audible,
                        onChanged: (volume) {
                          if (volume > 0) _audible = volume;
                          control.onChanged(volume);
                        },
                        onChangeEnd: control.onChangeEnd,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '调节音量',
    child: PracticePill(
      widget.volume() == 0 ? '静音' : '音量',
      widget.enabled() ? _open : null,
      key: const Key('practice_volume_settings'),
      color: Colors.transparent,
      border: Colors.transparent,
      padding: 3,
    ),
  );
}
