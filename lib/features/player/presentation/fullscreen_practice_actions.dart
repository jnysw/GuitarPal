import 'package:flutter/material.dart';

import '../../../media/playback/loop_controller.dart';
import '../../segments/presentation/practice_segment_timecode.dart';

class FullscreenPracticeActions extends StatelessWidget {
  const FullscreenPracticeActions({
    required this.loop,
    required this.enabled,
    required this.onSetA,
    required this.onSetB,
    required this.onChangeLoop,
    required this.speed,
    required this.onOpenSpeed,
    super.key,
  });

  static const setAKey = Key('fullscreen_set_loop_a');
  static const setBKey = Key('fullscreen_set_loop_b');
  static const loopKey = Key('fullscreen_toggle_loop');
  static const speedKey = Key('fullscreen_speed_settings');

  final LoopController loop;
  final bool enabled;
  final VoidCallback onSetA;
  final bool Function() onSetB;
  final ValueChanged<bool> onChangeLoop;
  final double speed;
  final VoidCallback? onOpenSpeed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final buttonStyle = TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _markerButton(
          context,
          name: 'A',
          marker: loop.start,
          key: setAKey,
          style: buttonStyle,
          onPressed: enabled ? onSetA : null,
        ),
        _markerButton(
          context,
          name: 'B',
          marker: loop.end,
          key: setBKey,
          style: buttonStyle,
          onPressed: enabled && loop.start != null
              ? () {
                  if (onSetB()) {
                    if (!loop.enabled) onChangeLoop(true);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('B 点必须晚于 A 点')),
                    );
                  }
                }
              : null,
        ),
        IconButton(
          key: loopKey,
          tooltip: loop.enabled ? '暂停 A-B 循环' : '开启 A-B 循环',
          isSelected: loop.enabled,
          color: loop.enabled ? colors.primary : colors.onSurface,
          icon: const Icon(Icons.repeat_rounded),
          selectedIcon: const Icon(Icons.repeat_on_rounded),
          onPressed: enabled && loop.range != null
              ? () => onChangeLoop(!loop.enabled)
              : null,
        ),
        Tooltip(
          message: '调节播放倍速',
          child: TextButton(
            key: speedKey,
            style: buttonStyle,
            onPressed: onOpenSpeed,
            child: Text('${speed.toStringAsFixed(2)}x'),
          ),
        ),
      ],
    );
  }

  Widget _markerButton(
    BuildContext context, {
    required String name,
    required Duration? marker,
    required Key key,
    required ButtonStyle style,
    required VoidCallback? onPressed,
  }) {
    final colors = Theme.of(context).colorScheme;
    final hint = marker == null
        ? '设置 $name 点'
        : '重设 $name 点，当前 ${formatPracticeTimecode(marker)}';
    return Tooltip(
      message: hint,
      child: TextButton(
        key: key,
        style: style.copyWith(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? null
                : marker == null
                ? colors.onSurface
                : colors.primary,
          ),
        ),
        onPressed: onPressed,
        child: Text('设 $name'),
      ),
    );
  }
}

Future<void> showFullscreenPlaybackSpeedSheet({
  required BuildContext context,
  required Listenable player,
  required WidgetBuilder buildControl,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(
              onPressed: () => Navigator.pop(context),
              tooltip: '关闭倍速设置',
              icon: const Icon(Icons.close_rounded),
            ),
          ),
          ListenableBuilder(
            listenable: player,
            builder: (context, _) => buildControl(context),
          ),
        ],
      ),
    ),
  ),
);
