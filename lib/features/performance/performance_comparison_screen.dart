import 'dart:async';

import 'package:flutter/material.dart';

import 'presentation/stage_glass.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../recordings/practice_recording_providers.dart';
import 'application/performance_comparison_controller.dart';
import 'domain/performance_comparison.dart';
import 'performance_route_observer.dart';
import 'performance_take_providers.dart';

typedef ComparisonIds = ({String sourceId, String firstId, String secondId});

final performanceComparisonProvider = FutureProvider.autoDispose
    .family<PerformanceComparison, ComparisonIds>((ref, ids) async {
      final repository = ref.watch(practiceRecordingRepositoryProvider);
      final first = await repository.getById(ids.firstId);
      final second = await repository.getById(ids.secondId);
      if (first == null ||
          second == null ||
          first.sourceId != ids.sourceId ||
          second.sourceId != ids.sourceId) {
        throw const FormatException('录音已不存在，请返回列表重新选择');
      }
      return PerformanceComparison(
        PerformanceComparisonEntry.fromRecording(first),
        PerformanceComparisonEntry.fromRecording(second),
      );
    });

class PerformanceComparisonRouteScreen extends ConsumerWidget {
  const PerformanceComparisonRouteScreen({super.key, required this.ids});
  final ComparisonIds ids;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(performanceComparisonProvider(ids))
      .when(
        loading: () =>
            const GlassPage(body: Center(child: CircularProgressIndicator())),
        error: (e, _) => GlassPage(
          appBar: AppBar(title: const Text('演奏对比')),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e is FormatException ? e.message : '录音读取失败，请重试'),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(performanceComparisonProvider(ids)),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
        data: (comparison) => PerformanceComparisonScreen(
          key: ObjectKey(comparison),
          comparison: comparison,
        ),
      );
}

class PerformanceComparisonScreen extends ConsumerStatefulWidget {
  const PerformanceComparisonScreen({super.key, required this.comparison});
  final PerformanceComparison comparison;
  @override
  ConsumerState<PerformanceComparisonScreen> createState() =>
      _ComparisonState();
}

class _ComparisonState extends ConsumerState<PerformanceComparisonScreen>
    with WidgetsBindingObserver, RouteAware {
  late final PerformanceComparisonController _controller;
  PageRoute<dynamic>? _route;
  bool _leaving = false, _canPop = false;
  double? _drag;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = PerformanceComparisonController(
      widget.comparison,
      ref.read(practiceAudioRecorderProvider),
      ref.read(performanceAudioProvider),
    );
    unawaited(_controller.initialize());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      performanceRouteObserver.unsubscribe(this);
      _route = route;
      performanceRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() => unawaited(_controller.suspend());
  @override
  void didPopNext() {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _controller.resume();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_route?.isCurrent != false) _controller.resume();
    } else {
      unawaited(_controller.suspend());
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    await _controller.close();
    if (!mounted) return;
    setState(() => _canPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    performanceRouteObserver.unsubscribe(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pair = widget.comparison;
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: GlassPage(
        appBar: AppBar(
          title: const Text('演奏对比'),
          leading: BackButton(onPressed: _leave),
        ),
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final c = _controller;
            final enabled = !c.busy && c.error == null && !_leaving;
            final active = c.active == 0 ? 'A' : 'B';
            final entry = pair.entry(c.active);
            return GlassScroll(
              footer: OutlinedButton(
                onPressed: _leave,
                child: const Text('返回演奏录音'),
              ),
              children: [
                const GlassCopy('听见不同时间的自己', heading: true),
                const SizedBox(height: 6),
                const GlassCopy('切换 A 和 B，按同一首歌的相同位置回听麦克风录音。'),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, box) {
                    final compact =
                        box.maxWidth < 290 ||
                        MediaQuery.textScalerOf(context).scale(14) > 19;
                    final options = [
                      for (var index = 0; index < 2; index++)
                        _option(index, enabled),
                    ];
                    return compact
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              options.first,
                              const SizedBox(height: 8),
                              options.last,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: options.first),
                              const SizedBox(width: 10),
                              Expanded(child: options.last),
                            ],
                          );
                  },
                ),
                const SizedBox(height: 12),
                GlassPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GlassCopy(
                        '$active  ·  ${entry.recording.title}',
                        heading: true,
                      ),
                      const SizedBox(height: 6),
                      GlassCopy(
                        '共同原曲区间 ${_time(pair.startMs)} – ${_time(pair.endMs)}',
                      ),
                      if (c.busy) const LinearProgressIndicator(),
                      if (c.error != null) GlassCopy(c.error!, error: true),
                      const SizedBox(height: 18),
                      Slider(
                        key: const Key('performance_compare_position'),
                        min: pair.startMs.toDouble(),
                        max: pair.endMs.toDouble(),
                        value: (_drag ?? c.sourceMs.toDouble()).clamp(
                          pair.startMs.toDouble(),
                          pair.endMs.toDouble(),
                        ),
                        semanticFormatterCallback: (v) =>
                            '原曲 ${_time(v.round())}',
                        onChanged: enabled
                            ? (v) => setState(() => _drag = v)
                            : null,
                        onChangeEnd: (v) {
                          setState(() => _drag = null);
                          unawaited(c.seek(v.round()));
                        },
                      ),
                      const SizedBox(height: 6),
                      GlassCopy(
                        '原曲 ${_time((_drag ?? c.sourceMs).round())}  ·  ${entry.take.preset.speed.toStringAsFixed(2)}×',
                        center: true,
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: FilledButton.icon(
                          key: const Key('performance_compare_play'),
                          onPressed: enabled ? c.toggle : null,
                          icon: Icon(
                            c.playing ? Icons.pause : Icons.play_arrow,
                          ),
                          label: Text(c.playing ? '暂停对比' : '播放 $active'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassPanel(
                  child: GlassLevel(
                    '回听音量',
                    sliderKey: const Key('performance_compare_volume'),
                    value: c.volume,
                    onChanged: enabled
                        ? (v) => unawaited(c.setVolume(v))
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                if (pair.differentSpeeds)
                  const GlassHint('两次录制的倍速不同，切换后会保留各自的录制速度。'),
                const SizedBox(height: 8),
                const GlassHint('对比沿用录音起点估计和已保存的对齐设置。可在单条录音的回听页微调。不计入练习时长。'),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _option(int index, bool enabled) {
    final selected = index == _controller.active;
    final entry = widget.comparison.entry(index);
    const color = StageGlass.foreground;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: selected ? StageGlass.selected : StageGlass.panel,
        borderRadius: StageGlass.radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('performance_compare_$index'),
          onTap: enabled ? () => _controller.select(index) : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      index == 0 ? 'A' : 'B',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                        fontSize: 24,
                      ),
                    ),
                    const Spacer(),
                    if (selected)
                      const Icon(
                        Icons.graphic_eq_rounded,
                        color: StageGlass.lime,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  entry.recording.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _date(entry.take.createdAt),
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _time(int ms) =>
    '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
String _date(DateTime date) {
  final d = date.toLocal();
  return '${d.year}/${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
