import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'presentation/stage_glass.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/practice_source/practice_source.dart';
import '../library/practice_source_providers.dart';
import '../audio_tools/algorithm_providers.dart';
import '../audio_tools/domain/stem_mix_settings.dart';
import '../audio_tools/domain/video_stem_choice.dart';
import '../player/widgets/video_stem_mixer.dart';
import '../player/widgets/precise_playback_speed_control.dart';
import '../segments/presentation/practice_segment_timecode.dart';
import 'application/performance_preview.dart';
import 'domain/backing_preset.dart';
import 'performance_providers.dart';
import 'performance_resolver_providers.dart';

class PerformancePrepareRouteScreen extends ConsumerWidget {
  const PerformancePrepareRouteScreen({super.key, required this.sourceId});
  final String sourceId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(practiceSourceByIdProvider(sourceId));
    return source.when(
      loading: () =>
          const GlassPage(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => const _Unavailable('无法读取歌曲，请返回后重试'),
      data: (source) {
        if (source == null) return const _Unavailable('歌曲已不存在');
        if (!kDebugMode || !Platform.isAndroid) {
          return const _Unavailable('演奏伴奏准备当前在 Android 测试版开放');
        }
        if (source.platform != SourcePlatform.local ||
            source.kind != SourceKind.video ||
            source.canonicalUri?.scheme != 'file') {
          return const _Unavailable('请从已导入的本地视频准备演奏伴奏');
        }
        return PerformancePrepareScreen(source: source);
      },
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => GlassPage(
    appBar: AppBar(title: const Text('演奏空间')),
    body: Center(
      child: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
    ),
  );
}

class PerformancePrepareScreen extends ConsumerStatefulWidget {
  const PerformancePrepareScreen({super.key, required this.source});
  final PracticeSource source;
  @override
  ConsumerState<PerformancePrepareScreen> createState() =>
      _PerformancePrepareScreenState();
}

class _PerformancePrepareScreenState
    extends ConsumerState<PerformancePrepareScreen>
    with WidgetsBindingObserver {
  late final PerformancePreview _preview;
  List<PerformanceCandidate> _candidates = [];
  PerformanceCandidate? _candidate;
  BackingPreset? _preset;
  Map<String, StemCacheStatus> _cache = {};
  bool _loading = true,
      _changing = false,
      _saving = false,
      _guitar = false,
      _vocals = false;
  int _inspection = 0;
  String? _error, _notice;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _preview = PerformancePreview(
      ref.read(algorithmMixPlatformProvider),
      ref.read(algorithmStemStoreProvider),
      verify: _verify,
    );
    unawaited(_load());
  }

  Future<void> _verify(PerformanceCandidate candidate) async {
    final source = await ref
        .read(practiceSourceRepositoryProvider)
        .getById(widget.source.id);
    final task = await ref
        .read(algorithmTaskRepositoryProvider)
        .get(candidate.task.id);
    if (source == null ||
        task == null ||
        task.resultJson != candidate.task.resultJson ||
        source.canonicalUri?.scheme != 'file') {
      throw const FormatException('歌曲或分轨记录已变化，请返回重新选择');
    }
    final latest = PerformanceCandidate.fromTask(
      source,
      await File(source.canonicalUri!.toFilePath()).stat(),
      task,
    );
    if (latest == null ||
        latest.manifestHash != candidate.manifestHash ||
        latest.binding.inputSha256 != candidate.binding.inputSha256) {
      throw const FormatException('视频文件或分轨区间已变化，请重新选择有效结果');
    }
  }

  String _text(Object e) =>
      e is FormatException ? e.message : '操作失败，请重试；已下载文件保留';
  Future<void> _load() async {
    try {
      final tasks = await ref
          .read(algorithmTaskRepositoryProvider)
          .watchAll()
          .first;
      final stat = await File(widget.source.canonicalUri!.toFilePath()).stat();
      final values = [
        for (final task in tasks)
          ?PerformanceCandidate.fromTask(widget.source, stat, task),
      ];
      BackingPreset? saved;
      try {
        saved = await ref
            .read(backingPresetStoreProvider)
            .load(widget.source.id);
      } on Object {
        _notice = '上次伴奏方案读取失败，可重新设置并保存';
      }
      if (!mounted) return;
      _candidates = values;
      _candidate =
          values.where((c) => saved?.matches(c) == true).firstOrNull ??
          values.firstOrNull;
      if (_candidate != null) {
        if (saved != null && saved.matches(_candidate!)) {
          try {
            saved.validateAgainst(_candidate!);
            _preset = saved;
          } on Object {
            _notice = '上次选轨已不可用，请重新选择';
          }
        }
        _preset ??= _default(_candidate!);
        _flags();
      }
    } on Object catch (e) {
      _error = _text(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    await _inspect();
  }

  BackingPreset _default(PerformanceCandidate c) {
    final hasGuitar = c.result.stems.any(
      (s) => s.origin == 'model' && s.id == 'guitar',
    );
    Set<String> ids;
    try {
      ids = performanceBackingTracks(c.result, omitGuitar: hasGuitar);
    } on FormatException {
      ids = c.result.mixStems.isEmpty
          ? {c.result.stems.first.id}
          : c.result.mixStems.map((s) => s.id).toSet();
    }
    return BackingPreset.forCandidate(c, ids);
  }

  void _flags() {
    final model = _candidate!.result.stems
        .where((s) => s.origin == 'model')
        .map((s) => s.id)
        .toSet();
    final modelOnly = _preset!.controls.keys.every(model.contains);
    _guitar =
        modelOnly &&
        model.contains('guitar') &&
        !_preset!.controls.containsKey('guitar');
    _vocals =
        modelOnly &&
        model.contains('vocals') &&
        !_preset!.controls.containsKey('vocals');
  }

  Future<void> _inspect() async {
    final c = _candidate;
    if (c == null) return;
    final token = ++_inspection;
    try {
      final states = await ref
          .read(algorithmStemStoreProvider)
          .inspect(c.task.id, c.result.stems);
      if (mounted && token == _inspection) setState(() => _cache = states);
    } on Object {
      if (mounted && token == _inspection) {
        setState(() => _notice = '下载状态暂时无法读取，准备时会再次校验');
      }
    }
  }

  Future<void> _select(PerformanceCandidate c, {BackingPreset? preset}) async {
    if (_changing || _saving || _preview.busy) return;
    setState(() => _changing = true);
    ++_inspection;
    await _preview.invalidate();
    if (!mounted) return;
    setState(() {
      _candidate = c;
      _preset = preset ?? _default(c);
      _cache = {};
      _notice = null;
      _error = null;
      _flags();
      _changing = false;
    });
    await _inspect();
  }

  Future<void> _togglePreset({bool? guitar, bool? vocals}) async {
    try {
      final ids = performanceBackingTracks(
        _candidate!.result,
        omitGuitar: guitar ?? _guitar,
        omitVocals: vocals ?? _vocals,
      );
      final controls = {
        for (final id in ids)
          id: _preset!.controls[id] ?? const StemMixControl(),
      };
      await _select(_candidate!, preset: _preset!.copyWith(controls: controls));
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_text(e))));
      }
    }
  }

  Future<void> _chooseRange(PerformanceCandidate current) async {
    var draft = current;
    final result = await showGlassSheet<PerformanceCandidate>(
      context,
      (sheet) => StatefulBuilder(
        builder: (context, refresh) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const GlassCopy('选择伴奏区间', heading: true),
            const SizedBox(height: 12),
            for (final item in _candidates) ...[
              GlassRow(
                _range(item),
                detail: '${_clock(item)} · ${_date(item.task.createdAt)}',
                selected: draft.task.id == item.task.id,
                onTap: () => refresh(() => draft = item),
              ),
              const SizedBox(height: 10),
            ],
            const GlassCopy('这里只列出已分轨的区间。新片段可以在练习台的音频工具中分轨。'),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.pop(sheet, draft),
              child: const Text('确认区间'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(sheet),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null || result.task.id == current.task.id) return;
    await _select(result);
  }

  Future<void> _chooseTracks(
    PerformanceCandidate c,
    BackingPreset preset,
  ) async {
    final existing = preset.controls.keys.toSet();
    var selected = {...existing};
    final ids = await showGlassSheet<Set<String>>(
      context,
      (sheet) => StatefulBuilder(
        builder: (context, refresh) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const GlassCopy('选择伴奏声部', heading: true),
            const SizedBox(height: 8),
            const GlassCopy('勾选要保留的声部，至少留一个。关闭声部不会删除已下载的文件。'),
            const SizedBox(height: 12),
            for (final stem in c.result.stems) ...[
              GlassRow(
                stem.displayName,
                key: Key('performance_track_${stem.id}'),
                detail: [
                  selected.contains(stem.id) ? '保留' : '关闭',
                  if (stem.origin == 'derived') '合成声部',
                  if (_cache[stem.id]?.complete == true)
                    '已下载'
                  else if ((_cache[stem.id]?.receivedBytes ?? 0) > 0)
                    '可续传'
                  else
                    '未下载',
                ].join(' · '),
                selected: selected.contains(stem.id),
                trailing: Icon(
                  selected.contains(stem.id)
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                ),
                onTap: () => refresh(
                  () => selected = toggleVideoStem(c.result, selected, stem.id),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (c.result.stems.any((stem) => stem.origin == 'derived'))
              const GlassCopy('合成伴奏已包含多个声部。选中时会自动取消重复的音轨。'),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('performance_tracks_confirm'),
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(sheet, selected),
              child: Text('完成选择 · ${selected.length} 轨'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        ids == null ||
        ids.isEmpty ||
        ids.length == existing.length && ids.containsAll(existing)) {
      return;
    }
    await _select(
      c,
      preset: preset.copyWith(
        controls: {
          for (final id in ids)
            id: preset.controls[id] ?? const StemMixControl(),
        },
      ),
    );
  }

  Future<void> _mix() async {
    await showGlassSheet<void>(
      context,
      (sheet) => StatefulBuilder(
        builder: (context, refresh) {
          final p = _preset!;
          void change(BackingPreset next) {
            if (!mounted || !_preview.ready || _saving) return;
            _configure(next);
            refresh(() {});
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const GlassCopy('伴奏与倍速', heading: true),
              const SizedBox(height: 12),
              PrecisePlaybackSpeedControl(
                value: p.speed,
                enabled: true,
                onChanged: (_) {},
                onChangeEnd: (v) => change(p.copyWith(speed: v)),
              ),
              const SizedBox(height: 12),
              VideoStemMixer(
                controls: p.controls,
                master: p.master,
                enabled: true,
                onMaster: (v) => change(p.copyWith(master: v)),
                onChange: (id, control) =>
                    change(p.copyWith(controls: {...p.controls, id: control})),
                onReset: () => change(
                  p.copyWith(
                    controls: {
                      for (final id in p.controls.keys)
                        id: const StemMixControl(),
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(sheet),
                child: const Text('完成'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _configure(BackingPreset value) {
    setState(() => _preset = value);
    unawaited(_preview.configure(value));
  }

  Future<void> _save() async {
    if (_saving || !_preview.ready) return;
    setState(() => _saving = true);
    try {
      await _preview.flush();
      await _verify(_candidate!);
      final preset = _preview.applied;
      if (!_preview.ready || preset == null) {
        throw const FormatException('请先重新准备有效伴奏');
      }
      await ref.read(backingPresetStoreProvider).save(preset);
      if (mounted) setState(() => _notice = '伴奏方案已保存，下次可继续使用');
    } on Object catch (e) {
      if (mounted) setState(() => _notice = '保存失败：${_text(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openStage() async {
    if (_saving || !_preview.ready) return;
    setState(() => _saving = true);
    try {
      await _preview.flush();
      await _verify(_candidate!);
      final preset = _preview.applied;
      if (!_preview.ready || preset == null) {
        throw const FormatException('请先准备有效伴奏');
      }
      await ref.read(backingPresetStoreProvider).save(preset);
      await _preview.invalidate();
      if (!mounted) return;
      ref.invalidate(performanceBackingProvider(widget.source.id));
      await context.push(
        Uri(
          path: '/performance/stage',
          queryParameters: {'sourceId': widget.source.id},
        ).toString(),
      );
    } on Object catch (e) {
      if (mounted) setState(() => _notice = _text(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reload() async {
    if (_preview.busy || _saving || _changing || _loading) return;
    await _preview.invalidate();
    if (!mounted) return;
    setState(() {
      _loading = true;
      _candidate = null;
      _preset = null;
      _cache = {};
      _error = null;
    });
    await _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _preview.resume();
    } else {
      unawaited(_preview.suspend());
    }
  }

  @override
  void dispose() {
    ++_inspection;
    WidgetsBinding.instance.removeObserver(this);
    _preview.dispose();
    super.dispose();
  }

  Future<void> _prepare(
    PerformanceCandidate candidate,
    BackingPreset preset,
  ) async {
    await _preview.prepare(candidate, preset);
    if (mounted) await _inspect();
  }

  Widget _transport(PerformanceCandidate c, BackingPreset p, bool locked) {
    final from = c.binding.startMs;
    final to = c.binding.endMs;
    final milliseconds = from + _preview.positionMs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const GlassCopy('试听伴奏', heading: true),
              Slider(
                key: const Key('performance_position'),
                value: _preview.positionMs.toDouble().clamp(
                  0,
                  _preview.durationMs.toDouble(),
                ),
                max: _preview.durationMs.toDouble(),
                onChanged: locked
                    ? null
                    : (v) => unawaited(_preview.seek(v.round())),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: GlassCopy(
                      formatPracticeTimecode(
                        Duration(milliseconds: milliseconds),
                      ),
                    ),
                  ),
                  Flexible(
                    child: GlassCopy(
                      formatPracticeTimecode(Duration(milliseconds: to)),
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                key: const Key('performance_preview_play'),
                onPressed: locked ? null : () => unawaited(_preview.toggle()),
                icon: Icon(
                  _preview.playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_outlined,
                ),
                label: Text(_preview.playing ? '暂停试听' : '播放试听'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassRow(
          '调整伴奏与倍速',
          key: const Key('performance_mix'),
          detail:
              '${p.speed.toStringAsFixed(2)}×   ·   总音量 ${(p.master * 100).round()}%   ·   ${p.controls.length} 轨',
          onTap: locked ? null : _mix,
        ),
        const SizedBox(height: 10),
        const GlassHint('试听不计入练习时长。进入舞台时会保存当前伴奏设置。'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => GlassPage(
    appBar: AppBar(
      title: const Text('准备伴奏'),
      actions: [
        IconButton(
          tooltip: '刷新已有结果',
          onPressed: _reload,
          icon: const Icon(Icons.refresh_rounded),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: AnimatedBuilder(
      animation: _preview,
      builder: (context, _) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        final c = _candidate, p = _preset;
        final locked = _changing || _saving || _preview.busy;
        final ready = _preview.ready;
        if (c == null || p == null) {
          return GlassScroll(
            footer: FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('返回'),
            ),
            children: [
              GlassRow(widget.source.title, large: true, detail: '本地视频'),
              const SizedBox(height: 12),
              const GlassPanel(
                child: Column(
                  children: [
                    GlassCopy('还没有可用的分轨结果', heading: true, center: true),
                    SizedBox(height: 8),
                    GlassCopy('在练习台的「音频」里完成分轨，就能把整曲或片段变成伴奏。', center: true),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_error != null) GlassCopy(_error!, error: true),
              OutlinedButton(onPressed: _reload, child: const Text('重新读取已有结果')),
            ],
          );
        }
        final ids = c.result.stems
            .where((s) => s.origin == 'model')
            .map((s) => s.id)
            .toSet();
        final chosen = c.result.stems
            .where((s) => p.controls.containsKey(s.id))
            .map((s) => s.displayName)
            .join('、');
        final progress = _preview.progress;
        return GlassScroll(
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (ready) ...[
                FilledButton.icon(
                  key: const Key('performance_enter_stage'),
                  icon: const Icon(Icons.arrow_circle_right_rounded),
                  iconAlignment: IconAlignment.end,
                  onPressed: locked ? null : _openStage,
                  label: const Text('进入演奏舞台'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const Key('performance_save'),
                  onPressed: locked ? null : _save,
                  child: Text(_saving ? '正在保存…' : '保存伴奏方案'),
                ),
              ] else if (_preview.busy && progress != null)
                OutlinedButton(
                  onPressed: _preview.pauseDownload,
                  child: const Text('暂停下载，保留进度'),
                )
              else
                FilledButton.icon(
                  key: const Key('performance_prepare'),
                  icon: const Icon(Icons.arrow_circle_right_rounded),
                  iconAlignment: IconAlignment.end,
                  onPressed: locked ? null : () => _prepare(c, p),
                  label: Text(
                    _preview.busy
                        ? '正在准备…'
                        : _preview.error != null
                        ? '继续准备伴奏'
                        : '准备伴奏',
                  ),
                ),
            ],
          ),
          children: [
            GlassCopy(
              ready
                  ? '02   试听与调整'
                  : _preview.busy
                  ? '正在准备声部'
                  : '01   选择范围与声部',
            ),
            const SizedBox(height: 14),
            GlassRow(
              widget.source.title,
              large: true,
              detail: '本地视频 · ${_range(c)}',
            ),
            const SizedBox(height: 12),
            GlassRow(
              '伴奏区间 · ${_range(c)}',
              key: const Key('performance_candidate'),
              detail: '${_clock(c)} · 已有分轨结果',
              onTap: locked ? null : () => _chooseRange(c),
            ),
            const SizedBox(height: 15),
            if (!ready && !_preview.busy) ...[
              const GlassCopy('由我来演奏', heading: true),
              const SizedBox(height: 10),
              if (ids.contains('guitar'))
                GlassRow(
                  '吉他由我演奏',
                  key: const Key('performance_omit_guitar'),
                  selected: _guitar,
                  detail: _guitar ? '伴奏中关闭吉他声部' : '伴奏中保留吉他声部',
                  onTap: locked ? null : () => _togglePreset(guitar: !_guitar),
                  trailing: Icon(
                    _guitar ? Icons.check_rounded : Icons.circle_outlined,
                  ),
                )
              else
                const GlassCopy('此结果没有独立吉他轨，可自定义现有音轨。'),
              if (ids.contains('vocals')) ...[
                const SizedBox(height: 10),
                GlassRow(
                  '关闭人声',
                  key: const Key('performance_omit_vocals'),
                  selected: _vocals,
                  detail: _vocals ? '伴奏中不播放人声' : '伴奏中保留人声',
                  onTap: locked ? null : () => _togglePreset(vocals: !_vocals),
                  trailing: Icon(
                    _vocals ? Icons.check_rounded : Icons.circle_outlined,
                  ),
                ),
              ],
              const SizedBox(height: 10),
            ],
            GlassRow(
              ready ? '伴奏声部' : '自定义保留声部',
              key: const Key('performance_tracks'),
              detail: '已保留 · $chosen',
              onTap: locked ? null : () => _chooseTracks(c, p),
            ),
            if (_preview.busy) ...[
              const SizedBox(height: 12),
              GlassPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_preview.stage),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: progress?.fraction),
                    if (progress != null) ...[
                      const SizedBox(height: 8),
                      GlassCopy(
                        '${_bytes(progress.receivedBytes)} / ${_bytes(progress.totalBytes)} · ${progress.completedFiles}/${progress.totalFiles} 轨',
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (ready) ...[
              const SizedBox(height: 12),
              _transport(c, p, locked),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 12),
              GlassHint(_notice!),
            ],
            if (_preview.error != null) ...[
              const SizedBox(height: 12),
              GlassHint(_preview.error!, error: true),
            ],
          ],
        );
      },
    ),
  );
}

String _clock(PerformanceCandidate c) =>
    '${formatPracticeTimecode(Duration(milliseconds: c.binding.startMs))} – ${formatPracticeTimecode(Duration(milliseconds: c.binding.endMs))}';
String _range(PerformanceCandidate c) => c.wholeSong
    ? '整曲'
    : '片段 ${formatPracticeTimecode(Duration(milliseconds: c.binding.startMs))}–${formatPracticeTimecode(Duration(milliseconds: c.binding.endMs))}';
String _date(DateTime d) =>
    '${d.toLocal().month}/${d.toLocal().day} ${d.toLocal().hour.toString().padLeft(2, '0')}:${d.toLocal().minute.toString().padLeft(2, '0')}';
String _bytes(int n) => '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
