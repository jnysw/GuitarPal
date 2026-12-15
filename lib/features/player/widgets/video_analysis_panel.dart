import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../app/practice_design/practice_sheet.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../../../media/playback/local_video_playback_controller.dart';
import '../../../media/playback/loop_controller.dart';
import '../../audio_tools/algorithm_providers.dart';
import '../../audio_tools/data/algorithm_audio_import.dart';
import '../../audio_tools/data/algorithm_stem_store.dart';
import '../../audio_tools/domain/algorithm_task.dart';
import '../../audio_tools/domain/legacy_algorithm_models.dart';
import '../../audio_tools/domain/video_analysis_binding.dart';
import '../../audio_tools/domain/video_mix_selection.dart';
import '../../audio_tools/domain/video_stem_choice.dart';
import '../../audio_tools/domain/video_chord_playback.dart';
import '../../audio_tools/domain/stem_mix_settings.dart';
import '../../audio_tools/data/video_mix_preferences.dart';
import 'chord_progression.dart';
import 'chord_track_provider.dart';
import 'video_analysis_timeline.dart';
import 'video_analysis_activity.dart';
import 'video_stem_mixer.dart';
import 'separation_processing_details.dart';
import 'video_stem_picker.dart';

/// In-place tools for the current video. This never starts another practice session.
class VideoAnalysisPanel extends ConsumerStatefulWidget {
  const VideoAnalysisPanel({
    required this.source,
    required this.path,
    this.bindingPath,
    required this.controller,
    this.planId,
    this.enabled = true,
    this.requestedOperation,
    this.requestedChordCalibration,
    this.requestRevision = 0,
    this.onActivityChanged,
    this.openActivityRevision = 0,
    this.onSaveLoop,
    this.recordingActive = false,
    this.embedded = false,
    super.key,
  });
  final PracticeSource source;
  final String path;
  final String? bindingPath;
  final LocalVideoPlaybackController controller;
  final String? planId;
  final bool enabled;
  final AlgorithmOperation? requestedOperation;
  final AlgorithmTaskRecord? requestedChordCalibration;
  final int requestRevision;
  final ValueChanged<VideoAnalysisActivity?>? onActivityChanged;
  final int openActivityRevision;
  final VoidCallback? onSaveLoop;
  final bool recordingActive, embedded;
  @override
  VideoAnalysisPanelState createState() => VideoAnalysisPanelState();
}

class VideoAnalysisPanelState extends ConsumerState<VideoAnalysisPanel>
    with WidgetsBindingObserver {
  bool _expanded = false,
      _busy = false,
      _polling = false,
      _foreground = true,
      _useRange = false;
  bool _confirming = false;
  bool _checkingConnection = false;
  bool _preparingAnalysis = false;
  bool _uploadingAudio = false;
  int _preparationRevision = 0;
  bool _choosingStems = false;
  bool _mixerExpanded = false;
  final _expansion = ExpansibleController();
  AlgorithmOperation _operation = AlgorithmOperation.chords;
  String _endpoint = '', _stage = '';
  Future<void>? _configurationFuture;
  String? _serviceNotice;
  double? _progress;
  Timer? _timer;
  List<AlgorithmTaskRecord> _tasks = [];
  Map<String, double> _volumes = {}, _pans = {};
  final Set<String> _muted = {}, _solo = {};
  late final VideoMixPreferences _preferences;
  VideoMixSelection? _saved;
  AlgorithmTaskRecord? _pendingRestore, _rememberedTask;
  String? _loadedTaskId, _restoreNotice;
  bool _loadingStems = false, _saveFailed = false, _userNavigated = false;
  int _generation = 0;
  StemDownloadCancellation? _downloadCancellation;
  bool _networkDownload = false;
  String? _downloadNotice;
  VideoAnalysisActivityStage? _downloadInterruption;
  final _downloadStatus = GlobalKey();
  final _serviceStatus = GlobalKey();
  final _taskAnchors = <String, GlobalKey>{};
  final _reviewTaskIds = <String>{};
  String? _focusedTaskId;
  VideoAnalysisActivity? _pendingActivity, _publishedActivity;
  bool _publishingActivity = false;
  ({AlgorithmTaskRecord task, VideoStemLoadChoice choice})? _stemAction;
  @override
  void initState() {
    super.initState();
    if (widget.requestedOperation != null) {
      _operation = widget.requestedOperation!;
      _userNavigated = true;
    }
    _endpoint = ref.read(algorithmEndpointProvider).trim();
    if (_endpoint.trim().isEmpty) {
      _configurationFuture = _resolveConfiguration();
    }
    _preferences = ref.read(videoMixPreferencesProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      ref
          .read(algorithmTaskServiceProvider)
          .initialize()
          .catchError((Object _) {}),
    );
    unawaited(_restoreSelection());
    if (widget.embedded) {
      _expanded = true;
      _timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_refresh()),
      );
    }
  }

  void _message(String value) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
    }
  }

  @override
  void didUpdateWidget(covariant VideoAnalysisPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _cancelPreparation();
      _downloadCancellation?.cancel();
      _downloadCancellation = null;
      _networkDownload = false;
      _generation++;
      _loadedTaskId = null;
      _pendingRestore = null;
      _stemAction = null;
      _downloadNotice = null;
      _downloadInterruption = null;
      _busy = _loadingStems = _checkingConnection = _uploadingAudio = false;
      _reviewTaskIds.clear();
      _focusedTaskId = null;
      unawaited(_restoreSelection());
    }
    if (widget.recordingActive && !oldWidget.recordingActive) {
      _cancelPreparation();
      _cancelStemLoad(_saved == null ? '录音期间使用视频原声' : '录音期间使用视频原声，分轨设置已保留');
    }
    if (widget.enabled && _pendingRestore != null && !widget.recordingActive) {
      final task = _pendingRestore!;
      _pendingRestore = null;
      unawaited(_loadStems(task, restoring: true));
    }
    if (widget.openActivityRevision != oldWidget.openActivityRevision) {
      _focusActivity();
    }
    if (widget.requestRevision != oldWidget.requestRevision &&
        widget.requestedOperation != null &&
        !_busy) {
      _operation = widget.requestedOperation!;
      _userNavigated = true;
      _open(true);
      final revision = widget.requestRevision;
      final calibration = widget.requestedChordCalibration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.requestRevision == revision) {
          if (!widget.embedded) _expansion.expand();
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 200),
          );
          if (calibration != null && widget.enabled && !_busy) {
            unawaited(_calibrate(calibration));
          }
        }
      });
    }
  }

  Future<void> _restoreSelection() async {
    final token = _generation;
    final repository = ref.read(algorithmTaskRepositoryProvider);
    try {
      final saved = await _preferences.load(widget.source.id);
      if (!mounted || token != _generation || saved == null) return;
      final task = await repository.get(saved.taskId);
      if (!mounted || token != _generation) return;
      if (task == null ||
          task.state != AlgorithmTaskState.completed ||
          task.linkedSourceId != widget.source.id ||
          task.operation != AlgorithmOperation.separation ||
          task.resultJson == null ||
          task.mediaBindingJson == null) {
        throw const FormatException('上次分轨记录已不存在，请重新选择分析结果');
      }
      final binding = _binding(task);
      await _verify(binding);
      if (saved.inputSha256 != binding.inputSha256) {
        throw const FormatException('上次分轨的输入已变化，请重新选择');
      }
      if (!mounted || token != _generation) return;
      setState(() {
        _saved = saved;
        _rememberedTask = task;
        if (!_userNavigated) _operation = AlgorithmOperation.separation;
        _restoreNotice = saved.useStems ? null : '上次选择：视频原声，分轨音量设置已保留';
      });
      if (saved.useStems && !widget.recordingActive) {
        if (widget.enabled) {
          await _loadStems(task, restoring: true);
        } else {
          _pendingRestore = task;
        }
      }
    } on MissingPluginException {
      // Non-Android/widget-only hosts have no private media directory.
    } on Object catch (e) {
      if (mounted && token == _generation) {
        setState(() => _restoreNotice = _errorMessage(e, '无法读取上次分轨设置，可手动载入'));
      }
    }
  }

  void _cancelStemLoad(String notice) {
    _downloadCancellation?.cancel();
    _generation++;
    _pendingRestore = null;
    final shouldClear = _loadingStems || widget.controller.stemsLoaded;
    if (_loadingStems) _busy = false;
    _loadingStems = false;
    if (_networkDownload && _stemAction != null) {
      _downloadInterruption = VideoAnalysisActivityStage.downloadPaused;
    }
    _networkDownload = false;
    _loadedTaskId = null;
    _restoreNotice = notice;
    if (shouldClear) {
      final token = _generation;
      final controller = widget.controller;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            token == _generation &&
            identical(widget.controller, controller)) {
          unawaited(controller.clearStems().catchError((Object _) {}));
        }
      });
    }
  }

  /// Reloads the accompaniment that recording temporarily disabled, using
  /// the same local-only path as reopening a practice.
  Future<String?> restoreMixAfterRecording() async {
    if (!mounted || !widget.enabled || !_foreground) return '播放器暂时无法恢复伴奏，请重试';
    if (widget.recordingActive) return '请先结束或保存录音，再恢复伴奏';
    if (_busy || _choosingStems) return '音频工具正在处理，请稍后重试';
    final task = _rememberedTask;
    final saved = _saved;
    if (task == null || saved?.taskId != task.id || saved?.useStems != true) {
      return '上次伴奏暂不可用，请从音频页重新选择';
    }
    if (widget.controller.stemsLoaded && _loadedTaskId == task.id) return null;
    if (widget.controller.isPlaying) return '请先暂停视频，再恢复伴奏';
    await _loadStems(task, restoring: true);
    if (!mounted) return '播放器已关闭，请重新打开练习';
    return widget.controller.stemsLoaded && _loadedTaskId == task.id
        ? null
        : _restoreNotice ?? '伴奏未能恢复，请重试';
  }

  bool _canLoad(int token) =>
      mounted &&
      token == _generation &&
      widget.enabled &&
      !widget.recordingActive &&
      _foreground;

  Future<void> _persist(VideoMixSelection selection) async {
    _saved = selection;
    try {
      await _preferences.save(widget.source.id, selection);
      if (mounted && identical(_saved, selection)) {
        setState(() => _saveFailed = false);
      }
    } on Object {
      if (mounted && identical(_saved, selection)) {
        setState(() => _saveFailed = true);
      }
    }
  }

  VideoMixSelection _currentSelection() => VideoMixSelection(
    taskId: _rememberedTask!.id,
    inputSha256: _binding(_rememberedTask!).inputSha256,
    useStems: true,
    selectedTrackIds: _volumes.keys,
    controls: {
      if (_saved?.taskId == _rememberedTask!.id &&
          _saved?.inputSha256 == _binding(_rememberedTask!).inputSha256)
        ..._saved!.controls,
      for (final id in _volumes.keys)
        id: StemMixControl(
          volume: _volumes[id] ?? 1,
          muted: _muted.contains(id),
          solo: _solo.contains(id),
          pan: _pans[id] ?? 0,
        ),
    },
  );

  Future<void> _useOriginal() async {
    if (_busy || !widget.enabled) return;
    final token = ++_generation;
    _pendingRestore = null;
    try {
      await widget.controller.clearStems();
      if (!mounted || token != _generation) return;
      setState(() {
        _loadedTaskId = null;
        _stemAction = null;
        _downloadNotice = null;
        _downloadInterruption = null;
        _restoreNotice = '已切回视频原声，分轨设置已保留';
      });
      if (_saved != null) await _persist(_saved!.withMode(false));
    } on Object {
      _message('切回原声失败，请重试');
    }
  }

  void _open(bool value) {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    _timer?.cancel();
    if (value) {
      _timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_refresh()),
      );
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    if (_polling || !_expanded || !_foreground || !mounted) return;
    _polling = true;
    final service = ref.read(algorithmTaskServiceProvider);
    try {
      for (final task in service.pendingPollBatch(_tasks, limit: 4)) {
        if (!mounted || !_foreground || !_expanded) break;
        await service.refresh(task.id);
      }
    } on Object {
      /* Task cards retain their last durable status. */
    } finally {
      _polling = false;
    }
  }

  Future<void> _resolveConfiguration() async {
    final configuration = ref.read(algorithmServiceConfigurationProvider);
    try {
      final value = await configuration.load();
      if (!mounted) return;
      final origin = AlgorithmEndpoint(
        value,
        allowLocalHttp: true,
      ).origin.toString();
      setState(() {
        _endpoint = origin;
        _serviceNotice = null;
      });
    } on Object {
      if (mounted) setState(() => _serviceNotice = '分析服务暂不可用，请稍后重试');
    }
  }

  Future<void> _retryConnection() async {
    if (_busy || _confirming || !widget.enabled) return;
    final service = ref.read(algorithmTaskServiceProvider);
    setState(() {
      _busy = true;
      _checkingConnection = true;
      _stage = '正在连接分析服务…';
      _progress = null;
    });
    try {
      if (_endpoint.trim().isEmpty) {
        await (_configurationFuture = _resolveConfiguration());
      }
      if (!mounted || _endpoint.trim().isEmpty) return;
      await service.checkConnection(_endpoint, operation: _operation);
      if (mounted) {
        setState(() => _serviceNotice = null);
        _message('分析服务已连接');
      }
    } on FormatException {
      if (mounted) setState(() => _serviceNotice = '分析服务暂不可用，请稍后重试');
    } on Object catch (e) {
      if (mounted) {
        setState(() => _serviceNotice = _errorMessage(e, '分析服务暂不可用，请稍后重试'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _checkingConnection = false;
          _stage = '';
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_busy || _confirming || !widget.enabled || widget.recordingActive) {
      return;
    }
    _confirming = true;
    try {
      await _prepareAndSubmit();
    } on Object catch (error) {
      _message(_errorMessage(error, '无法读取当前视频或分析记录，请稍后重试'));
    } finally {
      _confirming = false;
    }
  }

  Future<void> _prepareAndSubmit() async {
    final preparation = _preparationRevision;
    if (_endpoint.isEmpty) {
      await (_configurationFuture ??= _resolveConfiguration());
      if (!mounted || _endpoint.isEmpty) return;
    }
    final controller = widget.controller;
    final source = widget.source;
    final path = widget.path;
    final bindingPath = widget.bindingPath ?? path;
    final operation = _operation;
    final planId = widget.planId;
    final useRange = _useRange;
    bool canContinue() =>
        preparation == _preparationRevision &&
        _foreground &&
        widget.enabled &&
        !widget.recordingActive &&
        controller == widget.controller &&
        path == widget.path &&
        source.id == widget.source.id &&
        operation == _operation &&
        useRange == _useRange;

    final repository = ref.read(algorithmTaskRepositoryProvider);
    final service = ref.read(algorithmTaskServiceProvider);
    await controller.requestSnapshot();
    if (!mounted) return;
    final sourceDurationMs = controller.duration.inMilliseconds;
    if (!controller.isReady || sourceDurationMs <= 0) {
      _message('视频尚未就绪，请稍后再试');
      return;
    }
    final range = useRange ? controller.loopController.range : null;
    if (useRange && range == null) {
      _message('请先设置 A-B 区间，再开始分析');
      return;
    }
    final start = range?.start.inMilliseconds ?? 0;
    final end = range?.end.inMilliseconds ?? sourceDurationMs;
    if (end > sourceDurationMs) {
      _message('当前 A-B 超出视频时长，请调整区间后重试');
      return;
    }
    if (end - start < 2000 || end - start > 600000) {
      _message('请选择 2 秒至 10 分钟的视频或 A-B 区间');
      return;
    }
    late AlgorithmEndpoint endpoint;
    try {
      endpoint = AlgorithmEndpoint(_endpoint, allowLocalHttp: true);
    } on FormatException {
      setState(() => _serviceNotice = '分析服务暂不可用，请稍后重试');
      return;
    }
    final file = File(path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
      throw const FormatException('本地视频无法读取，请重新选择视频');
    }
    final records = await repository.forSource(source.id, operation);
    if (!mounted || !canContinue()) return;
    final matching = records.where((task) {
      try {
        final binding = _binding(task);
        return binding.startMs == start &&
            binding.endMs == end &&
            binding.matches(source.id, bindingPath, stat);
      } on FormatException {
        return false;
      }
    }).toList();
    for (final task in matching) {
      if (task.endpoint != endpoint.origin.toString() ||
          (task.state != AlgorithmTaskState.submitting && !task.shouldPoll)) {
        continue;
      }
      if (!mounted) return;
      final refresh = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('这个区间已提交分析'),
          content: Text(task.message ?? '可以在下方查看已有任务的进度。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('返回'),
            ),
            if (task.remoteJobId != null)
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('查询进度'),
              ),
          ],
        ),
      );
      if (refresh == true && mounted) {
        await service.refresh(task.id, force: true);
      }
      return;
    }

    if (operation == AlgorithmOperation.separation) {
      for (final task in matching.where((task) => task.resultJson != null)) {
        final result = _separationResult(task);
        if (result == null) continue;
        final expired = !DateTime.now().toUtc().isBefore(result.expiresAt);
        if (expired) {
          final cache = await ref
              .read(algorithmStemStoreProvider)
              .inspect(task.id, result.stems);
          if (!mounted || !canContinue()) return;
          if (!cache.values.any((track) => track.complete)) continue;
        }
        if (!mounted) return;
        final reuse = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('这个区间已经分过轨'),
            content: Text(
              expired ? '服务器音轨已到期，可以选择本机已下载的音轨。' : '可以选择练习用的音轨，继续未完成的下载。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('重新分轨'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('选择已有音轨'),
              ),
            ],
          ),
        );
        if (!mounted || reuse == null) return;
        if (reuse) {
          await _chooseStems(task);
          return;
        }
        break;
      }
    }
    if (!mounted || !canContinue()) return;
    final previousUnknown = matching.any(
      (task) => task.state == AlgorithmTaskState.submissionUnknown,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          operation == AlgorithmOperation.chords ? '分析当前视频的和弦？' : '分离当前视频的音轨？',
        ),
        content: Text(
          '「${source.title}」\n${_time(start)}–${_time(end)}\n仅提取并上传此区间的音频用于分析，视频保留在本机。分析期间可以继续练习。${operation == AlgorithmOperation.separation && end - start > 60000 ? '\n长音频的计算与下载分别耗时。可取消并先设置较短 A-B，只分离需要练习的片段。' : ''}${previousUnknown ? '\n上次相同区间尚未确认接收状态，继续可能产生重复任务。' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('video_analysis_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('开始分析'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !canContinue()) return;
    final extractor = ref.read(videoAudioExtractorProvider);
    final importer = ref.read(algorithmAudioImportProvider);
    final taskId = const Uuid().v4();
    AlgorithmAudioInput? input;
    bool handedOff = false;
    setState(() {
      _busy = true;
      _preparingAnalysis = true;
      _stage = '正在连接分析服务…';
      _serviceNotice = null;
      _progress = null;
    });
    try {
      await service.checkConnection(
        endpoint.origin.toString(),
        operation: operation,
      );
      if (!mounted || !canContinue()) return;
      setState(() => _stage = '正在提取当前视频音频…');
      final before = await file.stat();
      if (!mounted || !canContinue()) return;
      if (before.size != stat.size || before.modified != stat.modified) {
        throw const FormatException('视频文件已变化，请重试');
      }
      final extracted = await extractor.extract(
        path,
        start,
        end,
        sourceDurationMs: sourceDurationMs,
      );
      input = extracted.input;
      if (!mounted || !canContinue()) return;
      final after = await file.stat();
      if (!mounted || !canContinue()) return;
      if (before.size != after.size || before.modified != after.modified) {
        throw const FormatException('视频文件已变化，请重试');
      }
      final binding = VideoAnalysisBinding(
        sourceId: source.id,
        path: bindingPath,
        sourceBytes: before.size,
        modifiedMs: before.modified.millisecondsSinceEpoch,
        sourceDurationMs: sourceDurationMs,
        startMs: start,
        durationMs: end - start,
        inputSha256: extracted.sha256,
        waveform: extracted.waveform,
      );
      final now = DateTime.now().toUtc();
      setState(() {
        _preparingAnalysis = false;
        _uploadingAudio = true;
        _reviewTaskIds.add(taskId);
        _stage = '正在上传音频…';
      });
      await service.submit(
        AlgorithmTaskRecord(
          id: taskId,
          endpoint: endpoint.origin.toString(),
          inputPath: input.path,
          inputName: 'video-audio.wav',
          inputSizeBytes: input.sizeBytes,
          inputDurationMs: input.duration.inMilliseconds,
          ownsInput: true,
          state: AlgorithmTaskState.submitting,
          createdAt: now,
          updatedAt: now,
          failures: 0,
          operation: operation,
          linkedSourceId: source.id,
          linkedPlanId: planId,
          mediaBindingJson: jsonEncode(binding.toJson()),
        ),
        onProgress: (sent, total) {
          if (mounted && controller == widget.controller) {
            setState(() {
              _progress = sent / total;
              _stage = sent == total ? '音频已发送，等待服务器回执…' : '正在上传音频…';
            });
          }
        },
      );
      handedOff = true;
      unawaited(_refresh());
    } on Object catch (e) {
      if (preparation != _preparationRevision) return;
      try {
        handedOff = await repository.get(taskId) != null;
      } on Object {
        handedOff = true;
      }
      final message = _errorMessage(e, '分析准备失败，请稍后重试');
      if (mounted && e is AlgorithmApiError) {
        setState(() => _serviceNotice = message);
      }
      _message(message);
    } finally {
      if (input != null && !handedOff) {
        await importer.deleteInput(input.path).catchError((Object _) {});
      }
      if (mounted && controller == widget.controller) {
        setState(() {
          _busy = false;
          _preparingAnalysis = false;
          _uploadingAudio = false;
          _stage = '';
          _progress = null;
        });
      }
    }
  }

  void _cancelPreparation() {
    if (!_preparingAnalysis) return;
    _preparationRevision++;
    _preparingAnalysis = false;
    _stage = '正在结束音频准备…';
  }

  VideoAnalysisBinding _binding(AlgorithmTaskRecord task) =>
      VideoAnalysisBinding.fromJson(
        algorithmObject(jsonDecode(task.mediaBindingJson!)),
      );
  LegacySeparationResult? _separationResult(AlgorithmTaskRecord task) {
    try {
      return LegacySeparationResult.fromJson(
        algorithmObject(jsonDecode(task.resultJson!)),
        AlgorithmEndpoint(task.endpoint, allowLocalHttp: true),
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> _verify(VideoAnalysisBinding binding) async {
    if (!binding.matches(
      widget.source.id,
      widget.bindingPath ?? widget.path,
      await File(widget.path).stat(),
    )) {
      throw const FormatException('视频文件已变化，此结果不能用于当前视频，请重新分析');
    }
  }

  Future<void> _loadStems(
    AlgorithmTaskRecord task, {
    bool restoring = false,
    Iterable<String>? trackIds,
    bool localOnly = false,
  }) async {
    if (_busy || !widget.enabled || widget.recordingActive) return;
    if (restoring && widget.controller.isPlaying) {
      setState(() => _restoreNotice = '视频已开始播放，保留原声；可手动恢复上次分轨');
      return;
    }
    final token = ++_generation;
    _pendingRestore = null;
    final controller = widget.controller;
    final store = ref.read(algorithmStemStoreProvider);
    final cancellation = StemDownloadCancellation();
    _downloadCancellation = cancellation;
    setState(() {
      _busy = _loadingStems = true;
      _networkDownload = !restoring && !localOnly;
      _downloadNotice = null;
      _downloadInterruption = null;
      _reviewTaskIds.remove(task.id);
      if (!restoring) _stemAction = null;
      _progress = null;
      _stage = restoring ? '正在恢复本机分轨…' : '正在准备当前视频的音轨…';
    });
    if (!restoring) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final status = _downloadStatus.currentContext;
        if (_canLoad(token) && status != null) {
          unawaited(
            Scrollable.ensureVisible(
              status,
              duration: const Duration(milliseconds: 220),
              alignment: .15,
            ),
          );
        }
      });
    }
    try {
      final binding = _binding(task);
      await _verify(binding);
      if (!_canLoad(token)) return;
      final result = LegacySeparationResult.fromJson(
        algorithmObject(jsonDecode(task.resultJson!)),
        AlgorithmEndpoint(task.endpoint, allowLocalHttp: true),
      );
      if ((result.duration.inMilliseconds - binding.durationMs).abs() > 100) {
        throw const FormatException('分轨时间轴与本视频区间不一致');
      }
      final previous =
          _saved?.taskId == task.id &&
              _saved?.inputSha256 == binding.inputSha256
          ? _saved
          : null;
      final chosen = videoStemSubset(
        result,
        trackIds ??
            previous?.selectedTrackIds ??
            result.mixStems.map((s) => s.id),
      );
      final paths = <String, String>{};
      final expired = !DateTime.now().toUtc().isBefore(result.expiresAt);
      final shouldDownload = !restoring && !localOnly && !expired;
      if (!shouldDownload) {
        if (expired && _networkDownload) {
          setState(() => _networkDownload = false);
        }
        for (final stem in chosen) {
          if (!_canLoad(token)) return;
          final file = await store.localFile(task.id, stem);
          if (file == null) {
            throw FormatException(
              expired
                  ? '服务器音轨已到期，请选择本机已下载的音轨，或重新分轨'
                  : restoring
                  ? '本机分轨尚未完整，可继续下载缺失部分'
                  : '所选音轨已不在本机，请重新选择或下载',
            );
          }
          paths[stem.id] = file.path;
        }
      } else {
        _stemAction = (
          task: task,
          choice: VideoStemLoadChoice(chosen.map((stem) => stem.id)),
        );
        paths.addAll(
          await store.downloadBatch(
            task.id,
            chosen,
            cancellation: cancellation,
            onProgress: (p) {
              if (!_canLoad(token)) return;
              setState(() {
                if (p.receivedBytes == p.totalBytes &&
                    p.completedFiles < p.totalFiles) {
                  _stage = '音轨已接收，正在校验文件…';
                  _progress = null;
                  return;
                }
                final speed = p.bytesPerSecond > 0
                    ? ' · ${_bytes(p.bytesPerSecond.round())}/s'
                    : '';
                final eta = p.remaining == null
                    ? ''
                    : ' · 约剩 ${p.remaining!.inSeconds} 秒';
                _stage =
                    '下载音轨 ${p.completedFiles}/${p.totalFiles} · ${_bytes(p.receivedBytes)}/${_bytes(p.totalBytes)}$speed$eta';
                _progress = p.fraction;
              });
            },
          ),
        );
      }
      if (!_canLoad(token)) return;
      if (!restoring) {
        _stemAction = (
          task: task,
          choice: VideoStemLoadChoice(paths.keys, localOnly: true),
        );
      }
      await _verify(binding);
      if (!_canLoad(token)) return;
      if (shouldDownload && controller.isPlaying) {
        setState(() => _downloadNotice = '所选音轨已下载，当前声音继续播放。需要切换时再载入。');
        return;
      }
      setState(() {
        _networkDownload = false;
        _stage = '音轨已就绪，正在本机解码并载入混音…';
        _progress = null;
      });
      final selection =
          _saved?.taskId == task.id &&
              _saved?.inputSha256 == binding.inputSha256
          ? _saved!
                .withMode(true)
                .forTracks(
                  paths.keys,
                  availableIds: result.stems.map((s) => s.id),
                )
          : VideoMixSelection(
              taskId: task.id,
              inputSha256: binding.inputSha256,
              useStems: true,
              selectedTrackIds: paths.keys,
              controls: {
                for (final stem in result.stems)
                  stem.id: const StemMixControl(),
              },
            );
      await controller.loadStems(
        paths,
        binding.startMs,
        binding.durationMs,
        preservePosition: restoring,
        onlyIfPaused: restoring,
        initialGains: selection.gains,
      );
      if (!_canLoad(token)) return;
      if (controller.supportsStemPan) {
        await controller.setStemPans(selection.pans);
      }
      if (!_canLoad(token)) return;
      setState(() {
        if (!restoring) _stemAction = null;
        _pans = selection.pans;
        _rememberedTask = task;
        _loadedTaskId = task.id;
        _volumes = {
          for (final id in paths.keys) id: selection.controls[id]!.volume,
        };
        _muted
          ..clear()
          ..addAll(
            selection.activeControls.entries
                .where((e) => e.value.muted)
                .map((e) => e.key),
          );
        _solo
          ..clear()
          ..addAll(
            selection.activeControls.entries
                .where((e) => e.value.solo)
                .map((e) => e.key),
          );
        _restoreNotice = restoring ? '已恢复上次分轨设置，点击播放即可练习' : null;
      });
      await _persist(selection);
    } on Object catch (e) {
      if (mounted && token == _generation) {
        final message = e is StemDownloadPaused
            ? e.toString()
            : _errorMessage(e, '分轨载入失败；已下载文件保留，可直接重试载入，无需重新分析');
        if (restoring) {
          setState(() => _restoreNotice = message);
        } else {
          setState(() {
            if (e is FormatException) _stemAction = null;
            _downloadNotice = message;
            _downloadInterruption = e is StemDownloadPaused
                ? VideoAnalysisActivityStage.downloadPaused
                : VideoAnalysisActivityStage.downloadInterrupted;
          });
          _message(message);
        }
      }
    } finally {
      if (mounted && token == _generation) {
        _downloadCancellation = null;
        setState(() {
          _busy = _loadingStems = false;
          _networkDownload = false;
          _stage = '';
          _progress = null;
        });
      }
    }
  }

  Future<void> _applyGains() async {
    if (_loadedTaskId == null || !widget.enabled || widget.recordingActive) {
      return;
    }
    final selection = _currentSelection();
    final saving = _persist(selection);
    try {
      await widget.controller.setStemGains(selection.gains);
      if (widget.controller.supportsStemPan) {
        await widget.controller.setStemPans(selection.pans);
      }
    } on Object {
      _message('音轨控制失败，请重新载入分轨');
    }
    await saving;
  }

  Future<void> _chooseStems(AlgorithmTaskRecord task) async {
    if (_busy || _choosingStems || !widget.enabled || widget.recordingActive) {
      return;
    }
    _choosingStems = true;
    try {
      final binding = _binding(task);
      await _verify(binding);
      if (!mounted) return;
      final result = LegacySeparationResult.fromJson(
        algorithmObject(jsonDecode(task.resultJson!)),
        AlgorithmEndpoint(task.endpoint, allowLocalHttp: true),
      );
      final initial =
          _saved?.taskId == task.id &&
              _saved?.inputSha256 == binding.inputSha256
          ? _saved!.selectedTrackIds ?? result.mixStems.map((s) => s.id)
          : result.mixStems.map((s) => s.id);
      final choice = await showModalBottomSheet<VideoStemLoadChoice>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => VideoStemPicker(
          taskId: task.id,
          result: result,
          store: ref.read(algorithmStemStoreProvider),
          initialIds: initial,
        ),
      );
      if (choice != null && mounted) {
        await _loadStems(
          task,
          trackIds: choice.ids,
          localOnly: choice.localOnly,
        );
      }
    } on Object catch (e) {
      _message(_errorMessage(e, '无法读取音轨，请稍后重试'));
    } finally {
      _choosingStems = false;
    }
  }

  Future<void> _exportStems(
    AlgorithmTaskRecord task,
    LegacySeparationResult result,
  ) async {
    if (_busy || _choosingStems || !widget.enabled || widget.recordingActive) {
      return;
    }
    _choosingStems = true;
    try {
      await showVideoStemExport(
        context: context,
        taskId: task.id,
        result: result,
        store: ref.read(algorithmStemStoreProvider),
        title: widget.source.title,
      );
    } finally {
      _choosingStems = false;
    }
  }

  Widget _mixer([StateSetter? refreshSheet]) => VideoStemMixer(
    quick: widget.embedded && refreshSheet == null,
    controls: _currentSelection().activeControls,
    master: widget.controller.volume,
    supportsPan: widget.controller.supportsStemPan,
    enabled:
        widget.enabled &&
        !_busy &&
        !widget.recordingActive &&
        widget.controller.stemsLoaded,
    onMaster: (v) {
      unawaited(widget.controller.setVolume(v));
      refreshSheet?.call(() {});
    },
    onChange: (id, c) {
      setState(() {
        _volumes[id] = c.volume;
        _pans[id] = c.pan;
        c.muted ? _muted.add(id) : _muted.remove(id);
        c.solo ? _solo.add(id) : _solo.remove(id);
      });
      refreshSheet?.call(() {});
      unawaited(_applyGains());
    },
    onReset: () {
      setState(() {
        _volumes.updateAll((_, _) => 1);
        _pans.updateAll((_, _) => 0);
        _muted.clear();
        _solo.clear();
      });
      refreshSheet?.call(() {});
      unawaited(_applyGains());
    },
  );

  Widget _stemControls(AlgorithmTaskRecord task) {
    final enabled = !_busy && widget.enabled && !widget.recordingActive;
    if (widget.embedded) {
      return Column(
        key: const Key('video_stem_controls'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.controller.stemsActive)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '当前播放原声，进入分轨区间后生效',
                style: practiceText(13, color: PracticeColors.subtle),
              ),
            ),
          _mixer(),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                key: const Key('video_change_practice_stems'),
                onPressed: enabled ? () => _chooseStems(task) : null,
                child: const Text('更换音轨'),
              ),
              TextButton(
                key: const Key('video_mix_original'),
                onPressed: enabled ? _useOriginal : null,
                child: const Text('切回原声'),
              ),
              TextButton.icon(
                key: const Key('video_open_mixer'),
                onPressed: enabled ? _openMixer : null,
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('混音台'),
              ),
            ],
          ),
        ],
      );
    }
    return ExpansionTile(
      key: const Key('video_stem_controls'),
      tilePadding: EdgeInsets.zero,
      title: const Text('分轨控制'),
      subtitle: Text(
        widget.controller.stemsActive
            ? '正在播放分轨 · ${_volumes.length} 轨'
            : '当前位置播放原声 · 已载入 ${_volumes.length} 轨',
      ),
      initiallyExpanded: _mixerExpanded,
      onExpansionChanged: (value) => _mixerExpanded = value,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              key: const Key('video_change_practice_stems'),
              onPressed: enabled ? () => _chooseStems(task) : null,
              child: const Text('更换练习音轨'),
            ),
            TextButton(
              key: const Key('video_mix_original'),
              onPressed: enabled ? _useOriginal : null,
              child: const Text('切回视频原声'),
            ),
            FilledButton.tonalIcon(
              key: const Key('video_open_mixer'),
              onPressed: enabled ? _openMixer : null,
              icon: const Icon(Icons.open_in_full),
              label: const Text('打开混音台'),
            ),
          ],
        ),
        _mixer(),
      ],
    );
  }

  Future<void> _openMixer() async {
    final choose = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) => FractionallySizedBox(
            heightFactor: .85,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _mixer(refresh),
                  TextButton.icon(
                    key: const Key('video_mixer_choose_stems'),
                    onPressed:
                        _busy || !widget.enabled || widget.recordingActive
                        ? null
                        : () => Navigator.pop(context, true),
                    icon: const Icon(Icons.playlist_add_check),
                    label: const Text('选择练习音轨'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (choose == true && mounted && _rememberedTask != null) {
      await _chooseStems(_rememberedTask!);
    }
  }

  Future<void> _recoverReceipt(AlgorithmTaskRecord task) async {
    if (_busy || !widget.enabled) return;
    final id = await showDialog<String>(
      context: context,
      builder: (_) => _AnalysisValueDialog(
        title: '找回已上传任务',
        label: '服务器任务编号（job_id）',
        initial: '',
        description: '从服务器任务记录取得编号后查询，不会再次上传音频。当前接口不支持按文件自动查找任务。',
        validate: (s) {
          try {
            algorithmId(s);
            return null;
          } on FormatException {
            return '请输入有效任务编号';
          }
        },
      ),
    );
    if (id == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(algorithmTaskServiceProvider)
          .recoverWithJobId(task.id, id.trim());
    } on Object catch (e) {
      _message(_errorMessage(e, '找回失败，请检查任务编号'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmNewSubmission(AlgorithmTaskRecord task) async {
    if (_busy || !widget.enabled) return;
    final retry = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重新提交分析？'),
        content: const Text(
          '上次上传没有收到任务编号，服务器仍可能正在处理。重新提交可能产生重复任务。也可以先用服务器任务编号找回。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('仍然重新提交'),
          ),
        ],
      ),
    );
    if (retry != true || !mounted) return;
    setState(() => _operation = task.operation);
    await _submit();
  }

  Future<void> _seekVerified(VideoAnalysisBinding binding, int sourceMs) async {
    try {
      await _verify(binding);
      if (!mounted || !widget.enabled) return;
      await widget.controller.seek(Duration(milliseconds: sourceMs));
    } on Object catch (e) {
      _message(e is FormatException ? e.message : '无法定位当前视频');
    }
  }

  Future<void> _setLoopVerified(
    VideoAnalysisBinding binding,
    LoopRange range,
  ) async {
    try {
      await _verify(binding);
      if (!mounted || !widget.enabled) return;
      await widget.controller.activateLoopRange(range);
    } on Object catch (e) {
      _message(_errorMessage(e, '设置循环失败，请重试'));
    }
  }

  Future<void> _saveLoopVerified(VideoAnalysisBinding binding) async {
    try {
      await _verify(binding);
      if (mounted && widget.enabled) widget.onSaveLoop?.call();
    } on Object catch (e) {
      _message(_errorMessage(e, '无法保存练习片段'));
    }
  }

  Widget _timeline(AlgorithmTaskRecord task, VideoAnalysisBinding binding) {
    final chords = <VideoTimelineChord>[];
    if (task.operation == AlgorithmOperation.chords &&
        task.resultJson != null) {
      final result = LegacyChordResult.fromJson(
        algorithmObject(jsonDecode(task.resultJson!)),
      );
      final zero = VideoChordPlayback(result, binding).zeroMs;
      if (zero + result.duration.inMilliseconds > binding.endMs + 20) {
        if (binding.manualChordZeroMs != null) {
          throw const FormatException('人工校准超出分析区间');
        }
      }
      chords.addAll(
        result.segments.map(
          (s) => VideoTimelineChord(
            startMs: zero + s.start.inMilliseconds,
            endMs: zero + s.end.inMilliseconds,
            label: s.displayLabel,
          ),
        ),
      );
    }
    return VideoAnalysisTimeline(
      key: ValueKey('timeline_${task.id}'),
      startMs: binding.startMs,
      endMs: binding.endMs,
      waveform: binding.waveform,
      chords: chords,
      positionMs: widget.controller.position.inMilliseconds,
      loop: widget.controller.loopController.range,
      loopEnabled: widget.controller.loopController.enabled,
      enabled: widget.enabled && !_busy,
      onSeek: (ms) => unawaited(_seekVerified(binding, ms)),
      onLoop: (range) => unawaited(_setLoopVerified(binding, range)),
      onSaveLoop: widget.onSaveLoop == null
          ? null
          : () => unawaited(_saveLoopVerified(binding)),
    );
  }

  Future<void> _calibrate(AlgorithmTaskRecord task) async {
    if (_confirming) return;
    _confirming = true;
    try {
      await _showChordCalibration(task);
    } on Object catch (error) {
      _message(_errorMessage(error, '无法打开和弦校准，请重试'));
    } finally {
      _confirming = false;
    }
  }

  Future<void> _showChordCalibration(AlgorithmTaskRecord task) async {
    final binding = _binding(task);
    final result = LegacyChordResult.fromJson(
      algorithmObject(jsonDecode(task.resultJson!)),
    );
    await _verify(binding);
    if (!mounted || !widget.enabled || widget.recordingActive) return;
    await widget.controller.pause();
    if (!mounted) return;
    final playback = VideoChordPlayback(result, binding);
    final value = await showPracticeSheet<int>(
      context: context,
      title: '音画校准',
      builder: (_) => _CalibrationForm(
        initialMs: playback.zeroMs,
        positionMs: widget.controller.position.inMilliseconds,
        automatic: playback.automaticAvailable,
        firstMs: binding.startMs,
        lastMs: binding.endMs + 20 - result.duration.inMilliseconds,
      ),
    );
    if (value == null || !mounted) return;
    try {
      await _verify(binding);
      await ref
          .read(algorithmTaskRepositoryProvider)
          .updateMediaBinding(
            task.id,
            jsonEncode(binding.withChordZero(value).toJson()),
          );
    } on Object catch (e) {
      _message(e is FormatException ? e.message : '校准保存失败');
    }
  }

  Future<void> _alignFirstChordHere(AlgorithmTaskRecord task) async {
    try {
      await widget.controller.pause();
      await widget.controller.requestSnapshot();
      final binding = _binding(task);
      final result = LegacyChordResult.fromJson(
        algorithmObject(jsonDecode(task.resultJson!)),
      );
      if (result.segments.isEmpty) throw const FormatException('没有可对齐的和弦');
      final zero =
          widget.controller.position.inMilliseconds -
          result.segments.first.start.inMilliseconds;
      if (zero < binding.startMs ||
          zero + result.duration.inMilliseconds > binding.endMs + 20) {
        throw const FormatException('当前位置无法容纳完整和弦结果，请使用时间校准');
      }
      await _verify(binding);
      await ref
          .read(algorithmTaskRepositoryProvider)
          .updateMediaBinding(
            task.id,
            jsonEncode(binding.withChordZero(zero).toJson()),
          );
      _message('已将首个和弦起点对齐到当前播放位置');
    } on Object catch (e) {
      _message(_errorMessage(e, '对齐失败，请重试'));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _preparingAnalysis) {
      setState(_cancelPreparation);
    }
    if (!_foreground && _loadingStems) {
      setState(() => _cancelStemLoad('恢复已暂停，可重新选择分轨；已下载文件保留'));
    }
  }

  @override
  void dispose() {
    _downloadCancellation?.cancel();
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _expansion.dispose();
    super.dispose();
  }

  bool _isProcessing(AlgorithmTaskRecord task) => switch (task.state) {
    AlgorithmTaskState.submitting ||
    AlgorithmTaskState.queued ||
    AlgorithmTaskState.processing => true,
    _ => false,
  };

  VideoAnalysisActivity? _currentActivity() {
    VideoAnalysisActivity current(VideoAnalysisActivityStage stage) =>
        VideoAnalysisActivity(operation: _operation, stage: stage);
    if (_loadingStems) {
      return VideoAnalysisActivity(
        operation: AlgorithmOperation.separation,
        stage: _networkDownload
            ? VideoAnalysisActivityStage.downloading
            : VideoAnalysisActivityStage.loadingTracks,
      );
    }
    if (_checkingConnection) {
      return current(VideoAnalysisActivityStage.connecting);
    }
    if (_busy && _stage.isNotEmpty) {
      return current(
        _uploadingAudio
            ? VideoAnalysisActivityStage.uploading
            : VideoAnalysisActivityStage.preparing,
      );
    }

    final action = _stemAction;
    if (action != null) {
      return VideoAnalysisActivity(
        operation: AlgorithmOperation.separation,
        stage: action.choice.localOnly
            ? VideoAnalysisActivityStage.tracksDownloaded
            : _downloadInterruption ??
                  VideoAnalysisActivityStage.downloadInterrupted,
      );
    }

    VideoAnalysisActivity forTask(
      AlgorithmTaskRecord task,
      VideoAnalysisActivityStage stage,
    ) => VideoAnalysisActivity(
      operation: task.operation,
      stage: stage,
      taskId: task.id,
    );
    final running = _tasks.where(_isProcessing).firstOrNull;
    if (running != null) {
      return forTask(running, switch (running.state) {
        AlgorithmTaskState.submitting => VideoAnalysisActivityStage.uploading,
        AlgorithmTaskState.queued => VideoAnalysisActivityStage.queued,
        _ => VideoAnalysisActivityStage.analysing,
      });
    }
    final latest = _tasks
        .where((task) => _reviewTaskIds.contains(task.id))
        .firstOrNull;
    if (latest != null &&
        switch (latest.state) {
          AlgorithmTaskState.submissionUnknown ||
          AlgorithmTaskState.failed ||
          AlgorithmTaskState.unavailable ||
          AlgorithmTaskState.lost ||
          AlgorithmTaskState.invalidResult ||
          AlgorithmTaskState.authorizationRequired => true,
          _ => false,
        }) {
      return forTask(latest, VideoAnalysisActivityStage.needsAttention);
    }
    if (_serviceNotice != null) {
      return current(VideoAnalysisActivityStage.needsAttention);
    }
    final result = _tasks
        .where(
          (task) =>
              _reviewTaskIds.contains(task.id) &&
              task.state == AlgorithmTaskState.completed &&
              task.resultJson != null &&
              task.id != _rememberedTask?.id,
        )
        .firstOrNull;
    return result == null
        ? null
        : forTask(result, VideoAnalysisActivityStage.resultAvailable);
  }

  void _publishActivity(VideoAnalysisActivity? activity) {
    _pendingActivity = activity;
    if (widget.onActivityChanged == null ||
        _publishingActivity ||
        activity == _publishedActivity) {
      return;
    }
    _publishingActivity = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _publishingActivity = false;
      if (!mounted || _pendingActivity == _publishedActivity) return;
      _publishedActivity = _pendingActivity;
      widget.onActivityChanged?.call(_publishedActivity);
    });
  }

  void _focusActivity() {
    final activity = _currentActivity();
    if (activity == null) return;
    _operation = activity.operation;
    _focusedTaskId = activity.taskId;
    if (activity.stage == VideoAnalysisActivityStage.resultAvailable) {
      _reviewTaskIds.remove(activity.taskId);
    }
    _userNavigated = true;
    _open(true);
    final revision = widget.openActivityRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.openActivityRevision != revision) return;
      if (!widget.embedded) _expansion.expand();
      final target =
          _taskAnchors[activity.taskId]?.currentContext ??
          (activity.stage == VideoAnalysisActivityStage.needsAttention
              ? _serviceStatus.currentContext
              : null) ??
          _downloadStatus.currentContext;
      if (target != null) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 200),
            alignment: .1,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return ExpansionTile(
        controller: _expansion,
        title: const Text('和弦与分轨'),
        trailing: widget.controller.stemsLoaded && _rememberedTask != null
            ? IconButton(
                tooltip: '打开混音台',
                onPressed: _busy || !widget.enabled ? null : _openMixer,
                icon: const Icon(Icons.tune),
              )
            : null,
        subtitle: Text(
          _saveFailed
              ? '设置保存失败，展开可重试'
              : widget.controller.stemsLoaded
              ? '已载入分轨，展开调整音量'
              : _restoreNotice ?? '直接分析当前视频，在这里练习',
        ),
        onExpansionChanged: _open,
      );
    }
    final tasks = ref.watch(algorithmTasksProvider);
    _tasks = (tasks.asData?.value ?? [])
        .where(
          (t) =>
              t.linkedSourceId == widget.source.id &&
              t.mediaBindingJson != null,
        )
        .toList();
    _reviewTaskIds.addAll(_tasks.where(_isProcessing).map((task) => task.id));
    final activity = _currentActivity();
    _publishActivity(activity);
    final visibleTasks = _tasks
        .where((task) => task.operation == _operation)
        .take(5)
        .toList();
    final taskId = _focusedTaskId ?? activity?.taskId;
    if (taskId != null) {
      final focused = _tasks
          .where((task) => task.id == taskId && task.operation == _operation)
          .firstOrNull;
      if (focused != null && !visibleTasks.contains(focused)) {
        visibleTasks.add(focused);
      }
    }
    _taskAnchors.removeWhere(
      (id, _) => !visibleTasks.any((task) => task.id == id),
    );
    final showingStems = _operation == AlgorithmOperation.separation;
    final stemAction = showingStems ? _stemAction : null;
    final rememberedTask = _rememberedTask;
    final wide =
        widget.embedded &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final choices = widget.embedded && !showingStems
        ? ref.watch(
            chordTracksProvider((
              sourceId: widget.source.id,
              path: widget.path,
              bindingPath: widget.bindingPath,
            )),
          )
        : const <ChordTrack>[];
    final range = widget.controller.loopController.range;
    final chord =
        choices.where((t) => t.task.id == _focusedTaskId).firstOrNull ??
        (range == null
            ? null
            : choices
                  .where(
                    (t) =>
                        t.playback.binding.startMs ==
                            range.start.inMilliseconds &&
                        t.playback.binding.endMs == range.end.inMilliseconds,
                  )
                  .firstOrNull) ??
        choices.firstOrNull;
    final showProgression =
        chord != null && chord.playback.result.segments.isNotEmpty;
    final hasResult = showingStems
        ? visibleTasks.any(
            (t) =>
                t.state == AlgorithmTaskState.completed && t.resultJson != null,
          )
        : showProgression;
    final firstSeparation = showingStems && !hasResult && visibleTasks.isEmpty;
    final scope = firstSeparation
        ? _firstSeparation(range)
        : _analysisScope(stems: showingStems, hasResult: hasResult);
    final content = <Widget>[
      if (widget.embedded) ...[
        PracticeTabs(
          labels: const ['扒和弦', '分轨'],
          keys: const [Key('video_chord_tab'), Key('video_stems_tab')],
          accent: true,
          index: showingStems ? 1 : 0,
          disabled: _busy ? const {0, 1} : const {},
          onSelected: (index) => setState(() {
            _operation = index == 0
                ? AlgorithmOperation.chords
                : AlgorithmOperation.separation;
            _focusedTaskId = null;
            _userNavigated = true;
          }),
        ),
        SizedBox(height: wide ? 8 : 14),
        if (!wide || !hasResult) ...[scope, const SizedBox(height: 12)],
      ] else
        SegmentedButton<AlgorithmOperation>(
          segments: const [
            ButtonSegment(value: AlgorithmOperation.chords, label: Text('扒和弦')),
            ButtonSegment(
              value: AlgorithmOperation.separation,
              label: Text('分轨'),
            ),
          ],
          selected: {_operation},
          onSelectionChanged: _busy
              ? null
              : (values) => setState(() {
                  _operation = values.single;
                  _focusedTaskId = null;
                  _userNavigated = true;
                }),
        ),
      Column(
        key: _downloadStatus,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_busy) ...[
            Text(_stage),
            LinearProgressIndicator(value: _progress),
          ],
          if (_preparingAnalysis)
            TextButton.icon(
              key: const Key('video_cancel_analysis_preparation'),
              onPressed: () => setState(_cancelPreparation),
              icon: const Icon(Icons.close),
              label: const Text('取消本次分析'),
            ),
          if (_networkDownload && _downloadCancellation != null)
            TextButton.icon(
              key: const Key('video_pause_stem_download'),
              onPressed: () => _downloadCancellation?.cancel(),
              icon: const Icon(Icons.pause),
              label: const Text('暂停下载，保留进度'),
            ),
          if (showingStems && _downloadNotice != null)
            Semantics(liveRegion: true, child: Text(_downloadNotice!)),
          if (!_busy && stemAction != null)
            FilledButton.tonalIcon(
              key: const Key('video_continue_stem_action'),
              onPressed: !widget.enabled || widget.recordingActive
                  ? null
                  : () => _loadStems(
                      stemAction.task,
                      trackIds: stemAction.choice.ids,
                      localOnly: stemAction.choice.localOnly,
                    ),
              icon: Icon(
                stemAction.choice.localOnly ? Icons.graphic_eq : Icons.download,
              ),
              label: Text(stemAction.choice.localOnly ? '载入已下载音轨' : '继续下载所选音轨'),
            ),
        ],
      ),
      if (showingStems) ...[
        if (widget.controller.stemsLoaded &&
            rememberedTask != null &&
            _volumes.isNotEmpty)
          _stemControls(rememberedTask),
        if (_restoreNotice != null) Text(_restoreNotice!),
        if (rememberedTask != null && !widget.controller.stemsLoaded)
          TextButton(
            key: const Key('video_mix_restore'),
            onPressed: _busy || !widget.enabled
                ? null
                : () => _loadStems(rememberedTask),
            child: const Text('恢复上次分轨'),
          ),
        if (_saveFailed) ...[
          const Text('声音设置保存失败，重新打开时可能无法恢复'),
          TextButton(
            key: const Key('video_mix_retry_save'),
            onPressed: _saved == null ? null : () => _persist(_saved!),
            child: const Text('重试保存设置'),
          ),
        ],
      ],
      if (widget.embedded) ...[
        if (showProgression)
          ChordProgression(
            key: ValueKey(chord.task.id),
            playback: chord.playback,
            positionMs: widget.controller.position.inMilliseconds,
            enabled: widget.enabled && !_busy && !widget.recordingActive,
            onSeek: (ms) =>
                unawaited(_seekVerified(chord.playback.binding, ms)),
          ),
        if (wide && hasResult) ...[
          const SizedBox(height: 10),
          PracticePill(
            '分析范围',
            _busy || widget.recordingActive ? null : revealScope,
            icon: Icons.tune_rounded,
          ),
        ],
        if (!firstSeparation &&
            !hasResult &&
            visibleTasks.isEmpty &&
            !_busy &&
            _serviceNotice == null)
          PracticeSurface(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 18),
            color: const Color(0xa317142e),
            child: Column(
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  size: 30,
                  color: PracticeColors.lime,
                ),
                const SizedBox(height: 10),
                Text(
                  '跟着和弦练习',
                  style: practiceText(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '分析完成后，点按和弦可跳到对应时间，播放时会自动跟随。',
                  textAlign: TextAlign.center,
                  style: practiceText(13, color: PracticeColors.subtle),
                ),
              ],
            ),
          ),
      ] else ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('仅分析当前 A-B 区间'),
          value: _useRange,
          onChanged:
              _busy ||
                  (widget.controller.loopController.range == null && !_useRange)
              ? null
              : (v) => setState(() => _useRange = v),
        ),
        FilledButton.icon(
          key: const Key('video_analysis_submit'),
          onPressed: _busy || !widget.enabled || widget.recordingActive
              ? null
              : _submit,
          icon: const Icon(Icons.auto_awesome),
          label: Text(
            _operation == AlgorithmOperation.chords ? '分析当前视频和弦' : '分离当前视频音轨',
          ),
        ),
      ],
      if (_serviceNotice != null)
        Column(
          key: _serviceStatus,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(liveRegion: true, child: Text(_serviceNotice!)),
            TextButton(
              key: const Key('video_analysis_retry_connection'),
              onPressed: _busy ? null : _retryConnection,
              child: const Text('重试连接'),
            ),
          ],
        ),
      if (widget.embedded && visibleTasks.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 17, 0, 8),
          child: Text(
            showingStems ? '分轨记录与导出' : '波形与时间校准',
            style: practiceText(16, weight: FontWeight.w700),
          ),
        ),
      tasks.when(
        loading: () => const Text('正在读取本视频分析…'),
        error: (_, _) => const Text('分析记录读取失败，请稍后重新打开'),
        data: (_) => Column(
          children: [
            for (final task in visibleTasks)
              KeyedSubtree(
                key: _taskAnchors.putIfAbsent(task.id, GlobalKey.new),
                child: _taskCard(task),
              ),
          ],
        ),
      ),
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: content,
      );
    }
    return ExpansionTile(
      controller: _expansion,
      initiallyExpanded: true,
      title: const Text('和弦与分轨'),
      onExpansionChanged: _open,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      children: content,
    );
  }

  Widget _analysisScope({required bool stems, required bool hasResult}) {
    final range = widget.controller.loopController.range;
    final canChange =
        !_busy &&
        !_confirming &&
        !widget.recordingActive &&
        (range != null || _useRange);
    final time = _useRange && range != null
        ? songRange(range.start, range.end)
        : _useRange
        ? '请先设定 A 和 B'
        : '完整视频 · ${songTime(widget.controller.duration)}';
    final text = stems
        ? (hasResult ? '重新分轨' : '开始分轨')
        : (hasResult ? '重新分析和弦' : '开始扒和弦');
    final submit = FilledButton(
      key: const Key('video_analysis_submit'),
      style: FilledButton.styleFrom(
        foregroundColor: PracticeColors.paper,
        backgroundColor: hasResult
            ? PracticeColors.glass
            : PracticeColors.violet,
        side: const BorderSide(color: PracticeColors.outline),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(82, 38),
      ),
      onPressed: _busy || !widget.enabled || widget.recordingActive
          ? null
          : _submit,
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(text)),
    );
    return PracticeSurface(
      color: const Color(0x9c17142e),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: LayoutBuilder(
        builder: (context, box) {
          final narrow =
              box.maxWidth < 284 ||
              MediaQuery.textScalerOf(context).scale(14) > 19;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '仅分析 A–B',
                          style: practiceText(15, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          time,
                          style: practiceText(12, color: PracticeColors.subtle),
                        ),
                      ],
                    ),
                  ),
                  Tooltip(
                    message: range == null ? '在循环工具中设置 A、B 点' : '只上传选定区间的音频',
                    child: Switch(
                      key: const Key('video_analysis_range'),
                      value: _useRange,
                      onChanged: canChange
                          ? (v) => setState(() => _useRange = v)
                          : null,
                    ),
                  ),
                  if (!narrow) ...[const SizedBox(width: 7), submit],
                ],
              ),
              if (narrow) submit,
            ],
          );
        },
      ),
    );
  }

  Widget _firstSeparation(LoopRange? range) {
    final blocked =
        _busy || _confirming || !widget.enabled || widget.recordingActive;
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final selected = _useRange && range != null;
    final selectedLabel = selected
        ? songRange(range.start, range.end)
        : range == null
        ? '整首 · ${songTime(widget.controller.duration)}，可在循环中设定 A、B 点'
        : '整首 · ${songTime(widget.controller.duration)}';
    return PracticeSurface(
      padding: EdgeInsets.all(wide ? 12 : 20),
      color: const Color(0xbe19152e),
      radius: 30,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!wide) ...[
            Text('分离音轨', style: practiceText(20, weight: FontWeight.w700)),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Text('范围', style: practiceText(16, weight: FontWeight.w600)),
              const SizedBox(width: 18),
              Expanded(
                child: PracticeTabs(
                  labels: const ['整首', 'A–B'],
                  keys: const [
                    Key('video_analysis_whole'),
                    Key('video_analysis_range'),
                  ],
                  index: selected ? 1 : 0,
                  disabled: blocked
                      ? const {0, 1}
                      : range == null
                      ? const {1}
                      : const {},
                  onSelected: (i) => setState(() => _useRange = i == 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            selectedLabel,
            style: practiceText(13, color: PracticeColors.subtle),
          ),
          if (!wide) const Divider(height: 32) else const SizedBox(height: 8),
          PracticePill(
            '开始分轨',
            blocked
                ? null
                : () {
                    // A cleared loop must not silently turn a partial upload into a full one.
                    if (_useRange && !selected) {
                      setState(() => _useRange = false);
                      _message('A–B 区间已清除，请确认范围后再开始');
                      return;
                    }
                    _submit();
                  },
            key: const Key('video_analysis_submit'),
            height: wide ? 42 : 52,
            fontSize: 16,
            color: const Color(0xe624292b),
            arrow: true,
          ),
        ],
      ),
    );
  }

  /// Scope is an independent draft. Dismissing never scrolls the mixer or uploads.
  Future<void> revealScope() async {
    if (_busy || _confirming || widget.recordingActive || !widget.enabled) {
      return;
    }
    final operation = _operation;
    final source = widget.source.id;
    final path = widget.path;
    final range = widget.controller.loopController.range;
    final duration = widget.controller.duration;
    final stems = operation == AlgorithmOperation.separation;
    final hasResult = _tasks.any(
      (t) =>
          t.operation == operation &&
          t.state == AlgorithmTaskState.completed &&
          t.resultJson != null,
    );
    var onlyRange = _useRange && range != null;
    final approve = await showPracticeSheet<bool>(
      context: context,
      maxWidth: 352,
      title: '分析范围',
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '仅分析 A–B',
                    style: practiceText(16, weight: FontWeight.w600),
                  ),
                ),
                Switch(
                  key: const Key('practice_scope_range'),
                  value: onlyRange,
                  onChanged: range == null
                      ? null
                      : (v) => update(() => onlyRange = v),
                ),
              ],
            ),
            Text(
              onlyRange && range != null
                  ? songRange(range.start, range.end)
                  : range == null
                  ? '整首 · ${songTime(duration)}，请先在循环中设置 A、B 点'
                  : '整首 · ${songTime(duration)}',
              style: practiceText(14, color: PracticeColors.subtle),
            ),
            const Divider(height: 36),
            PracticePill(
              stems
                  ? (hasResult ? '重新分轨' : '开始分轨')
                  : (hasResult ? '重新分析和弦' : '开始扒和弦'),
              () => Navigator.pop(sheet, onlyRange),
              key: const Key('practice_scope_submit'),
              height: 44,
              fontSize: 16,
            ),
          ],
        ),
      ),
    );
    if (approve == null ||
        !mounted ||
        operation != _operation ||
        source != widget.source.id ||
        path != widget.path) {
      return;
    }
    final live = widget.controller.loopController.range;
    if (approve &&
        (live == null ||
            live.start != range?.start ||
            live.end != range?.end)) {
      _message('练习区间已改变，请重新确认分析范围');
      return;
    }
    setState(() => _useRange = approve);
    await _submit();
  }

  Widget _taskCard(AlgorithmTaskRecord task) {
    try {
      final binding = _binding(task);
      final separation =
          task.operation == AlgorithmOperation.separation &&
              task.resultJson != null
          ? LegacySeparationResult.fromJson(
              algorithmObject(jsonDecode(task.resultJson!)),
              AlgorithmEndpoint(task.endpoint, allowLocalHttp: true),
            )
          : null;
      final expired =
          separation != null &&
          !DateTime.now().toUtc().isBefore(separation.expiresAt);
      if (!binding.matches(
        widget.source.id,
        widget.bindingPath ?? widget.path,
        File(widget.path).statSync(),
      )) {
        return const Text('视频文件版本已变化，请重新分析；旧结果不会应用到新视频。');
      }
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_time(binding.startMs)}–${_time(binding.endMs)} · ${task.operation == AlgorithmOperation.chords ? '和弦' : '音轨'}',
              ),
              if (_loadedTaskId == task.id && widget.controller.stemsLoaded)
                const Text('当前使用的分轨'),
              if (binding.waveform.isNotEmpty) _timeline(task, binding),
              Text(task.message ?? task.state.name),
              if (task.operation == AlgorithmOperation.separation &&
                  task.shouldPoll)
                Text(
                  task.state == AlgorithmTaskState.queued
                      ? '等待服务器开始分轨；现在还没有下载音轨。'
                      : '服务器正在处理分轨 · 任务用时 ${DateTime.now().toUtc().difference(task.createdAt).inSeconds.clamp(0, 86400)} 秒。音频越长通常越耗时；结果就绪后才开始下载。',
                ),
              if (task.state == AlgorithmTaskState.submissionUnknown &&
                  task.remoteJobId == null)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: _busy || !widget.enabled
                          ? null
                          : () => _recoverReceipt(task),
                      child: const Text('用任务编号找回'),
                    ),
                    TextButton(
                      onPressed: _busy || !widget.enabled
                          ? null
                          : () => _confirmNewSubmission(task),
                      child: const Text('重新提交…'),
                    ),
                  ],
                ),
              if (task.shouldPoll)
                LinearProgressIndicator(
                  value: task.progress == null ? null : task.progress! / 100,
                ),
              if (task.resultJson != null &&
                  task.operation == AlgorithmOperation.chords)
                ..._chords(task),
              if (separation != null)
                Text(
                  '已分离：${separation.stems.map((s) => s.displayName).join('、')}。载入后可调节音量、静音、独奏及左右声像；合成伴奏不与原分轨重复叠加。',
                ),
              if (separation?.processing != null)
                SeparationProcessingDetails(info: separation!.processing!),
              if (separation != null && !expired)
                TextButton(
                  onPressed: _busy || !widget.enabled || widget.recordingActive
                      ? null
                      : () => _loadStems(task),
                  child: const Text('在当前视频中使用分轨'),
                ),
              if (separation != null)
                TextButton.icon(
                  key: Key('video_choose_stems_${task.id}'),
                  onPressed: _busy || !widget.enabled || widget.recordingActive
                      ? null
                      : () => _chooseStems(task),
                  icon: const Icon(Icons.playlist_add_check),
                  label: Text(expired ? '选择本机音轨' : '选择音轨与下载'),
                ),
              if (separation != null)
                TextButton.icon(
                  key: Key('video_export_stems_${task.id}'),
                  onPressed: _busy || !widget.enabled || widget.recordingActive
                      ? null
                      : () => _exportStems(task, separation),
                  icon: const Icon(Icons.save_alt),
                  label: const Text('导出音轨'),
                ),
              if (task.remoteJobId != null && task.resultJson == null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => ref
                            .read(algorithmTaskServiceProvider)
                            .refresh(task.id, force: true),
                  child: const Text('重新查询'),
                ),
            ],
          ),
        ),
      );
    } on Object {
      return const Text('本视频分析记录需要更新，请重新分析');
    }
  }

  List<Widget> _chords(AlgorithmTaskRecord task) {
    final result = LegacyChordResult.fromJson(
      algorithmObject(jsonDecode(task.resultJson!)),
    );
    final binding = _binding(task);
    final playback = VideoChordPlayback(result, binding);
    final position = widget.controller.position.inMilliseconds;
    final current = playback.current(position);
    final next = playback.next(position);
    return [
      if (result.keyEstimate.isNotEmpty) Text('调性参考：${result.keyEstimate}'),
      if (result.hasTailTimingDifference && !playback.automatic)
        const Text('结尾时长有轻微差异，保留原始和弦时间；可对照音频校准。'),
      Text(
        '当前：${current?.displayLabel ?? '—'}   下一个：${next?.displayLabel ?? '—'} · ${playback.alignmentLabel}',
      ),
      TextButton(
        onPressed: _busy || !widget.enabled ? null : () => _calibrate(task),
        child: Text(
          playback.manual
              ? '调整人工校准'
              : playback.automatic
              ? '微调和弦时间'
              : '与视频时间校准',
        ),
      ),
      if (playback.manual && playback.automaticAvailable)
        TextButton(
          key: Key('video_restore_auto_alignment_${task.id}'),
          onPressed: _busy || !widget.enabled
              ? null
              : () async {
                  try {
                    await _verify(binding);
                    await ref
                        .read(algorithmTaskRepositoryProvider)
                        .updateMediaBinding(
                          task.id,
                          jsonEncode(binding.withChordZero(null).toJson()),
                        );
                  } on Object {
                    _message('自动对齐恢复失败，请重试');
                  }
                },
          child: const Text('恢复自动对齐'),
        ),
      if (result.segments.isNotEmpty)
        TextButton(
          onPressed: _busy || !widget.enabled
              ? null
              : () => _alignFirstChordHere(task),
          child: const Text('将首个和弦起点对齐到当前位置'),
        ),
    ];
  }
}

String _time(int ms) =>
    '${ms ~/ 60000}:${((ms ~/ 1000) % 60).toString().padLeft(2, '0')}.${(ms % 1000).toString().padLeft(3, '0')}';
String _bytes(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).toStringAsFixed(0)} KB';
String _errorMessage(Object error, String fallback) {
  if (error is AlgorithmApiError) return error.message;
  if (error is FormatException) return error.message;
  if (error is PlatformException && error.message != null) {
    return error.message!;
  }
  return fallback;
}

class _CalibrationForm extends StatefulWidget {
  const _CalibrationForm({
    required this.initialMs,
    required this.positionMs,
    required this.firstMs,
    required this.lastMs,
    required this.automatic,
  });

  final int initialMs, positionMs, firstMs, lastMs;
  final bool automatic;
  @override
  State<_CalibrationForm> createState() => _CalibrationFormState();
}

class _CalibrationFormState extends State<_CalibrationForm> {
  late final _controller = TextEditingController(
    text: (widget.initialMs / 1000).toStringAsFixed(3),
  );
  final _form = GlobalKey<FormState>();

  void _confirm() {
    if (_form.currentState!.validate()) {
      final ms = (double.parse(_controller.text.trim()) * 1000).round();
      Navigator.pop(context, ms);
    }
  }

  String? _validate(String? input) {
    final text = input?.trim() ?? '';
    if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(text)) return '请输入秒数，最多三位小数';
    final seconds = double.tryParse(text);
    if (seconds == null || !seconds.isFinite) return '请输入有效秒数';
    if (widget.lastMs < widget.firstMs) return '此次识别结果超出分析区间，请重新分析';
    if (seconds > widget.lastMs / 1000 ||
        (seconds * 1000).round() < widget.firstMs) {
      return '可选范围 ${(widget.firstMs / 1000).toStringAsFixed(3)} – ${(widget.lastMs / 1000).toStringAsFixed(3)} 秒';
    }
    return null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('分析起点对应的视频位置', style: practiceText(16, weight: FontWeight.w600)),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('chord_alignment_seconds'),
          controller: _controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: _validate,
          onFieldSubmitted: (_) => _confirm(),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xbd191922),
            suffixText: '秒',
            errorMaxLines: 3,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(26),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '当前视频位置  ${_time(widget.positionMs)}',
          style: practiceText(13, color: PracticeColors.pale),
        ),
        const SizedBox(height: 6),
        Text(
          widget.automatic ? '基于自动对齐微调，识别结果不变。' : '旧结果缺少静音裁剪信息，请先确认起点。',
          style: practiceText(12, color: PracticeColors.subtle),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: PracticePill(
                '取消',
                () => Navigator.pop(context),
                height: 42,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PracticePill(
                '确认',
                _confirm,
                arrow: true,
                color: const Color(0xff202726),
                height: 42,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _AnalysisValueDialog extends StatefulWidget {
  const _AnalysisValueDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.validate,
    this.description,
  });
  final String title, label, initial;
  final String? description;
  final String? Function(String) validate;
  @override
  State<_AnalysisValueDialog> createState() => _AnalysisValueDialogState();
}

class _AnalysisValueDialogState extends State<_AnalysisValueDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.description != null) Text(widget.description!),
          TextFormField(
            controller: _controller,
            decoration: InputDecoration(labelText: widget.label),
            validator: (s) => widget.validate(s?.trim() ?? ''),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _controller.text.trim());
          }
        },
        child: const Text('确认'),
      ),
    ],
  );
}
