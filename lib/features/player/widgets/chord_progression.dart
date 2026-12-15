import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../audio_tools/domain/video_chord_playback.dart';

/// Equal-width cards let a player read very short chord changes. The waveform
/// below the cards retains the proportional timeline for precise selection.
class ChordProgression extends StatefulWidget {
  const ChordProgression({
    required this.playback,
    required this.positionMs,
    required this.enabled,
    required this.onSeek,
    super.key,
  });
  final VideoChordPlayback playback;
  final int positionMs;
  final bool enabled;
  final ValueChanged<int> onSeek;
  @override
  State<ChordProgression> createState() => _ChordProgressionState();
}

class _ChordProgressionState extends State<ChordProgression> {
  final _scroll = ScrollController(keepScrollOffset: false);
  int _count = 5;
  bool _follow = true;
  int? _lastIndex;
  double _tile = 0;
  bool _queued = false;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _schedule({bool immediate = false}) {
    if (!_follow || _queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || !_follow || !_scroll.hasClients || _lastIndex == null) {
        return;
      }
      final p = _scroll.position;
      final target = ((_lastIndex! + .5) * _tile - p.viewportDimension / 2)
          .clamp(0.0, p.maxScrollExtent);
      if (immediate || (_scroll.offset - target).abs() > p.viewportDimension) {
        _scroll.jumpTo(target);
      } else if ((_scroll.offset - target).abs() > .5) {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 145),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.playback;
    final index = data.currentIndex(widget.positionMs);
    if (index != _lastIndex) {
      _lastIndex = index;
      _schedule();
    }
    final key = data.result.keyEstimate.trim();
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final controls = Row(
      children: [
        Expanded(child: Text('跟随播放', style: practiceText(14))),
        Switch(
          key: const Key('chord_cards_follow'),
          value: _follow,
          onChanged: (value) {
            setState(() => _follow = value);
            _schedule(immediate: true);
          },
        ),
      ],
    );
    final zoom = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final plus in [false, true]) ...[
          if (plus) const SizedBox(width: 6),
          PracticePill(
            plus ? '放大' : '缩小',
            plus
                ? _count <= 3
                      ? null
                      : () => setState(() => _count--)
                : _count >= 7
                ? null
                : () => setState(() => _count++),
            key: Key(plus ? 'chord_cards_larger' : 'chord_cards_smaller'),
            padding: 12,
            height: 34,
            fontSize: 13,
          ),
        ],
      ],
    );
    return PracticeSurface(
      key: const Key('chord_progression'),
      color: wide ? Colors.transparent : const Color(0xbb17142e),
      borderColor: wide ? Colors.transparent : PracticeColors.outline,
      padding: wide
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(13, 14, 13, 10),
      child: LayoutBuilder(
        builder: (context, box) {
          final extent = box.maxWidth / _count;
          if (extent != _tile) {
            _tile = extent;
            _schedule(immediate: true);
          }
          return Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      wide && key.isNotEmpty ? key : '和弦进行',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: practiceText(
                        wide ? 16 : 19,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (wide)
                    zoom
                  else
                    Flexible(
                      child: Text(
                        key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: practiceText(14, color: PracticeColors.subtle),
                      ),
                    ),
                ],
              ),
              SizedBox(height: wide ? 7 : 18),
              SizedBox(
                height: wide ? 70 : 105,
                child: NotificationListener<ScrollStartNotification>(
                  onNotification: (notice) {
                    if (notice.dragDetails != null && _follow) {
                      setState(() => _follow = false);
                    }
                    return false;
                  },
                  child: ListView.builder(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    primary: false,
                    itemExtent: extent,
                    itemCount: data.result.segments.length,
                    itemBuilder: (context, i) {
                      final chord = data.result.segments[i];
                      final ms = data.sourceStart(chord);
                      final current = i == index;
                      final valid =
                          ms >= data.binding.startMs && ms < data.binding.endMs;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: PracticeSurface(
                          key: ValueKey('chord_card_$i'),
                          selected: current,
                          color: current
                              ? const Color(0xff3e2e80)
                              : const Color(0xc6101017),
                          borderColor: current
                              ? PracticeColors.lime
                              : PracticeColors.outline,
                          radius: wide ? 13 : 18,
                          onTap: valid && widget.enabled
                              ? () => widget.onSeek(ms)
                              : null,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  chord.displayLabel,
                                  style: practiceText(
                                    22,
                                    color: current
                                        ? PracticeColors.lime
                                        : PracticeColors.paper,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (!wide) ...[
                                const SizedBox(height: 9),
                                Center(
                                  child: Container(
                                    height: 3,
                                    width: 20,
                                    decoration: BoxDecoration(
                                      color: current
                                          ? PracticeColors.lime
                                          : PracticeColors.outline,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 7),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  songTime(Duration(milliseconds: ms)),
                                  style: practiceText(
                                    12,
                                    color: PracticeColors.subtle,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (!wide) const Divider(height: 28),
              Row(
                children: [
                  Expanded(child: controls),
                  if (!wide) zoom,
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
