import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../media/playback/local_video_playback_controller.dart';
import '../../audio_tools/domain/video_chord_playback.dart';
import '../../chords/chord_providers.dart';
import '../../chords/data/chord_preferences.dart';
import 'guitar_chord_diagram.dart';

Future<void> saveChordPreferences(
  BuildContext context,
  WidgetRef ref,
  ChordPreferences value,
) async {
  final ok = await ref.read(chordPreferencesProvider.notifier).save(value);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('指法设置保存失败，本次显示仍有效'),
        action: SnackBarAction(
          label: '重试',
          onPressed: () => saveChordPreferences(
            context,
            ref,
            ref.read(chordPreferencesProvider).asData!.value,
          ),
        ),
      ),
    );
  }
}

class ChordPracticeSheet extends ConsumerWidget {
  const ChordPracticeSheet({
    super.key,
    required this.playback,
    required this.controller,
    this.onClose,
  });
  final VideoChordPlayback playback;
  final LocalVideoPlaybackController controller;
  final VoidCallback? onClose;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chordPreferencesProvider);
    final prefs = state.asData?.value ?? ChordPreferences();
    final inline = onClose != null;
    final settings = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (state.hasError)
          TextButton(
            onPressed: () => ref.invalidate(chordPreferencesProvider),
            child: const Text('指法设置读取失败，重试'),
          ),
        for (final left in [false, true]) ...[
          if (left && !inline) const Divider(height: 1),
          SwitchListTile(
            key: Key(left ? 'chord_left_handed' : 'chord_show_diagrams'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            visualDensity: const VisualDensity(vertical: -2),
            title: Text(
              left ? '左手镜像' : '显示指法图',
              style: practiceText(inline ? 14 : 16),
            ),
            value: left ? prefs.leftHanded : prefs.showDiagrams,
            onChanged: state.hasValue
                ? (v) => saveChordPreferences(
                    context,
                    ref,
                    left
                        ? prefs.copyWith(leftHanded: v)
                        : prefs.copyWith(showDiagrams: v),
                  )
                : null,
          ),
        ],
      ],
    );
    final license = TextButton(
      onPressed: () async {
        final license = await rootBundle.loadString(
          'third_party/chords-db/LICENSE',
        );
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('指法库来源与许可'),
            content: SingleChildScrollView(
              child: Text(
                'chords-db · David Rubert\n固定版本 df06fa7b425cf5fd29485ff6591236b3557e3fac\n\n$license',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      },
      child: const Text('数据来源与 MIT 许可'),
    );
    final content = PracticeSurface(
      color: const Color(0xff19182c),
      radius: 26,
      padding: EdgeInsets.fromLTRB(inline ? 14 : 20, 6, inline ? 14 : 20, 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '指法设置',
                  style: practiceText(20, weight: FontWeight.w700),
                ),
              ),
              RoundAction(
                Icons.close_rounded,
                '关闭指法设置',
                onClose ?? () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final split = inline && box.maxWidth >= 360;
                return ListView(
                  primary: false,
                  padding: EdgeInsets.zero,
                  children: [
                    if (!split) settings,
                    AnimatedBuilder(
                      animation: controller,
                      builder: (context, _) {
                        final current = playback.current(
                          controller.position.inMilliseconds,
                        );
                        return ChordVoicingCard(
                          rawLabel: current?.rawLabel,
                          displayLabel: current?.displayLabel ?? '—',
                          beside: split ? settings : null,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '按标准定弦 E A D G B e 推荐指法。切换后自动记住常用按法，左手镜像仅翻转指法图。',
                      style: TextStyle(
                        fontSize: 12,
                        color: PracticeColors.subtle,
                      ),
                    ),
                    Align(alignment: Alignment.centerLeft, child: license),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
    return Theme(
      data: PracticeColors.theme(context),
      child: inline
          ? content
          : FractionallySizedBox(
              heightFactor: .85,
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: content,
                  ),
                ),
              ),
            ),
    );
  }
}

class ChordVoicingCard extends ConsumerWidget {
  const ChordVoicingCard({
    super.key,
    required this.rawLabel,
    required this.displayLabel,
    this.compact = false,
    this.thumbnail = false,
    this.previewColor,
    this.beside,
  });
  final String? rawLabel;
  final String displayLabel;
  final bool compact, thumbnail;
  final Color? previewColor;
  final Widget? beside;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chordPreferencesProvider);
    final prefs = state.asData?.value ?? ChordPreferences();
    final library = ref.watch(guitarChordLibraryProvider);
    if (thumbnail) {
      return SizedBox(
        width: compact ? 48 : 70,
        height: compact ? 57 : 83,
        child: library.when(
          loading: () => const Center(
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          error: (_, _) => IconButton(
            tooltip: '重试载入指法库',
            onPressed: () => ref.invalidate(guitarChordLibraryProvider),
            icon: const Icon(Icons.refresh),
          ),
          data: (data) {
            if (rawLabel == null || rawLabel == 'N' || rawLabel == 'X') {
              return const SizedBox.shrink();
            }
            final values = data.lookup(rawLabel!);
            if (values.isEmpty) {
              return Tooltip(
                message: '$displayLabel · 暂未收录精确指法',
                child: const Center(
                  child: Text('暂无指法', style: TextStyle(fontSize: 11)),
                ),
              );
            }
            final preferred = prefs.preferred[values.first.chordKey];
            final selected =
                values.where((v) => v.id == preferred).firstOrNull ??
                values.first;
            return Semantics(
              label: displayLabel,
              child: GuitarChordDiagram(
                voicing: selected,
                leftHanded: prefs.leftHanded,
                preview: previewColor != null,
                dotColor: previewColor,
                size: compact ? const Size(48, 57) : const Size(70, 83),
              ),
            );
          },
        ),
      );
    }
    final rendering = library.when(
      loading: () => const Text('正在载入离线指法…'),
      error: (_, _) => Row(
        children: [
          const Expanded(child: Text('指法库载入失败')),
          TextButton(
            onPressed: () => ref.invalidate(guitarChordLibraryProvider),
            child: const Text('重试'),
          ),
        ],
      ),
      data: (data) {
        if (rawLabel == null || rawLabel == 'N' || rawLabel == 'X') {
          return Text(
            rawLabel == 'N'
                ? '无和弦，不显示指法'
                : rawLabel == 'X'
                ? '未知和弦，不推荐指法'
                : '当前位置没有和弦',
          );
        }
        final values = data.lookup(rawLabel!);
        if (values.isEmpty) return Text('$displayLabel · 暂未收录精确指法');
        final key = values.first.chordKey;
        final saved = prefs.preferred[key];
        final found = values.indexWhere((v) => v.id == saved);
        final index = found < 0 ? 0 : found;
        final selected = values[index];
        Future<void> choose(int target) => saveChordPreferences(
          context,
          ref,
          prefs.copyWith(
            preferred: {...prefs.preferred, key: values[target].id},
          ),
        );
        final number = Text(
          '${index + 1} / ${values.length}',
          key: const Key('chord_voicing_index'),
        );
        final inline = beside != null;
        final diagram = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '推荐指法 · $displayLabel',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: GuitarChordDiagram(
                voicing: selected,
                leftHanded: prefs.leftHanded,
                dotColor: PracticeColors.lime,
                size: inline ? const Size(116, 137) : const Size(136, 160),
              ),
            ),
            if (inline) number,
            if (!inline && selected.description.isNotEmpty)
              Text(
                selected.description,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        );
        final page = Row(
          children: [
            for (final forward in [false, true]) ...[
              if (forward) ...[
                if (!inline)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: number,
                  )
                else
                  const SizedBox(width: 8),
              ],
              Expanded(
                child: PracticePill(
                  forward ? '下一个' : '上一个',
                  state.hasValue && values.length > 1
                      ? () =>
                            choose((index + (forward ? 1 : -1)) % values.length)
                      : null,
                  key: Key(
                    forward ? 'chord_next_voicing' : 'chord_previous_voicing',
                  ),
                  height: 38,
                  padding: 8,
                ),
              ),
            ],
          ],
        );
        void restore() => saveChordPreferences(
          context,
          ref,
          prefs.copyWith(preferred: {...prefs.preferred}..remove(key)),
        );
        final favorites = Row(
          children: [
            Expanded(
              child: PracticePill(
                '恢复推荐',
                state.hasValue && found >= 0 ? restore : null,
                key: found >= 0 ? const Key('chord_favorite_voicing') : null,
                height: 34,
                padding: 4,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PracticePill(
                found == index ? '已设为常用' : '设为常用',
                state.hasValue && found < 0 ? () => choose(index) : null,
                key: found < 0 ? const Key('chord_favorite_voicing') : null,
                height: 34,
                padding: 4,
                fontSize: 13,
                color: found >= 0
                    ? PracticeColors.violet
                    : PracticeColors.glass,
              ),
            ),
          ],
        );
        if (inline) {
          return Row(
            children: [
              Expanded(
                child: PracticeSurface(
                  color: const Color(0xff281a70),
                  padding: const EdgeInsets.all(6),
                  child: diagram,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    beside!,
                    favorites,
                    const SizedBox(height: 12),
                    page,
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            diagram,
            const SizedBox(height: 10),
            page,
            const SizedBox(height: 14),
            favorites,
          ],
        );
      },
    );
    if (beside != null &&
        (library.asData?.value.lookup(rawLabel ?? '').isEmpty ?? true)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [beside!, rendering],
      );
    }
    return rendering;
  }
}
