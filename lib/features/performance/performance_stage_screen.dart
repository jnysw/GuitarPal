import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'presentation/stage_glass.dart';
import 'presentation/stage_spotlight.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../recordings/practice_recording_providers.dart';
import 'application/performance_capture_controller.dart';
import 'performance_take_providers.dart';
import 'performance_dialog.dart';

import '../audio_tools/algorithm_providers.dart';
import '../audio_tools/domain/algorithm_task.dart';
import '../audio_tools/domain/legacy_algorithm_models.dart';
import '../audio_tools/domain/video_analysis_binding.dart';
import '../audio_tools/domain/video_chord_playback.dart';
import '../plans/practice_plan_providers.dart';
import '../player/widgets/scrolling_chord_lane.dart';
import '../segments/presentation/practice_segment_timecode.dart';
import 'application/performance_source_resolver.dart';
import 'application/performance_stage_controller.dart';
import 'performance_resolver_providers.dart';
import 'performance_route_observer.dart';

class PerformanceStageRouteScreen extends ConsumerWidget {
  const PerformanceStageRouteScreen({super.key, required this.sourceId});
  final String sourceId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kDebugMode || !Platform.isAndroid) {
      return const GlassPage(
        body: Center(child: Text('演奏舞台当前在 Android 测试版开放')),
      );
    }
    return ref
        .watch(performanceBackingProvider(sourceId))
        .when(
          loading: () =>
              const GlassPage(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => GlassPage(
            appBar: AppBar(title: const Text('演奏空间')),
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(e is FormatException ? e.message : '无法读取伴奏，请返回准备页'),
            ),
          ),
          data: (backing) =>
              PerformanceStageScreen(key: ObjectKey(backing), backing: backing),
        );
  }
}

class PerformanceStageScreen extends ConsumerStatefulWidget {
  const PerformanceStageScreen({super.key, required this.backing});
  final PerformanceBacking backing;
  @override
  ConsumerState<PerformanceStageScreen> createState() =>
      _PerformanceStageScreenState();
}

class _PerformanceStageScreenState extends ConsumerState<PerformanceStageScreen>
    with WidgetsBindingObserver, RouteAware {
  late final PerformanceStageController _stage;
  late final PerformanceCaptureController _capture;
  bool _allowPop = false, _leaving = false, _motion = true, _showChords = true;
  bool _opening = false, _trial = false;
  String? _reviewAfterTrial;
  double? _drag;
  VideoChordPlayback? _chords;
  List<AlgorithmTaskRecord>? _tasks;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final b = widget.backing;
    _stage = PerformanceStageController(
      platform: ref.read(algorithmMixPlatformProvider),
      store: ref.read(algorithmStemStoreProvider),
      candidate: b.candidate,
      preset: b.preset,
      recorder: ref
          .read(practiceSessionServiceProvider)
          .trackPlayback(sourceId: b.source.id),
      verify: ref.read(performanceSourceResolverProvider).verify,
    );
    _capture = PerformanceCaptureController(
      _stage,
      ref.read(practiceAudioRecorderProvider),
      ref.read(performanceAudioProvider),
      ref.read(performanceTakeServiceProvider),
    )..addListener(_captureChanged);
    unawaited(_capture.restore());
    unawaited(_stage.initialize());
  }

  void _captureChanged() {
    if (!mounted) return;
    if (_capture.recording && _capture.draft?.trial == true) {
      _reviewAfterTrial = _capture.draft?.id;
    }
    setState(() {});
    final draft = _capture.draft;
    if (_capture.active || draft == null || _reviewAfterTrial != draft.id) {
      return;
    }
    _reviewAfterTrial = null;
    if (_capture.error != null ||
        !const {'trial', 'stopped'}.contains(draft.reason)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !_leaving &&
          !_opening &&
          _capture.draft?.id == draft.id &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_reviewDraft());
      }
    });
  }

  Future<void> _suspend() async {
    await _capture.interrupt();
    await _stage.suspend();
  }

  Future<void> _reviewDraft() async {
    final draft = _capture.draft;
    if (draft == null) return;
    await _visit('/performance/review', {'takeId': draft.id});
  }

  Future<void> _history() =>
      _visit('/performance/takes', {'sourceId': widget.backing.source.id});

  Future<void> _visit(String path, Map<String, String> args) async {
    if (_capture.active || _leaving || _opening) return;
    setState(() => _opening = true);
    try {
      await _stage.suspend();
      if (!mounted || _leaving) return;
      await context.push(Uri(path: path, queryParameters: args).toString());
    } finally {
      if (mounted && !_leaving) {
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          _stage.resume();
          _capture.resume();
        }
        await _capture.refreshDraft();
        if (mounted) setState(() => _opening = false);
      }
    }
  }

  Future<void> _record(bool trial) async {
    if (_leaving || _opening || _capture.active || _capture.draft != null) {
      return;
    }
    setState(() => _opening = true);
    try {
      if (_stage.playing) await _stage.pause();
      if (!mounted || _leaving) return;
      final selection = await showPerformanceDialog<bool>(
        context: context,
        builder: (c) => Dialog.fullscreen(
          child: GlassPage(
            appBar: AppBar(
              title: Text(trial ? '麦克风试录' : '录制前准备'),
              leading: BackButton(onPressed: () => Navigator.pop(c)),
            ),
            body: GlassScroll(
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: () => Navigator.pop(c, trial),
                    child: const Text('开始'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('返回舞台'),
                  ),
                ],
              ),
              children: [
                const GlassCopy('建议戴上耳机'),
                const SizedBox(height: 14),
                GlassRow(
                  widget.backing.source.title,
                  detail: trial
                      ? '只录麦克风，不播放伴奏'
                      : '从 ${formatPracticeTimecode(Duration(milliseconds: widget.backing.candidate.binding.startMs))} 开始   ·   ${widget.backing.preset.speed.toStringAsFixed(2)}×',
                  large: true,
                ),
                const SizedBox(height: 12),
                GlassPanel(
                  child: Column(
                    children: [
                      GlassCopy(
                        trial ? '先试录 3 秒' : '先检查，再录一遍',
                        heading: true,
                        center: true,
                      ),
                      const SizedBox(height: 8),
                      GlassCopy(
                        trial ? '倒计时后开始，试录结束后可回听检查音量。' : '耳机可减少伴奏串入麦克风。',
                        center: true,
                      ),
                    ],
                  ),
                ),
                if (!trial) ...[
                  const SizedBox(height: 12),
                  GlassRow(
                    '麦克风试录 3 秒',
                    detail: '仅录麦克风，不播放伴奏',
                    onTap: () => Navigator.pop(c, true),
                  ),
                ],
                const SizedBox(height: 12),
                GlassRow(
                  trial ? '试录不会计入练习' : '正式录制如何开始',
                  detail: trial ? '试录仅供检查，听完可丢弃。' : '点下方开始，倒数 3 秒后从所选伴奏区间开头录制。',
                ),
                const SizedBox(height: 12),
                const GlassRow('中断会结束当前录音', detail: '切到后台或切换音频设备时会保留已录内容。'),
              ],
            ),
          ),
        ),
      );
      if (selection == null || !mounted || _leaving) return;
      _trial = selection;
      await _capture.begin(trial: selection);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  PageRoute<dynamic>? _route;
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
  void didPushNext() {
    unawaited(_suspend());
  }

  @override
  void didPopNext() {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _stage.resume();
      _capture.resume();
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    if (_capture.active) await _capture.stop();
    if (_capture.draft != null && mounted) {
      final yes = await showPerformanceDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('还有未保存的录音'),
          content: const Text('退出后保留录音草稿。下次可从演奏录音继续回听、保存或丢弃。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('留在舞台'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('保留草稿退出'),
            ),
          ],
        ),
      );
      if (yes != true) {
        if (mounted) setState(() => _leaving = false);
        return;
      }
    }
    try {
      await _stage.leave();
    } on Object {
      if (!mounted) return;
      final leave = await showPerformanceDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('演奏记录暂未保存'),
          content: const Text('可以返回重试；直接退出会保留此前保存的检查点。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('返回重试'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('直接退出'),
            ),
          ],
        ),
      );
      if (leave != true) {
        if (mounted) setState(() => _leaving = false);
        return;
      }
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _settings() async => showGlassSheet<void>(
    context,
    (sheet) => StatefulBuilder(
      builder: (context, refresh) => AnimatedBuilder(
        animation: _stage,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const GlassCopy('舞台设置', heading: true),
            const SizedBox(height: 14),
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('伴奏音量   ${(_stage.master * 100).round()}%'),
                  Slider(
                    key: const Key('stage_master'),
                    value: _stage.master,
                    onChanged: _stage.busy
                        ? null
                        : (v) => unawaited(_stage.setMaster(v)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            GlassPanel(
              selected: _showChords,
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                title: const Text('和弦提示'),
                subtitle: const Text('随伴奏滚动'),
                value: _showChords,
                onChanged: (v) {
                  setState(() => _showChords = v);
                  refresh(() {});
                },
              ),
            ),
            const SizedBox(height: 10),
            GlassPanel(
              selected: _motion,
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                title: const Text('舞台动效'),
                subtitle: const Text('音响随伴奏电平变化，系统减弱动画时保持静止'),
                value: _motion,
                onChanged: (v) {
                  setState(() => _motion = v);
                  refresh(() {});
                },
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(sheet),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    ),
  );

  void _readChords(List<AlgorithmTaskRecord> tasks) {
    if (identical(tasks, _tasks)) return;
    _tasks = tasks;
    _chords = null;
    final c = widget.backing.candidate;
    for (final task in tasks) {
      if (task.operation != AlgorithmOperation.chords ||
          task.state != AlgorithmTaskState.completed ||
          task.linkedSourceId != widget.backing.source.id ||
          task.resultJson == null ||
          task.mediaBindingJson == null) {
        continue;
      }
      try {
        final binding = VideoAnalysisBinding.fromJson(
          algorithmObject(jsonDecode(task.mediaBindingJson!)),
        );
        if (binding.endMs <= c.binding.startMs ||
            binding.startMs >= c.binding.endMs) {
          continue;
        }
        if (binding.sourceId != c.binding.sourceId ||
            binding.sourceDurationMs != c.binding.sourceDurationMs ||
            binding.path != c.binding.path ||
            binding.sourceBytes != c.binding.sourceBytes ||
            binding.modifiedMs != c.binding.modifiedMs) {
          continue;
        }
        final result = LegacyChordResult.fromJson(
          algorithmObject(jsonDecode(task.resultJson!)),
        );
        final zero = binding.manualChordZeroMs ?? binding.startMs;
        if (binding.manualChordZeroMs != null &&
            zero + result.duration.inMilliseconds > binding.endMs + 20) {
          continue;
        }
        _chords = VideoChordPlayback(result, binding);
        break;
      } on Object {
        continue;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _stage.resume();
      _capture.resume();
    } else if (!(state == AppLifecycleState.inactive &&
        _capture.phase == PerformanceCapturePhase.checking)) {
      // The system permission sheet may temporarily mark this page inactive.
      // A real background/hidden transition still cancels the pending start.
      unawaited(_suspend());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    performanceRouteObserver.unsubscribe(this);
    _capture.removeListener(_captureChanged);
    _capture.dispose();
    _stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _readChords(ref.watch(algorithmTasksProvider).asData?.value ?? const []);
    final locked = _capture.active || _leaving || _opening;
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: GlassPage(
        appBar: AppBar(
          title: Text(_capture.active && _trial ? '麦克风试录' : '演奏空间'),
          leading: BackButton(onPressed: _leaving ? null : _leave),
          actions: [
            IconButton(
              tooltip: '演奏录音',
              icon: const Icon(Icons.headphones_outlined),
              onPressed: locked ? null : _history,
            ),
            IconButton(
              tooltip: '舞台设置',
              onPressed: locked ? null : _settings,
              icon: const Icon(Icons.tune_rounded),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: AnimatedBuilder(
          animation: _stage,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) {
              final compact =
                  box.maxHeight < 570 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              final motion =
                  _motion &&
                  !MediaQuery.disableAnimationsOf(context) &&
                  _stage.playing;
              final c = widget.backing.candidate;
              final from = c.binding.startMs;
              final position = from + (_drag?.round() ?? _stage.positionMs);
              final chords = _chords;
              final showChords = _showChords && chords != null;
              final enabled = !_stage.busy && !locked;
              final trial = _trial && _capture.active;
              final status = switch (_capture.phase) {
                PerformanceCapturePhase.idle =>
                  _capture.draft == null ? _status(_stage.phase) : '有一条录音待处理',
                PerformanceCapturePhase.checking => '正在检查麦克风与空间…',
                PerformanceCapturePhase.countdown =>
                  '${_capture.countdown} · 准备好上台',
                PerformanceCapturePhase.recording =>
                  trial
                      ? '试录中 · ${_capture.elapsedMs ~/ 1000} / 3 秒'
                      : '正在录音 · ${_capture.elapsedMs ~/ 1000} 秒',
                PerformanceCapturePhase.finalizing => '正在保留录音…',
              };
              final speakerHint = trial
                  ? '音响跟随伴奏 · 麦克风试录不播放伴奏'
                  : !_motion || MediaQuery.disableAnimationsOf(context)
                  ? '音响跟随伴奏 · 动效已关闭'
                  : _stage.systemMuted || _stage.master == 0
                  ? '音响跟随伴奏 · 伴奏或系统音量已静音'
                  : _stage.meterUnavailable
                  ? '伴奏电平暂未收到，音响保持静止'
                  : '音响跟随伴奏电平，不跟随麦克风录音';
              final split = box.maxWidth >= 640 && box.maxHeight <= 520;
              final stageHeight = (box.maxHeight - (showChords ? 449 : 352))
                  .clamp(
                    compact ? 150.0 : 190.0,
                    math.min(344.0, math.max(190.0, box.maxWidth * .84)),
                  );
              final info = <Widget>[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.backing.source.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${widget.backing.preset.speed.toStringAsFixed(2)}×',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: StageGlass.lime),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                GlassCopy(
                  '${c.wholeSong ? '整曲' : '片段'} · ${formatPracticeTimecode(Duration(milliseconds: from))} – ${formatPracticeTimecode(Duration(milliseconds: c.binding.endMs))}',
                ),
              ];
              final lane = showChords
                  ? GlassPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: ScrollingChordLane(
                        playback: chords,
                        positionMs: position,
                        playing: _stage.playing,
                        compact: true,
                        pills: split && box.maxHeight < 292,
                        onSeek: (ms) => unawaited(_stage.seek(ms - from)),
                        enabled:
                            enabled &&
                            position >= chords.binding.startMs &&
                            position < chords.binding.endMs,
                      ),
                    )
                  : null;
              final band = _StageBand(
                stage: _stage,
                motion: motion,
                compact: compact,
              );

              final message = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: _capture.active,
                    child: Text(
                      status,
                      key: Key(
                        _capture.active
                            ? 'stage_capture_status'
                            : 'stage_status',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _capture.recording
                            ? const Color(0xffffa0aa)
                            : StageGlass.foreground,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    speakerHint,
                    key: const Key('stage_speaker_source'),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: StageGlass.muted),
                    textAlign: TextAlign.center,
                  ),
                  if (_stage.error != null)
                    GlassCopy(_stage.error!, error: true),
                  if (_stage.statisticsError != null)
                    TextButton(
                      onPressed: _stage.retryStatistics,
                      child: Text(_stage.statisticsError!),
                    ),
                  if (_stage.busy) const LinearProgressIndicator(),
                  if (_capture.error != null)
                    GlassCopy(_capture.error!, error: true),
                  if (_capture.permanentlyDenied)
                    TextButton(
                      onPressed: () => ref
                          .read(practiceAudioRecorderProvider)
                          .openAppSettings(),
                      child: const Text('打开麦克风设置'),
                    ),
                ],
              );
              final seek = Slider(
                key: const Key('stage_position'),
                padding: split
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 12)
                    : null,
                value: (_drag ?? _stage.positionMs.toDouble()).clamp(
                  0,
                  _stage.durationMs.toDouble(),
                ),
                max: _stage.durationMs.toDouble(),
                onChanged: enabled ? (v) => setState(() => _drag = v) : null,
                onChangeEnd: enabled
                    ? (v) {
                        setState(() => _drag = null);
                        unawaited(_stage.seek(v.round()));
                      }
                    : null,
              );
              final now = GlassCopy(
                formatPracticeTimecode(Duration(milliseconds: position)),
              );
              final end = GlassCopy(
                formatPracticeTimecode(Duration(milliseconds: c.binding.endMs)),
              );
              final controls = GlassPanel(
                padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    message,
                    const SizedBox(height: 6),
                    seek,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: now),
                        const SizedBox(width: 8),
                        Flexible(child: end),
                      ],
                    ),
                  ],
                ),
              );
              if (split) {
                final halfHeight = math.max(0.0, box.maxHeight - 12);
                final stageSize = (halfHeight - 114).clamp(120.0, 320.0);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          key: const PageStorageKey('landscape_stage'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ...info,
                              SizedBox(height: stageSize, child: band),
                              GlassPanel(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 10,
                                ),
                                child: message,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const PageStorageKey('landscape_transport'),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: halfHeight),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ?lane,
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 5,
                                  ),
                                  child: GlassPanel(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: FittedBox(
                                            alignment: Alignment.centerLeft,
                                            fit: BoxFit.scaleDown,
                                            child: now,
                                          ),
                                        ),
                                        Expanded(flex: 3, child: seek),
                                        Expanded(
                                          child: FittedBox(
                                            alignment: Alignment.centerRight,
                                            fit: BoxFit.scaleDown,
                                            child: end,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                _actions(enabled),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return GlassScroll(
                footer: _actions(enabled),
                children: [
                  ...info,
                  if (lane != null) ...[const SizedBox(height: 10), lane],
                  const SizedBox(height: 10),
                  SizedBox(height: stageHeight.toDouble(), child: band),
                  const SizedBox(height: 8),
                  controls,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _actions(bool enabled) {
    if (_capture.active) {
      if (_capture.recording) {
        return FilledButton.icon(
          key: const Key('stage_capture_stop'),
          onPressed: _capture.stop,
          icon: const Icon(Icons.stop_rounded),
          label: Text(_trial ? '结束试录并回听' : '结束录音'),
        );
      }
      return OutlinedButton(
        onPressed: _capture.phase == PerformanceCapturePhase.finalizing
            ? null
            : _capture.stop,
        child: Text(
          _capture.phase == PerformanceCapturePhase.finalizing
              ? '正在保留录音…'
              : '取消准备',
        ),
      );
    }
    final canRecord = enabled && !_capture.loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_capture.draft != null)
          OutlinedButton(
            key: const Key('stage_capture_review'),
            onPressed: enabled ? _reviewDraft : null,
            child: const Text('回听未保存录音'),
          )
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('stage_capture_trial'),
                  onPressed: canRecord ? () => _record(true) : null,
                  child: const Text('麦克风试录'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  key: const Key('stage_capture_start'),
                  onPressed: canRecord ? () => _record(false) : null,
                  child: const Text('录一遍'),
                ),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: StageGlass.ink,
                foregroundColor: StageGlass.foreground,
                disabledBackgroundColor: StageGlass.panel,
              ),
              tooltip: '从头演奏',
              onPressed: enabled ? () => unawaited(_stage.seek(0)) : null,
              icon: const Icon(Icons.replay_rounded),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                key: const Key('stage_play'),
                icon: Icon(
                  _stage.playing
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_fill_rounded,
                  size: 23,
                ),
                onPressed: enabled ? () => unawaited(_stage.toggle()) : null,
                label: Text(
                  _stage.playing
                      ? '暂停演奏'
                      : _stage.phase == PerformanceStagePhase.paused
                      ? '继续演奏'
                      : '开始演奏',
                ),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: StageGlass.ink,
                foregroundColor: StageGlass.foreground,
                disabledBackgroundColor: StageGlass.panel,
              ),
              tooltip: '结束本次演奏',
              onPressed: _leaving ? null : _leave,
              icon: const Icon(Icons.stop_outlined, size: 30),
            ),
          ],
        ),
      ],
    );
  }
}

class _StageBand extends StatelessWidget {
  const _StageBand({
    required this.stage,
    required this.motion,
    required this.compact,
  });
  final PerformanceStageController stage;
  final bool motion, compact;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final w = bounds.maxWidth;
      final h = bounds.maxHeight;
      final small = compact || w < 300 || h < 202;
      return Stack(
        fit: StackFit.expand,
        children: [
          const StageSpotlight(),
          Positioned.fill(
            top: h * .09,
            bottom: h * .11,
            left: w * .19,
            right: w * .19,
            child: RepaintBoundary(
              child: PerformanceCharacterSlot(
                phase: stage.phase,
                compact: small,
              ),
            ),
          ),
          for (final left in [true, false])
            Positioned(
              left: left ? w * .03 : null,
              right: left ? null : w * .03,
              width: w * .145,
              height: h * .56,
              bottom: h * .11,
              child: FittedBox(
                alignment: Alignment.bottomCenter,
                fit: BoxFit.contain,
                child: RepaintBoundary(
                  child: StageSpeaker(
                    key: Key(
                      left ? 'stage_left_speaker' : 'stage_right_speaker',
                    ),
                    level: motion
                        ? (left ? stage.leftMotion : stage.rightMotion)
                        : 0,
                    peak: left ? stage.leftPeak : stage.rightPeak,
                    enabled: motion,
                    label: left ? '左音响' : '右音响',
                    compact: small,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

String _status(PerformanceStagePhase phase) => switch (phase) {
  PerformanceStagePhase.preparing => '正在准备舞台…',
  PerformanceStagePhase.ready => '伴奏就绪，轮到你上台了',
  PerformanceStagePhase.playing => '这一刻，舞台属于你',
  PerformanceStagePhase.paused => '已暂停，准备好后继续',
  PerformanceStagePhase.finished => '这场演奏结束了，谢谢你的投入',
  PerformanceStagePhase.error => '先调整一下，准备好再来',
};

class PerformanceCharacterSlot extends StatelessWidget {
  const PerformanceCharacterSlot({
    super.key,
    required this.phase,
    this.compact = false,
  });
  final PerformanceStagePhase phase;
  final bool compact;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '抱琴的黑脸琵鹭，${_status(phase)}',
    image: true,
    child: const Image(
      image: AssetImage('assets/practice/stage-player.png'),
      excludeFromSemantics: true,
      fit: BoxFit.contain,
    ),
  );
}

class StageSpeaker extends StatefulWidget {
  const StageSpeaker({
    super.key,
    required this.level,
    required this.peak,
    required this.enabled,
    required this.label,
    this.compact = false,
  });
  final double level, peak;
  final bool enabled, compact;
  final String label;
  @override
  State<StageSpeaker> createState() => _StageSpeakerState();
}

class _StageSpeakerState extends State<StageSpeaker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _vibration;
  @override
  void initState() {
    super.initState();
    _vibration = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _update();
  }

  void _update() {
    if (widget.enabled && widget.level > 0) {
      if (!_vibration.isAnimating) _vibration.repeat();
    } else {
      _vibration.stop();
      _vibration.value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant StageSpeaker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void dispose() {
    _vibration.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final v = widget.enabled ? widget.level.clamp(0.0, 1.0) : 0.0;
    return Semantics(
      label: '${widget.label}，${v > 0 ? '跟随伴奏' : '静止'}',
      child: AnimatedBuilder(
        animation: _vibration,
        builder: (context, _) {
          // A slow visual carrier simulates a moving cone; amplitude comes only from real PCM energy.
          final wave = v > 0 ? math.sin(_vibration.value * 2 * math.pi) : 0.0;
          final diameter = widget.compact ? 35.0 : 46.0;
          return Container(
            width: diameter + 12,
            height: diameter * 2.52,
            padding: const EdgeInsets.fromLTRB(5, 8, 5, 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(diameter),
              gradient: const LinearGradient(
                colors: [
                  Color(0xffd9d9d6),
                  Color(0xfffffffa),
                  Color(0xffeeeae4),
                ],
                stops: [0, .42, 1],
              ),
              border: Border.all(color: const Color(0xdeffffff)),
              boxShadow: [
                const BoxShadow(
                  color: Color(0x501a123d),
                  offset: Offset(0, 3),
                  blurRadius: 7,
                ),
                if (v > 0)
                  BoxShadow(
                    color: StageGlass.lime.withValues(alpha: v * .7),
                    blurRadius: 10 + v * 18,
                  ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: diameter * .4,
                  height: diameter * .4,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Color(0xff6e6d72),
                        Color(0xff222227),
                        Color(0xff060608),
                      ],
                      stops: [0, .4, 1],
                    ),
                  ),
                ),
                SizedBox(
                  width: diameter * .5,
                  height: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      key: ValueKey('${widget.label}_meter'),
                      value: v,
                      backgroundColor: const Color(0x423b3944),
                      color: widget.peak >= .99 && widget.enabled
                          ? colors.error
                          : StageGlass.selected,
                    ),
                  ),
                ),
                Transform.translate(
                  offset: Offset(0, wave * v * 1.45),
                  child: Transform.scale(
                    key: ValueKey('${widget.label}_cone'),
                    scale: 1 + wave * v * .13,
                    child: Container(
                      width: diameter,
                      height: diameter,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Color(0xff282731),
                            Color(0xff08090b),
                            Color(0xff404047),
                            Color(0xff18181f),
                            Color(0xff404048),
                            Color(0xff17171a),
                          ],
                          stops: [0, .52, .56, .71, .85, 1],
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width: diameter * .41,
                          height: diameter * .41,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: StageGlass.lime,
                            boxShadow: [
                              if (v > 0)
                                BoxShadow(
                                  color: StageGlass.lime.withValues(
                                    alpha: v * .8,
                                  ),
                                  blurRadius: 5 + v * 6,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
