import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../../media/playback/local_video_playback_controller.dart';
import '../../media/playback/loop_controller.dart';
import '../plans/application/practice_player_session_tracker.dart';
import '../plans/practice_plan_providers.dart';
import '../recordings/presentation/practice_recording_panel.dart';
import '../recordings/practice_recording_providers.dart';
import 'presentation/fullscreen_controls_visibility.dart';
import 'presentation/fullscreen_local_video_controls.dart';
import 'presentation/fullscreen_practice_actions.dart';
import 'widgets/chord_track_provider.dart';
import 'widgets/local_practice_frame.dart';
import 'widgets/video_analysis_panel.dart';
import 'widgets/video_analysis_activity.dart';
import 'widgets/practice_workspace.dart';
import 'widgets/precise_playback_speed_control.dart';
import 'widgets/video_chord_playback_strip.dart';
import '../audio_tools/domain/legacy_algorithm_models.dart';
import '../audio_tools/domain/algorithm_task.dart';
import '../segments/practice_segment_providers.dart';
import '../segments/presentation/practice_segment_editor_sheet.dart';
import '../segments/presentation/practice_segment_timecode.dart';
import 'application/practice_resume.dart';
import 'practice_resume_providers.dart';

class LocalVideoPlayerScreen extends ConsumerStatefulWidget {
  const LocalVideoPlayerScreen({
    required this.source,
    this.initialSegment,
    this.planId,
    this.defaultPlaybackSpeed = 1.0,
    this.openAudio = false,
    this.resumeBookmark,
    this.resumeSegment,
    super.key,
  });

  final PracticeSource source;
  final bool openAudio;
  final PracticeSegment? initialSegment;
  final String? planId;
  final double defaultPlaybackSpeed;
  final PracticeResumeBookmark? resumeBookmark;
  final PracticeSegment? resumeSegment;

  @override
  ConsumerState<LocalVideoPlayerScreen> createState() =>
      _LocalVideoPlayerScreenState();
}

class _LocalVideoPlayerScreenState extends ConsumerState<LocalVideoPlayerScreen>
    with WidgetsBindingObserver {
  LocalVideoPlaybackController? _controller;
  late final PracticePlayerSessionTracker _sessionRecorder;
  late final PracticeResumeBinding _resume;
  final _analysisPanelKey = GlobalKey<VideoAnalysisPanelState>();
  final _analysisActivity = ValueNotifier<VideoAnalysisActivity?>(null);
  bool _didApplyInitialPlaybackState = false;
  bool _resumeReady = false;
  bool _hasPlayed = false;
  bool _isFullscreen = false;
  Orientation? _lockedOrientation;
  bool _fullscreenTransitionInProgress = false;
  bool _restorePortraitAfterFullscreen = false;
  bool _recordingWorkflowActive = false;
  bool _restoreMixAfterRecording = false;
  bool _restoringRecordingMix = false;
  bool _chordsExpanded = true;
  AlgorithmOperation? _requestedAnalysis;
  AlgorithmTaskRecord? _requestedChordCalibration;
  int _analysisRevision = 0;
  int _analysisActivityRevision = 0;
  int _workspaceIndex = 0;
  String? get _videoPath {
    final uri = widget.source.canonicalUri;
    if (uri == null || uri.scheme != 'file') return null;
    try {
      return uri.toFilePath();
    } on UnsupportedError {
      return null;
    }
  }

  bool get _showAnalysis => kDebugMode && Platform.isAndroid;

  void _toggleChordDisplay() =>
      setState(() => _chordsExpanded = !_chordsExpanded);

  void _openAnalysis(
    AlgorithmOperation operation, {
    AlgorithmTaskRecord? calibrate,
  }) {
    setState(() {
      _workspaceIndex = 1;
      _requestedAnalysis = operation;
      _requestedChordCalibration = calibrate;
      _analysisRevision++;
    });
  }

  Future<void> _showAnalysisActivity() async {
    if (_recordingWorkflowActive) return;
    if (_isFullscreen) await _toggleFullscreen();
    if (!mounted || _isFullscreen) return;
    setState(() {
      _workspaceIndex = 1;
      _analysisActivityRevision++;
    });
  }

  void _recordingWorkflowChanged(bool active) {
    if (!mounted || _recordingWorkflowActive == active) return;
    final controller = _controller;
    final switchingToOriginal = active && controller?.stemsLoaded == true;
    setState(() {
      _recordingWorkflowActive = active;
      if (switchingToOriginal) _restoreMixAfterRecording = true;
    });
    if (switchingToOriginal) {
      unawaited(controller!.clearStems().catchError((Object _) {}));
    }
  }

  Future<void> _restoreRecordingMix() async {
    final panel = _analysisPanelKey.currentState;
    if (panel == null || _restoringRecordingMix || _recordingWorkflowActive) {
      return;
    }
    setState(() => _restoringRecordingMix = true);
    String? error;
    try {
      error = await panel.restoreMixAfterRecording();
    } on Object {
      error = '暂时无法恢复伴奏，请重试。';
    }
    if (!mounted) return;
    setState(() {
      _restoringRecordingMix = false;
      if (error == null) _restoreMixAfterRecording = false;
    });
    _showMessage(error ?? '已恢复刚才的伴奏');
  }

  @override
  void initState() {
    super.initState();
    if (widget.openAudio && _showAnalysis) {
      _workspaceIndex = 1;
      _requestedAnalysis = AlgorithmOperation.chords;
      _analysisRevision++;
    }
    _sessionRecorder = PracticePlayerSessionTracker(
      ref.read(practiceSessionServiceProvider),
      sourceId: widget.source.id,
      planId: widget.planId,
      initialSegment: widget.initialSegment,
    );
    _resume = PracticeResumeBinding(
      ref.read(practiceResumeProvider.notifier),
      sourceId: widget.source.id,
      initialSegment: widget.initialSegment,
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sessionRecorder.resume();
    } else {
      _sessionRecorder.suspend();
      unawaited(_resume.checkpoint());
      unawaited(_checkpointSession());
      unawaited(_controller?.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _analysisActivity.dispose();
    final controller = _controller;
    _trackPlayback();
    unawaited(_resume.checkpoint());
    controller?.removeListener(_applyInitialPlaybackStateWhenReady);
    controller?.removeListener(_trackPlayback);
    controller?.dispose();
    unawaited(_finishSession());
    if (_lockedOrientation != null ||
        _isFullscreen ||
        _fullscreenTransitionInProgress ||
        _restorePortraitAfterFullscreen) {
      _lockedOrientation = null;
      unawaited(_restoreSystemChrome());
    }
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final previous = _controller;
    _trackPlayback();
    previous?.removeListener(_applyInitialPlaybackStateWhenReady);
    previous?.removeListener(_trackPlayback);
    previous?.dispose();

    final controller = LocalVideoPlaybackController(
      MethodChannelLocalVideoPlayerBridge(viewId),
    );
    controller.addListener(_applyInitialPlaybackStateWhenReady);
    controller.addListener(_trackPlayback);
    setState(() {
      _controller = controller;
      _hasPlayed = false;
    });
    unawaited(controller.requestSnapshot());
  }

  void _trackPlayback({bool resumeBaseline = false}) {
    final controller = _controller;
    if (controller == null) return;
    if (controller.isPlaying || controller.position > Duration.zero) {
      _hasPlayed = true;
    }
    _sessionRecorder.observe(
      isPlaying:
          (widget.resumeBookmark == null || _resumeReady) &&
          controller.isPlaying,
      loop: controller.loopController,
    );
    if (!_resumeReady || !controller.isReady) return;
    _resume.observe(
      position: controller.position,
      duration: controller.duration,
      speed: controller.speed,
      isPlaying: controller.isPlaying,
      loop: controller.loopController,
      planId: _sessionRecorder.activePlanId,
      initial: resumeBaseline,
    );
  }

  void _selectSegment(PracticeSegment segment) {
    _sessionRecorder.selectSegment(segment);
    _resume.selectSegment(segment);
  }

  Future<void> _finishSession() async {
    try {
      await _sessionRecorder.finish();
    } on Object {
      // Playback teardown must never trap the user on the player route.
    }
  }

  Future<void> _checkpointSession() async {
    try {
      await _sessionRecorder.checkpoint();
    } on Object {
      // A failed recovery snapshot must not interrupt lifecycle handling.
    }
  }

  void _applyInitialPlaybackStateWhenReady() {
    final segment = widget.initialSegment;
    final controller = _controller;
    if (_didApplyInitialPlaybackState ||
        controller == null ||
        !controller.isReady ||
        ((segment != null || widget.resumeBookmark != null) &&
            controller.duration <= Duration.zero)) {
      return;
    }
    _didApplyInitialPlaybackState = true;
    unawaited(_applyInitialPlaybackState(controller, segment));
  }

  Future<void> _applyInitialPlaybackState(
    LocalVideoPlaybackController controller,
    PracticeSegment? segment,
  ) async {
    try {
      if (widget.resumeBookmark case final bookmark?) {
        if (widget.resumeSegment case final selected?) _selectSegment(selected);
        await controller.pause();
        bookmark.applyLoop(controller.loopController, controller.duration);
        await controller.seek(bookmark.positionFor(controller.duration));
        await controller.setSpeed(bookmark.speed);
        return;
      }
      if (segment != null) {
        await controller.activateLoopRange(
          LoopRange(start: segment.start, end: segment.end),
        );
      }
      await controller.setSpeed(
        segment?.preferredSpeed ?? widget.defaultPlaybackSpeed,
      );
    } on Object {
      if (mounted) _showMessage('无法应用初始练习设置');
    } finally {
      if (mounted && identical(_controller, controller)) {
        _resumeReady = true;
        _trackPlayback(resumeBaseline: true);
      }
    }
  }

  Future<void> _rotateWorkspace() async {
    if (_fullscreenTransitionInProgress || _isFullscreen) return;
    _lockedOrientation =
        MediaQuery.orientationOf(context) == Orientation.landscape
        ? Orientation.portrait
        : Orientation.landscape;
    await SystemChrome.setPreferredOrientations(
      _lockedOrientation == Orientation.portrait
          ? const [DeviceOrientation.portraitUp]
          : const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ],
    );
    if (!mounted) await _restoreSystemChrome();
  }

  Future<void> _toggleFullscreen() async {
    if (_fullscreenTransitionInProgress) return;
    if (!_isFullscreen && _recordingWorkflowActive) {
      _showMessage('请先结束或保存当前录音，再进入全屏');
      return;
    }
    _fullscreenTransitionInProgress = true;
    final next = !_isFullscreen;
    try {
      if (next) {
        _restorePortraitAfterFullscreen = false;
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        if (!mounted) {
          await _restoreSystemChrome();
          return;
        }
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        await _restoreSystemChrome(
          restorePortrait: _restorePortraitAfterFullscreen,
        );
      }
      if (!mounted) {
        await _restoreSystemChrome();
        return;
      }
      setState(() => _isFullscreen = next);
    } finally {
      _fullscreenTransitionInProgress = false;
    }
  }

  Future<void> _restoreSystemChrome({bool restorePortrait = false}) async {
    await SystemChrome.setPreferredOrientations(
      mounted && _lockedOrientation == Orientation.landscape
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : restorePortrait ||
                mounted && _lockedOrientation == Orientation.portrait
          ? const [DeviceOrientation.portraitUp]
          : const [],
    );
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _saveCurrentLoop() async {
    final controller = _controller;
    final range = controller?.loopController.range;
    if (controller == null || range == null) return;
    await controller.pause();
    if (!mounted) return;
    final value = await showPracticeSegmentEditorSheet(
      context: context,
      mode: PracticeSegmentEditorMode.create,
      initialValue: PracticeSegmentEditorResult(
        title:
            '片段 ${formatPracticeTimecode(range.start)}–${formatPracticeTimecode(range.end)}',
        start: range.start,
        end: range.end,
        preferredSpeed: controller.speed,
      ),
    );
    if (value == null || !mounted) return;

    try {
      final created = await ref
          .read(practiceSegmentServiceProvider)
          .create(
            sourceId: widget.source.id,
            title: value.title,
            start: value.start,
            end: value.end,
            note: value.note,
            preferredSpeed: value.preferredSpeed,
            sourceDuration: controller.duration,
          );
      _selectSegment(created);
      await controller.activateLoopRange(
        LoopRange(start: created.start, end: created.end),
      );
      await controller.setSpeed(created.preferredSpeed);
      if (mounted) _showMessage('片段已保存并应用');
    } on FormatException catch (error) {
      if (mounted) _showMessage(error.message);
    } on Object {
      if (mounted) _showMessage('保存片段失败，请稍后重试');
    }
  }

  Future<void> _activateSegment(
    PracticeSegment segment, {
    bool play = false,
  }) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      _selectSegment(segment);
      await controller.activateLoopRange(
        LoopRange(start: segment.start, end: segment.end),
      );
      await controller.setSpeed(segment.preferredSpeed);
      if (play && mounted) await controller.play();
      // The segment panel already highlights the active row and its speed.
      if (mounted && _workspaceIndex != 3) {
        _showMessage(
          '已切换到「${segment.title}」 · '
          '${_formatSpeed(segment.preferredSpeed)}x',
        );
      }
    } on Object {
      if (mounted) _showMessage('无法打开这个片段');
    }
  }

  Future<void> _editSegment(PracticeSegment segment) async {
    final controller = _controller;
    if (controller == null) return;
    await controller.pause();
    if (!mounted) return;
    final value = await showPracticeSegmentEditorSheet(
      context: context,
      mode: PracticeSegmentEditorMode.edit,
      initialValue: PracticeSegmentEditorResult(
        title: segment.title,
        start: segment.start,
        end: segment.end,
        note: segment.note,
        preferredSpeed: segment.preferredSpeed,
      ),
    );
    if (value == null || !mounted) return;

    try {
      final updated = await ref
          .read(practiceSegmentServiceProvider)
          .update(
            segment,
            title: value.title,
            start: value.start,
            end: value.end,
            note: value.note,
            preferredSpeed: value.preferredSpeed,
            sourceDuration: controller.duration,
          );
      _selectSegment(updated);
      await controller.activateLoopRange(
        LoopRange(start: updated.start, end: updated.end),
      );
      await controller.setSpeed(updated.preferredSpeed);
      if (mounted) _showMessage('已更新「${value.title}」');
    } on FormatException catch (error) {
      if (mounted) _showMessage(error.message);
    } on Object {
      if (mounted) _showMessage('更新片段失败，请稍后重试');
    }
  }

  Future<void> _deleteSegment(PracticeSegment segment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除练习片段？'),
        content: Text('「${segment.title}」将从这个练习中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final activeRange = _controller?.loopController.range;
      final wasActive =
          activeRange?.start == segment.start &&
          activeRange?.end == segment.end;
      await ref.read(practiceSegmentServiceProvider).delete(segment);
      if (wasActive) _controller?.clearLoop();
      if (mounted) _showMessage('已删除「${segment.title}」');
    } on Object {
      if (mounted) _showMessage('删除片段失败，请稍后重试');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _preparePerformance() async {
    if (_recordingWorkflowActive || _controller?.isReady != true) return;
    try {
      await _controller!.pause();
      if (_controller!.isPlaying) throw StateError('视频尚未暂停');
      _trackPlayback();
      await _sessionRecorder.checkpoint();
      if (!mounted) return;
      await context.push(
        Uri(
          path: '/performance/prepare',
          queryParameters: {'sourceId': widget.source.id},
        ).toString(),
      );
    } on Object {
      if (mounted) _showMessage('暂时无法进入伴奏准备，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = _videoPath;
    final supported = Platform.isAndroid;
    final hasVideo = path != null && File(path).existsSync();
    if (!supported || !hasVideo) {
      return _LocalVideoUnavailableView(
        title: widget.source.title,
        message: !supported
            ? '本地视频播放当前先在 Android 版本开放。'
            : '找不到这个视频文件。它可能已被系统清理或从应用目录移除。',
      );
    }

    final segments = ref.watch(practiceSegmentsProvider(widget.source.id));
    final hasDraft =
        ref
            .watch(practiceRecordingDraftForSourceProvider(widget.source.id))
            .asData
            ?.value !=
        null;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pathForAnalysis = _showAnalysis ? path : null;
    final tracks = pathForAnalysis == null
        ? const <ChordTrack>[]
        : ref.watch(
            chordTracksProvider((
              sourceId: widget.source.id,
              path: pathForAnalysis,
              bindingPath: null,
            )),
          );
    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) unawaited(_toggleFullscreen());
      },
      child: LocalPracticeFrame(
        title: widget.source.title,
        fullscreen: _isFullscreen,
        recording: _recordingWorkflowActive,
        controller: _controller,
        selectedSection: _workspaceIndex == 1 && !_showAnalysis
            ? 0
            : _workspaceIndex,
        openToolsRevision: _analysisActivityRevision + _analysisRevision,
        chordsExpanded: _chordsExpanded,
        tracks: tracks,
        segments: segments.asData?.value ?? const [],
        onActivateSegment: (segment) => unawaited(_activateSegment(segment)),
        onRotate: _rotateWorkspace,
        onScope: _showAnalysis
            ? () => _analysisPanelKey.currentState?.revealScope()
            : null,
        actions: [
          if (hasDraft && _workspaceIndex != 2)
            IconButton(
              tooltip: '录音草稿',
              onPressed: () => setState(() => _workspaceIndex = 2),
              icon: const Icon(Icons.mic_rounded, color: Color(0xff93ff87)),
            ),
          if (_showAnalysis)
            AnimatedBuilder(
              animation: _controller ?? kAlwaysCompleteAnimation,
              builder: (context, _) => IconButton(
                key: const Key('local_video_performance'),
                constraints: const BoxConstraints.tightFor(
                  width: 38,
                  height: 42,
                ),
                padding: EdgeInsets.zero,
                tooltip: '去演奏，准备伴奏',
                onPressed:
                    _recordingWorkflowActive || _controller?.isReady != true
                    ? null
                    : _preparePerformance,
                icon: const Icon(Icons.headphones),
              ),
            ),
          if (_showAnalysis)
            AnimatedBuilder(
              animation: _controller ?? kAlwaysCompleteAnimation,
              builder: (context, _) => PopupMenuButton<AlgorithmOperation>(
                key: const Key('local_video_analysis_menu'),
                tooltip: '当前视频的和弦与分轨',
                enabled:
                    !_recordingWorkflowActive && _controller?.isReady == true,
                icon: const Icon(Icons.auto_awesome, size: 20),
                padding: EdgeInsets.zero,
                onSelected: _openAnalysis,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: AlgorithmOperation.chords,
                    child: Text('扒和弦'),
                  ),
                  PopupMenuItem(
                    value: AlgorithmOperation.separation,
                    child: Text('分离音轨'),
                  ),
                ],
              ),
            ),
        ],
        video: SizedBox(
          key: const ValueKey('local_video_surface_container'),
          width: double.infinity,
          child: AnimatedBuilder(
            animation: _controller ?? kAlwaysCompleteAnimation,
            child: ColoredBox(
              color: Colors.black,
              child: AndroidView(
                key: ValueKey('local_video_${widget.source.id}'),
                viewType: 'com.guitarpal/local_video_player',
                creationParams: {'path': path},
                creationParamsCodec: const StandardMessageCodec(),
                onPlatformViewCreated: _onPlatformViewCreated,
              ),
            ),
            builder: (context, videoSurface) {
              final controller = _controller;
              return FullscreenControlsVisibility(
                enabled: _isFullscreen,
                isPlaying: controller?.isPlaying ?? false,
                controls: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!_isFullscreen && !_recordingWorkflowActive)
                      PracticeVideoCue(
                        controller: controller,
                        initial: !_hasPlayed,
                        segmentTitle: widget.initialSegment?.title,
                      ),
                    if (_isFullscreen && controller != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 12,
                        child: SafeArea(
                          minimum: const EdgeInsets.symmetric(horizontal: 24),
                          child: _FullscreenTransport(
                            controller: controller,
                            segments: segments.asData?.value ?? const [],
                            onActivateSegment: (segment) =>
                                unawaited(_activateSegment(segment)),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: IconButton.filledTonal(
                        key: const Key('local_video_fullscreen'),
                        tooltip: _isFullscreen ? '退出全屏' : '全屏',
                        onPressed: _isFullscreen || !_recordingWorkflowActive
                            ? _toggleFullscreen
                            : null,
                        icon: Icon(
                          _isFullscreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                        ),
                      ),
                    ),
                  ],
                ),
                child: videoSurface!,
              );
            },
          ),
        ),
        fullscreenOverlay: _showAnalysis && _isFullscreen && _controller != null
            ? Positioned(
                top: 0,
                left: 0,
                right: 64,
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      VideoChordPlaybackStrip(
                        sourceId: widget.source.id,
                        path: path,
                        bindingPath: null,
                        controller: _controller!,
                        compact: true,
                        expanded: _chordsExpanded,
                        onToggleExpanded: _toggleChordDisplay,
                        enabled: !_recordingWorkflowActive,
                        onCalibrate: (task) async {
                          await _toggleFullscreen();
                          if (mounted) {
                            _openAnalysis(
                              AlgorithmOperation.chords,
                              calibrate: task,
                            );
                          }
                        },
                      ),
                      ValueListenableBuilder<VideoAnalysisActivity?>(
                        valueListenable: _analysisActivity,
                        builder: (context, activity, _) => activity == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: FilledButton.tonalIcon(
                                  key: const Key(
                                    'fullscreen_analysis_activity',
                                  ),
                                  onPressed: _showAnalysisActivity,
                                  icon: const Icon(Icons.graphic_eq_rounded),
                                  label: Text(activity.label),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              )
            : null,
        board: pathForAnalysis == null || _controller == null
            ? null
            : (mode, preview, fingering) => VideoChordPlaybackStrip(
                sourceId: widget.source.id,
                path: pathForAnalysis,
                bindingPath: null,
                controller: _controller!,
                layout: mode,
                segmentTitle: segments.asData?.value
                    .where(
                      (segment) =>
                          segment.start == _controller!.loopController.start &&
                          segment.end == _controller!.loopController.end,
                    )
                    .firstOrNull
                    ?.title,
                onTogglePreview: preview,
                onFingering: fingering,
                enabled: !_recordingWorkflowActive,
                expanded: fingering != null || _chordsExpanded,
                onToggleExpanded: fingering == null && _workspaceIndex == 0
                    ? _toggleChordDisplay
                    : null,
                onAnalyse: () => _openAnalysis(AlgorithmOperation.chords),
                onCalibrate: (task) =>
                    _openAnalysis(AlgorithmOperation.chords, calibrate: task),
              ),
        workspace: (wide) => _controller == null
            ? const Center(child: CircularProgressIndicator())
            : AnimatedBuilder(
                animation: _controller!,
                builder: (context, _) => PracticeWorkspace(
                  selectedSection: _workspaceIndex,
                  keyboardVisible: keyboardVisible,
                  recordingActive: _recordingWorkflowActive,
                  analysisActivity: _analysisActivity,
                  onOpenAnalysisActivity: _showAnalysisActivity,
                  onSelectSection: (value) =>
                      setState(() => _workspaceIndex = value),
                  showTransport: !wide,
                  controller: _controller!,
                  tracks: tracks,
                  segments: segments,
                  analysisPanel: _showAnalysis
                      ? VideoAnalysisPanel(
                          key: _analysisPanelKey,
                          source: widget.source,
                          embedded: true,
                          path: path,
                          bindingPath: null,
                          controller: _controller!,
                          planId: _sessionRecorder.activePlanId,
                          enabled:
                              !_recordingWorkflowActive &&
                              _controller!.isReady &&
                              _controller!.duration > Duration.zero,
                          requestedOperation: _requestedAnalysis,
                          requestedChordCalibration: _requestedChordCalibration,
                          requestRevision: _analysisRevision,
                          openActivityRevision: _analysisActivityRevision,
                          onActivityChanged: (activity) {
                            if (mounted) {
                              _analysisActivity.value = activity;
                            }
                          },
                          onSaveLoop: _saveCurrentLoop,
                          recordingActive: _recordingWorkflowActive,
                        )
                      : null,
                  recordingPanel: supported
                      ? PracticeRecordingPanel(
                          studio: true,
                          key: ValueKey('local_recording_${widget.source.id}'),
                          sourceId: widget.source.id,
                          planId: _sessionRecorder.activePlanId,
                          enabled:
                              _controller!.isReady &&
                              _controller!.duration > Duration.zero,
                          captureReference: () => _captureRecordingReference(
                            _controller!,
                            segments.asData?.value ?? const [],
                          ),
                          referencePosition: () => _controller!.position,
                          referenceIsPlaying: () => _controller!.isPlaying,
                          seekReference: _controller!.seek,
                          playReference: _controller!.play,
                          pauseReference: _controller!.pause,
                          onWorkflowActiveChanged: _recordingWorkflowChanged,
                          usesOriginalDuringRecording:
                              _controller!.stemsLoaded ||
                              (_recordingWorkflowActive &&
                                  _restoreMixAfterRecording),
                          restoringPreviousMix: _restoringRecordingMix,
                          onRestorePreviousMix:
                              _restoreMixAfterRecording &&
                                  !_controller!.stemsLoaded &&
                                  !_recordingWorkflowActive
                              ? _restoreRecordingMix
                              : null,
                        )
                      : null,
                  onSaveSegment: _saveCurrentLoop,
                  onPlaySegment: (segment) =>
                      unawaited(_activateSegment(segment, play: true)),
                  onActivateSegment: (segment) =>
                      unawaited(_activateSegment(segment)),
                  onEditSegment: (segment) => unawaited(_editSegment(segment)),
                  onDeleteSegment: (segment) =>
                      unawaited(_deleteSegment(segment)),
                ),
              ),
      ),
    );
  }

  PracticeRecordingReference _captureRecordingReference(
    LocalVideoPlaybackController controller,
    List<PracticeSegment> segments,
  ) {
    final range = controller.loopController.range;
    final segment = range == null
        ? null
        : segments.cast<PracticeSegment?>().firstWhere(
            (item) => item?.start == range.start && item?.end == range.end,
            orElse: () => null,
          );
    return PracticeRecordingReference(
      start: range?.start ?? controller.position,
      end: range?.end,
      speed: controller.speed,
      segmentId: segment?.id,
      segmentTitle: segment?.title,
    );
  }
}

class _FullscreenTransport extends StatelessWidget {
  const _FullscreenTransport({
    required this.controller,
    required this.segments,
    required this.onActivateSegment,
  });

  final LocalVideoPlaybackController controller;
  final List<PracticeSegment> segments;
  final ValueChanged<PracticeSegment> onActivateSegment;

  @override
  Widget build(BuildContext context) {
    final canControl =
        controller.isReady && controller.duration > Duration.zero;
    return FullscreenLocalVideoControls(
      position: controller.position,
      duration: controller.duration,
      segments: segments,
      isPlaying: controller.isPlaying,
      enabled: canControl,
      onPreviewPosition: controller.previewPosition,
      onSeek: (position) => unawaited(controller.seek(position)),
      onPlayPause: () => unawaited(
        controller.isPlaying ? controller.pause() : controller.play(),
      ),
      onSeekBackward: () =>
          unawaited(controller.seekRelative(const Duration(seconds: -5))),
      onSeekForward: () =>
          unawaited(controller.seekRelative(const Duration(seconds: 5))),
      practiceActions: FullscreenPracticeActions(
        loop: controller.loopController,
        enabled: canControl,
        onSetA: controller.setLoopStart,
        onSetB: controller.setLoopEnd,
        onChangeLoop: controller.setLoopEnabled,
        speed: controller.speed,
        onOpenSpeed: controller.isReady
            ? () => showPracticeSpeedSheet(
                context: context,
                player: controller,
                buildControl: (_) => PrecisePlaybackSpeedControl(
                  value: controller.speed,
                  enabled: controller.isReady,
                  onChanged: (_) {},
                  onChangeEnd: (value) => unawaited(controller.setSpeed(value)),
                ),
              )
            : null,
      ),
      onSegmentTap: onActivateSegment,
      volume: controller.volume,
      volumeEnabled: controller.isReady,
      onPreviewVolume: controller.previewVolume,
      onVolumeChangeEnd: (value) => unawaited(controller.setVolume(value)),
    );
  }
}

class _LocalVideoUnavailableView extends StatelessWidget {
  const _LocalVideoUnavailableView({
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.video_file_outlined, size: 52),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatSpeed(double value) {
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
}
