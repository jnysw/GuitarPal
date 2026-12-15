import 'dart:async';

import 'package:flutter/material.dart';

import 'presentation/stage_glass.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/practice_recording/practice_recording.dart';
import '../audio_tools/algorithm_providers.dart';
import '../recordings/practice_recording_providers.dart';
import 'application/performance_review_controller.dart';
import 'domain/performance_take.dart';
import 'performance_resolver_providers.dart';
import 'performance_route_observer.dart';
import 'performance_take_providers.dart';
import 'performance_dialog.dart';
import 'performance_export_screen.dart';

final performanceReviewProvider = FutureProvider.autoDispose
    .family<({PerformanceTake take, PracticeRecording? saved}), String>((
      ref,
      id,
    ) async {
      final service = ref.watch(performanceTakeServiceProvider);
      final take = await service.recover(id);
      return (take: take, saved: await service.recordings.getById(id));
    });

class PerformanceReviewRouteScreen extends ConsumerWidget {
  const PerformanceReviewRouteScreen({super.key, required this.takeId});
  final String takeId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(performanceReviewProvider(takeId))
      .when(
        loading: () =>
            const GlassPage(body: Center(child: CircularProgressIndicator())),
        error: (_, _) => GlassPage(
          appBar: AppBar(title: const Text('演奏回听')),
          body: const Padding(
            padding: EdgeInsets.all(24),
            child: Text('暂时无法恢复这条录音。可返回演奏录音列表重试；未完整写入的过短录音可能无法恢复。'),
          ),
        ),
        data: (entry) => PerformanceReviewScreen(
          key: ObjectKey(entry.take),
          take: entry.take,
          saved: entry.saved,
        ),
      );
}

class PerformanceReviewScreen extends ConsumerStatefulWidget {
  const PerformanceReviewScreen({super.key, required this.take, this.saved});
  final PerformanceTake take;
  final PracticeRecording? saved;
  @override
  ConsumerState<PerformanceReviewScreen> createState() =>
      _PerformanceReviewScreenState();
}

class _PerformanceReviewScreenState
    extends ConsumerState<PerformanceReviewScreen>
    with WidgetsBindingObserver, RouteAware {
  late final PerformanceReviewController _review;
  late final TextEditingController _title;
  bool _saved = false, _saving = false, _allowPop = false, _leaving = false;
  String _savedSignature = '';
  bool _navigating = false;
  String get _signature =>
      '${_review.take.alignmentMs}|${_review.micVolume}|${_review.backingVolume}|${_title.text.trim()}';
  String? _message;
  int? _seekPreviewMs;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _saved = widget.saved != null;

    _title = TextEditingController(
      text:
          widget.saved?.title ??
          widget.take.draftTitle ??
          '演奏 · ${_date(widget.take.createdAt)}',
    );
    _title.addListener(_titleChanged);
    _review = PerformanceReviewController(
      widget.take,
      ref.read(practiceAudioRecorderProvider),
      ref.read(performanceAudioProvider),
      ref.read(algorithmMixPlatformProvider),
      ref.read(algorithmStemStoreProvider),
      ref.read(performanceSourceResolverProvider),
    );
    _savedSignature = _signature;
    unawaited(_review.initialize());
  }

  void _titleChanged() {
    if (mounted) setState(() {});
  }

  bool get _dirty => !_saved || _savedSignature != _signature;

  Future<bool> _saveBeforeContinue(String destination) async {
    if (!_dirty) return true;
    final save = await showPerformanceDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('保存调整并继续？'),
        content: Text('将保存当前标题、音量和试听对齐，再$destination。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('继续调整'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('保存并继续'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return false;
    return _save();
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
    _seekPreviewMs = null;
    unawaited(_review.suspend());
  }

  @override
  void didPopNext() {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _review.resume();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _review.resume();
    } else {
      setState(() => _seekPreviewMs = null);
      unawaited(_review.suspend());
    }
  }

  Future<bool> _save() async {
    if (_saving || widget.take.trial) return false;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await _review.pause();
      final title = _title.text.trim();
      if (title.isEmpty || title.length > 120) {
        throw const FormatException('请填写 1–120 字的录音标题');
      }
      await ref.read(performanceTakeServiceProvider).save(_review.take, title);
      if (mounted) {
        setState(() {
          _saved = true;
          _savedSignature = _signature;
          _message = '演奏已保存，可以从同曲演奏录音再次回听';
        });
      }
      return mounted;
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => _message = e is FormatException
              ? e.message
              : '保存未完成，草稿与原始录音仍保留，请重试',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _navigateOnce(Future<void> Function() action) async {
    if (_navigating) return;
    _navigating = true;
    try {
      await action();
    } finally {
      _navigating = false;
    }
  }

  Future<void> _linkPlan() => _navigateOnce(_openPlan);
  Future<void> _export() => _navigateOnce(_openExport);

  Future<void> _openPlan() async {
    if (_saving || !_saved) return;
    await _review.pause();
    if (!mounted) return;
    if (!await _saveBeforeContinue('管理练习计划') || !mounted) return;
    final changed = await context.push<bool>(
      Uri(
        path: '/performance/plan',
        queryParameters: {'takeId': widget.take.id},
      ).toString(),
    );
    if (mounted && changed == true) {
      setState(() => _message = '计划关联已更新，可从计划的成果录音回听');
    }
  }

  Future<void> _openExport() async {
    if (_saving || !_saved) return;
    await _review.pause();
    if (!mounted) return;
    if (!await _saveBeforeContinue('导出演奏音频') || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PerformanceExportScreen(
          take: _review.take,
          title: _title.text.trim(),
        ),
      ),
    );
  }

  Future<void> _discard() async {
    await _review.pause();
    if (!mounted) return;
    final yes = await showPerformanceDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('丢弃这次录音？'),
        content: const Text('将删除本次原始录音与草稿，不影响伴奏或历史成果。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('丢弃'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted || _saving) return;
    setState(() => _saving = true);
    try {
      await _review.close();
      await ref.read(performanceTakeServiceProvider).discard(_review.take);
      if (mounted) {
        _saved = true;
        _savedSignature = _signature;
        await _leave();
      }
    } on Object {
      if (mounted) setState(() => _message = '未能丢弃录音，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave({bool keepDraft = false}) async {
    if (_leaving) return;
    _leaving = true;
    await _review.pause();
    if (!mounted) return;
    if (!keepDraft && _dirty) {
      final yes = await showPerformanceDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_saved ? '回听调整尚未保存' : '录音尚未保存为成果'),
          content: Text(
            _saved
                ? '退出将使用上次保存的回听设置和标题。原始录音不变。'
                : '退出后保留录音草稿，可从演奏录音列表继续回听、保存或丢弃。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('继续回听'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('退出'),
            ),
          ],
        ),
      );
      if (yes != true) {
        _leaving = false;
        return;
      }
    }
    if (!mounted) return;
    if (!_saved && !widget.take.trial && !await _keepDraft()) {
      _leaving = false;
      return;
    }
    try {
      await _review.close();
    } on Object {
      /* Preserve the committed audio and permit a later cleanup retry. */
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Future<bool> _keepDraft() async {
    try {
      final title = _title.text.trim();
      await ref
          .read(performanceTakeStoreProvider)
          .save(
            _review.take.update({'draftTitle': title.isEmpty ? null : title}),
          );
      return true;
    } on Object {
      if (mounted) setState(() => _message = '未能更新草稿，请重试或保存这次演奏');
      return false;
    }
  }

  Future<void> _mix() async {
    FocusScope.of(context).unfocus();
    await showGlassSheet<void>(
      context,
      (sheet) => AnimatedBuilder(
        animation: _review,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const GlassCopy('混音与试听对齐', heading: true),
            const SizedBox(height: 12),
            _mic(),
            if (_review.backingReady) ...[
              const SizedBox(height: 10),
              GlassPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _backing(),
                    GlassLevel(
                      '伴奏音量',
                      value: _review.backingVolume,
                      sliderKey: const Key('performance_review_backing'),
                      onChanged: _review.useBacking
                          ? (v) => unawaited(_review.setVolumes(backing: v))
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              GlassPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const GlassCopy('试听对齐', heading: true),
                    const SizedBox(height: 6),
                    GlassCopy(
                      _review.take.alignmentMs == 0
                          ? '沿用录制时的起点'
                          : '录音${_review.take.alignmentMs < 0 ? '提前' : '延后'} ${_review.take.alignmentMs.abs()} ms',
                    ),
                    Slider(
                      key: const Key('performance_review_alignment'),
                      value: _review.take.alignmentMs.toDouble(),
                      min: -2000,
                      max: 2000,
                      divisions: 400,
                      label: '${_review.take.alignmentMs} ms',
                      onChanged: _review.useBacking
                          ? (v) => unawaited(_review.setAlignment(v.round()))
                          : null,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(child: GlassCopy('提前')),
                        Flexible(
                          flex: 3,
                          child: TextButton(
                            onPressed: _review.take.alignmentMs == 0
                                ? null
                                : () => unawaited(_review.setAlignment(0)),
                            child: const Text('恢复起点'),
                          ),
                        ),
                        const Flexible(child: GlassCopy('延后')),
                      ],
                    ),
                    GlassCopy(
                      widget.take.leadMs == null
                          ? '未检测到录音起点，先从零开始试听。'
                          : '耳机延迟会影响同步。边听边调整，原始录音会保留。',
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_review.error != null) GlassCopy(_review.error!, error: true),
            _play(mix: true),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('performance_review_apply'),
              onPressed: () => Navigator.of(sheet).pop(),
              child: const Text('应用并返回'),
            ),
          ],
        ),
      ),
    );
    if (mounted && !_saved) await _keepDraft();
  }

  Widget _mic() => GlassPanel(
    child: GlassLevel(
      '我的录音音量',
      value: _review.micVolume,
      sliderKey: const Key('performance_review_mic'),
      onChanged: _saving ? null : (v) => unawaited(_review.setVolumes(mic: v)),
    ),
  );

  Widget _backing() => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text(
      '同时播放本次伴奏',
      style: TextStyle(fontWeight: FontWeight.w600),
    ),
    subtitle: _review.backingError == null
        ? null
        : GlassCopy(_review.backingError!),
    value: _review.useBacking && _review.backingReady,
    onChanged: _review.backingReady && !_saving
        ? (v) => unawaited(_review.setBacking(v))
        : null,
  );

  Widget _play({bool mix = false}) => FilledButton.icon(
    key: Key(mix ? 'performance_mix_play' : 'performance_review_play'),
    onPressed: _review.busy || _saving ? null : _review.toggle,
    icon: Icon(
      _review.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
    ),
    label: Text(_review.playing ? '暂停回听' : '回听录音'),
    style: mix
        ? FilledButton.styleFrom(
            backgroundColor: StageGlass.panel,
            foregroundColor: StageGlass.foreground,
          )
        : null,
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    performanceRouteObserver.unsubscribe(this);
    _review.dispose();
    _title.removeListener(_titleChanged);
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_saving) unawaited(_leave());
    },
    child: GlassPage(
      appBar: AppBar(
        title: Text(widget.take.trial ? '麦克风试录回听' : '演奏回听'),
        leading: BackButton(onPressed: _saving ? null : _leave),
      ),
      body: AnimatedBuilder(
        animation: _review,
        builder: (c, _) => GlassScroll(
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.take.trial && _dirty) ...[
                FilledButton(
                  key: const Key('performance_take_save'),
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _saving
                        ? '正在保存…'
                        : _saved
                        ? '保存调整'
                        : '保存这次演奏',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_saved) ...[
                FilledButton(
                  key: const Key('performance_take_export'),
                  onPressed: _saving ? null : _export,
                  child: const Text('导出演奏音频'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  key: const Key('performance_take_link_plan'),
                  onPressed: _saving ? null : _linkPlan,
                  child: const Text('关联练习计划'),
                ),
              ] else ...[
                OutlinedButton(
                  key: const Key('performance_take_later'),
                  onPressed: _saving ? null : () => _leave(keepDraft: true),
                  child: Text(widget.take.trial ? '保留试录，返回舞台' : '稍后处理'),
                ),
                const SizedBox(height: 10),
                TextButton(
                  key: const Key('performance_take_discard'),
                  onPressed: _saving ? null : _discard,
                  child: const Text(
                    '丢弃本次录音',
                    style: TextStyle(color: Color(0xff992739)),
                  ),
                ),
              ],
            ],
          ),
          children: [
            if (widget.take.trial) ...[
              const GlassCopy('先听听你的声音', heading: true),
              const SizedBox(height: 6),
              const GlassCopy('试录只收麦克风声音，不会计入演奏成果。'),
            ] else ...[
              GlassCopy(
                !_saved
                    ? '演奏草稿'
                    : _dirty
                    ? '有未保存的调整'
                    : '演奏已保存',
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('performance_review_title'),
                controller: _title,
                enabled: !_saving,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: '录音名称',
                  counterText: '',
                  suffixIcon: Icon(Icons.edit_outlined, size: 20),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (widget.take.reason != 'stopped' &&
                widget.take.reason != 'trial')
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCopy(
                  widget.take.reason == 'backingStopped'
                      ? '伴奏已停止，本次录音已保留。'
                      : '录制被中断。已保留录音，可以先回听。',
                ),
              ),
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GlassCopy(
                    '${_date(widget.take.createdAt)}  ·  ${widget.take.trial ? "麦克风试录" : "${widget.take.preset.speed.toStringAsFixed(2)}× 伴奏"}',
                    center: true,
                  ),
                  const SizedBox(height: 20),
                  if (_review.busy) const LinearProgressIndicator(),
                  if (_review.error != null)
                    GlassCopy(_review.error!, error: true),
                  Slider(
                    key: const Key('performance_review_position'),
                    value: (_seekPreviewMs ?? _review.positionMs)
                        .toDouble()
                        .clamp(0, widget.take.durationMs.toDouble()),
                    max: widget.take.durationMs.toDouble().clamp(
                      1,
                      double.infinity,
                    ),
                    semanticFormatterCallback: (v) => _time(v.round()),
                    onChanged: _review.busy || _saving
                        ? null
                        : (v) => setState(() => _seekPreviewMs = v.round()),
                    onChangeEnd: (v) {
                      setState(() => _seekPreviewMs = null);
                      unawaited(_review.seek(v.round()));
                    },
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GlassCopy(_time(_seekPreviewMs ?? _review.positionMs)),
                      GlassCopy(_time(widget.take.durationMs)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Center(child: _play()),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (widget.take.trial)
              _mic()
            else ...[
              GlassPanel(
                selected: _review.useBacking && _review.backingReady,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: _backing(),
              ),
              const SizedBox(height: 10),
              GlassRow(
                '混音与试听对齐',
                key: const Key('performance_review_mix'),
                onTap: _saving || _review.busy ? null : _mix,
                detail:
                    '录音 ${(_review.micVolume * 100).round()}%${_review.backingReady && _review.useBacking ? "  ·  伴奏 ${(_review.backingVolume * 100).round()}%  ·  ${_review.take.alignmentMs} ms" : ""}',
              ),
            ],
            const SizedBox(height: 14),
            if (_message != null)
              GlassHint(
                _message!,
                error: _message!.contains('未') || _message!.contains('请填写'),
                center: true,
              )
            else
              GlassHint(
                _saved ? '原始录音始终保留，混音与对齐可随时调整。' : '回听不计入练习时长。可在「演奏录音」继续处理草稿。',
                center: true,
              ),
          ],
        ),
      ),
    ),
  );
}

String _time(int ms) =>
    '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
String _date(DateTime date) {
  final d = date.toLocal();
  return '${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
