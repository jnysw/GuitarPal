import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../audio_tools/domain/stem_mix_settings.dart';

/// Controls actual downloaded stems; transport remains owned by the video.
class VideoStemMixer extends StatelessWidget {
  const VideoStemMixer({
    super.key,
    required this.controls,
    required this.master,
    required this.enabled,
    required this.onMaster,
    required this.onChange,
    required this.onReset,
    this.supportsPan = true,
    this.quick = false,
  });
  final Map<String, StemMixControl> controls;
  final double master;
  final bool enabled, supportsPan, quick;
  final ValueChanged<double> onMaster;
  final void Function(String, StemMixControl) onChange;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) => quick
      ? _quickControls(context)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '播放混音台',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton(
                  onPressed: enabled ? onReset : null,
                  child: const Text('重置音轨'),
                ),
              ],
            ),
            Text('总音量 ${(master * 100).round()}%'),
            Slider(
              key: const Key('video_mix_master'),
              value: master,
              divisions: 100,
              label: '${(master * 100).round()}%',
              onChanged: enabled ? onMaster : null,
            ),
            const Text('静音关闭该轨；独奏仅播放选中的轨道，可同时选择多轨。'),
            for (final entry in controls.entries)
              _track(context, entry.key, entry.value),
          ],
        );

  Widget _quickControls(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final row =
          box.maxWidth >= 385 &&
          MediaQuery.orientationOf(context) == Orientation.landscape;
      final anySolo = controls.values.any((c) => c.solo);
      Widget track(String id, StemMixControl c) {
        final silent = c.muted || anySolo && !c.solo || c.volume == 0;
        final title = Tooltip(
          message: stemDisplayName(id),
          child: Text(
            stemDisplayName(id),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: practiceText(row ? 14 : 16, weight: FontWeight.w700),
          ),
        );
        Widget flag(bool solo) {
          final selected = solo ? c.solo : c.muted;
          final label = solo
              ? (selected ? '独听中' : '独听')
              : (selected ? '已静音' : '静音');
          return Semantics(
            selected: selected,
            child: SizedBox(
              width: row ? 62 : 66,
              child: PracticePill(
                label,
                enabled
                    ? () => onChange(
                        id,
                        solo
                            ? c.copyWith(
                                solo: !c.solo,
                                muted: c.solo ? c.muted : false,
                              )
                            : c.copyWith(
                                muted: !c.muted,
                                solo: c.muted ? c.solo : false,
                              ),
                      )
                    : null,
                key: Key('video_stem_${solo ? 'solo' : 'mute'}_$id'),
                height: 34,
                padding: 4,
                fontSize: 13,
                color: selected
                    ? (solo ? PracticeColors.lime : PracticeColors.pale)
                    : PracticeColors.glass,
                foreground: selected
                    ? PracticeColors.ink
                    : PracticeColors.paper,
              ),
            ),
          );
        }

        final slider = Slider(
          key: Key('video_stem_volume_$id'),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          value: c.volume,
          divisions: 100,
          label: '${(c.volume * 100).round()}%',
          activeColor: silent ? PracticeColors.pale : PracticeColors.lime,
          onChanged: enabled
              ? (v) => onChange(id, c.copyWith(volume: v))
              : null,
        );
        final percent = SizedBox(
          width: 50,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              '${(c.volume * 100).round()}%',
              style: practiceText(
                14,
                color: silent ? PracticeColors.subtle : PracticeColors.lime,
              ),
            ),
          ),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: PracticeSurface(
            radius: row ? 16 : 24,
            padding: EdgeInsets.symmetric(
              horizontal: row ? 11 : 15,
              vertical: row ? 4 : 10,
            ),
            color: row ? const Color(0x661b1f28) : const Color(0xce17142e),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(flex: 1, child: title),
                    if (row) ...[
                      Expanded(flex: 2, child: slider),
                      percent,
                      const SizedBox(width: 10),
                    ],
                    flag(true),
                    const SizedBox(width: 7),
                    flag(false),
                  ],
                ),
                if (!row) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: slider),
                      percent,
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      }

      return Column(
        children: [
          for (final entry in controls.entries) track(entry.key, entry.value),
        ],
      );
    },
  );

  Widget _track(BuildContext context, String id, StemMixControl c) {
    final soloElsewhere = controls.values.any((v) => v.solo) && !c.solo;
    final silent = c.muted || soloElsewhere || c.volume == 0;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Icon(silent ? Icons.volume_off : Icons.multitrack_audio),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    stemDisplayName(id),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text('${(c.volume * 100).round()}%'),
              ],
            ),
            Slider(
              key: Key('video_stem_volume_$id'),
              value: c.volume,
              divisions: 100,
              label: '${(c.volume * 100).round()}%',
              onChanged: enabled
                  ? (v) => onChange(id, c.copyWith(volume: v))
                  : null,
            ),
            Row(
              children: [
                FilterChip(
                  key: Key('video_stem_mute_$id'),
                  label: const Text('静音'),
                  selected: c.muted,
                  onSelected: enabled
                      ? (v) => onChange(id, c.copyWith(muted: v))
                      : null,
                ),
                const SizedBox(width: 8),
                FilterChip(
                  key: Key('video_stem_solo_$id'),
                  label: const Text('独奏'),
                  selected: c.solo,
                  onSelected: enabled
                      ? (v) => onChange(
                          id,
                          c.copyWith(solo: v, muted: v ? false : c.muted),
                        )
                      : null,
                ),
                const SizedBox(width: 8),
                if (silent)
                  const Expanded(child: Text('当前无声', textAlign: TextAlign.end)),
              ],
            ),
            if (supportsPan)
              Row(
                children: [
                  const Text('左'),
                  Expanded(
                    child: Slider(
                      key: Key('video_stem_pan_$id'),
                      min: -1,
                      max: 1,
                      divisions: 100,
                      value: c.pan,
                      label: panLabel(c.pan),
                      onChanged: enabled
                          ? (v) => onChange(id, c.copyWith(pan: v))
                          : null,
                    ),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(panLabel(c.pan), textAlign: TextAlign.end),
                  ),
                  const Text(' 右'),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

String panLabel(double value) => value.abs() < .01
    ? '居中'
    : '${value < 0 ? '左' : '右'} ${(value.abs() * 100).round()}%';
String stemDisplayName(String id) =>
    const {
      'vocals': '人声',
      'drums': '鼓',
      'bass': '贝斯',
      'guitar': '吉他',
      'piano': '钢琴',
      'other': '其他',
      'instrumental': '伴奏',
    }[id] ??
    id;
