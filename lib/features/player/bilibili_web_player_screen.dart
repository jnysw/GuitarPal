import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../app/practice_design/practice_design.dart';
import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../../features/segments/practice_segment_providers.dart';
import '../../features/segments/presentation/practice_segment_editor_sheet.dart';
import '../../features/segments/presentation/practice_segment_timecode.dart';
import '../../media/adapters/bilibili_player_uri_builder.dart';
import '../../media/playback/bilibili_web_playback_controller.dart';
import '../../media/playback/loop_controller.dart';
import '../library/practice_source_providers.dart';
import '../plans/application/practice_player_session_tracker.dart';
import '../plans/practice_plan_providers.dart';
import '../recordings/presentation/practice_recording_panel.dart';
import '../recordings/practice_recording_providers.dart';
import 'application/practice_resume.dart';
import 'practice_resume_providers.dart';
import 'presentation/fullscreen_controls_visibility.dart';
import 'presentation/fullscreen_local_video_controls.dart';
import 'presentation/fullscreen_practice_actions.dart';
import 'presentation/web_custom_fullscreen_host.dart';
import 'widgets/online_practice_frame.dart';
import 'widgets/practice_segment_panel.dart';
import 'widgets/practice_transport_bar.dart';
import 'widgets/open_original_source_button.dart';
import 'widgets/practice_volume_button.dart';
import 'widgets/precise_playback_speed_control.dart';

/// The initial navigation is injectable so device tests can exercise the
/// native HTML video bridge with a local document and no third-party requests.
final bilibiliPageLoaderProvider =
    Provider<Future<void> Function(WebViewController, Uri)>(
      (ref) =>
          (controller, uri) => controller.loadRequest(uri),
    );

class BilibiliWebPlayerScreen extends ConsumerStatefulWidget {
  const BilibiliWebPlayerScreen({
    required this.source,
    this.initialSegment,
    this.planId,
    this.defaultPlaybackSpeed = 1.0,
    this.resumeBookmark,
    this.resumeSegment,
    super.key,
  });

  final PracticeSource source;
  final PracticeSegment? initialSegment;
  final String? planId;
  final double defaultPlaybackSpeed;
  final PracticeResumeBookmark? resumeBookmark;
  final PracticeSegment? resumeSegment;

  @override
  ConsumerState<BilibiliWebPlayerScreen> createState() =>
      _BilibiliWebPlayerScreenState();
}

class _BilibiliWebPlayerScreenState
    extends ConsumerState<BilibiliWebPlayerScreen>
    with WidgetsBindingObserver {
  WebViewController? _webController;
  BilibiliWebPlaybackController? _playbackController;
  late final PracticePlayerSessionTracker _sessionRecorder;
  late final PracticeResumeBinding _resume;
  OnlineTool _tool = OnlineTool.loop;
  Uri? _playerUri;
  bool _didApplyInitialPlaybackState = false;
  bool _resumeReady = false;
  bool _didPersistDuration = false;
  Widget? _webCustomFullscreenWidget;
  VoidCallback? _onWebCustomWidgetHidden;
  bool _isAppFullscreen = false;
  bool _fullscreenTransitionInProgress = false;
  bool _recordingWorkflowActive = false;
  bool _isDisposing = false;
  int _systemUiRevision = 0;

  @override
  void initState() {
    super.initState();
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
    _playerUri = const BilibiliPlayerUriBuilder().build(widget.source);
    final uri = _playerUri;
    if (uri == null) return;

    final webController = WebViewController();
    final playbackController = BilibiliWebPlaybackController(
      _WebViewScriptExecutor(webController),
    );
    playbackController.addListener(_applyInitialPlaybackStateWhenReady);
    playbackController.addListener(_trackPlayback);
    webController
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'GuitarPalPlayer',
        onMessageReceived: (message) {
          playbackController.onJavaScriptMessage(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            return _isAllowedBilibiliNavigation(request.url)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageFinished: (_) => playbackController.installBridge(),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() {});
            }
          },
        ),
      );

    unawaited(_configurePlatformAndLoad(webController, uri));

    _webController = webController;
    _playbackController = playbackController;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sessionRecorder.resume();
    } else {
      _sessionRecorder.suspend();
      unawaited(_resume.checkpoint());
      unawaited(_checkpointSession());
      unawaited(_playbackController?.pause());
    }
  }

  Future<void> _configurePlatformAndLoad(
    WebViewController controller,
    Uri uri,
  ) async {
    final load = ref.read(bilibiliPageLoaderProvider);
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setCustomWidgetCallbacks(
        onShowCustomWidget: _showWebCustomWidget,
        onHideCustomWidget: _handleWebCustomWidgetHidden,
      );
      await platform.setMediaPlaybackRequiresUserGesture(false);
    }
    if (mounted) await load(controller, uri);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _isDisposing = true;
    _systemUiRevision++;
    final notifyWebView = _takeWebCustomWidgetHiddenCallback();
    notifyWebView?.call();
    _trackPlayback();
    unawaited(_resume.checkpoint());
    _playbackController?.removeListener(_applyInitialPlaybackStateWhenReady);
    _playbackController?.removeListener(_trackPlayback);
    _playbackController?.dispose();
    unawaited(_finishSession());
    if (_isAppFullscreen || _webCustomFullscreenWidget != null) {
      unawaited(_restoreSystemChrome());
    }
    super.dispose();
  }

  void _trackPlayback({bool resumeBaseline = false}) {
    final controller = _playbackController;
    if (controller == null) return;
    _sessionRecorder.observe(
      isPlaying:
          (widget.resumeBookmark == null || _resumeReady) &&
          controller.isPlaying,
      loop: controller.loopController,
    );
    if (!_resumeReady || !controller.bridgeReady) return;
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

  void _showWebCustomWidget(Widget widget, VoidCallback onCustomWidgetHidden) {
    if (!mounted || _isDisposing) {
      onCustomWidgetHidden();
      return;
    }

    final previousCallback = _takeWebCustomWidgetHiddenCallback();
    previousCallback?.call();
    _onWebCustomWidgetHidden = onCustomWidgetHidden;
    setState(() => _webCustomFullscreenWidget = widget);
    unawaited(_syncSystemChrome());
  }

  void _handleWebCustomWidgetHidden() {
    _onWebCustomWidgetHidden = null;
    if (!mounted || _isDisposing) return;
    if (_webCustomFullscreenWidget != null) {
      setState(() => _webCustomFullscreenWidget = null);
    }
    unawaited(_syncSystemChrome());
  }

  void _requestExitWebCustomFullscreen() {
    if (_isDisposing) return;
    final notifyWebView = _takeWebCustomWidgetHiddenCallback();
    if (_webCustomFullscreenWidget != null && mounted) {
      setState(() => _webCustomFullscreenWidget = null);
    }
    notifyWebView?.call();
    unawaited(_syncSystemChrome());
  }

  VoidCallback? _takeWebCustomWidgetHiddenCallback() {
    final callback = _onWebCustomWidgetHidden;
    _onWebCustomWidgetHidden = null;
    return callback;
  }

  Future<void> _toggleAppFullscreen() async {
    if (_fullscreenTransitionInProgress) return;
    if (!_isAppFullscreen && _recordingWorkflowActive) {
      _showMessage('请先结束或保存当前录音，再进入全屏');
      return;
    }
    _fullscreenTransitionInProgress = true;
    final previous = _isAppFullscreen;
    setState(() => _isAppFullscreen = !previous);
    try {
      await _syncSystemChrome();
    } on Object {
      if (mounted) {
        setState(() => _isAppFullscreen = previous);
        _showMessage('无法切换全屏显示');
      }
      await _syncSystemChrome();
    } finally {
      _fullscreenTransitionInProgress = false;
    }
  }

  Future<void> _syncSystemChrome() async {
    final revision = ++_systemUiRevision;
    final shouldBeFullscreen =
        _isAppFullscreen || _webCustomFullscreenWidget != null;
    if (shouldBeFullscreen) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      if (revision != _systemUiRevision) return;
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      return;
    }
    await _restoreSystemChrome(revision: revision);
  }

  Future<void> _restoreSystemChrome({int? revision}) async {
    await SystemChrome.setPreferredOrientations(const []);
    if (revision != null && revision != _systemUiRevision) return;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _applyInitialPlaybackStateWhenReady() {
    final segment = widget.initialSegment;
    final controller = _playbackController;
    if (!_didPersistDuration &&
        controller != null &&
        controller.duration > Duration.zero) {
      _didPersistDuration = true;
      unawaited(_persistDuration(controller.duration));
    }
    if (_didApplyInitialPlaybackState ||
        controller == null ||
        !controller.bridgeReady ||
        ((segment != null || widget.resumeBookmark != null) &&
            controller.duration <= Duration.zero)) {
      return;
    }

    _didApplyInitialPlaybackState = true;
    unawaited(_applyInitialPlaybackState(controller, segment));
  }

  Future<void> _persistDuration(Duration duration) async {
    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .recordDuration(widget.source, duration);
      ref.invalidate(practiceSourceByIdProvider(widget.source.id));
    } on Object {
      // Playback remains available if optional metadata persistence fails.
      _didPersistDuration = false;
    }
  }

  Future<void> _applyInitialPlaybackState(
    BilibiliWebPlaybackController controller,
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
      if (mounted) {
        _resumeReady = true;
        _trackPlayback(resumeBaseline: true);
      }
    }
  }

  Future<void> _saveCurrentLoop() async {
    final controller = _playbackController;
    final range = controller?.loopController.range;
    if (controller == null || range == null) return;
    try {
      await controller.pause();
    } on Object {
      if (mounted) _showMessage('无法暂停播放器，请稍后重试');
      return;
    }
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

    late final PracticeSegment created;
    try {
      created = await ref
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
    } on FormatException catch (error) {
      if (mounted) _showMessage(error.message);
      return;
    } on Object {
      if (mounted) _showMessage('保存片段失败，请稍后重试');
      return;
    }

    try {
      _selectSegment(created);
      await controller.activateLoopRange(
        LoopRange(start: created.start, end: created.end),
      );
      await controller.setSpeed(created.preferredSpeed);
      if (mounted) _showMessage('片段已保存并应用');
    } on Object {
      if (mounted) _showMessage('片段已保存，但播放器切换失败');
    }
  }

  Future<void> _activateSegment(
    PracticeSegment segment, {
    bool play = false,
  }) async {
    final controller = _playbackController;
    if (controller == null) return;
    if (!controller.bridgeReady || controller.duration <= Duration.zero) {
      _showMessage('请先在 B 站播放器中点按播放');
      return;
    }
    if (segment.end > controller.duration) {
      _showMessage('这个片段超出了当前视频时长');
      return;
    }
    try {
      _selectSegment(segment);
      await controller.activateLoopRange(
        LoopRange(start: segment.start, end: segment.end),
      );
      await controller.setSpeed(segment.preferredSpeed);
      if (play && mounted && !controller.isPlaying) await controller.play();
      if (mounted) {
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
    final controller = _playbackController;
    if (controller == null) return;
    try {
      await controller.pause();
    } on Object {
      if (mounted) _showMessage('无法暂停播放器，请稍后重试');
      return;
    }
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

    late final PracticeSegment updated;
    try {
      updated = await ref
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
    } on FormatException catch (error) {
      if (mounted) _showMessage(error.message);
      return;
    } on Object {
      if (mounted) _showMessage('更新片段失败，请稍后重试');
      return;
    }

    try {
      _selectSegment(updated);
      await controller.activateLoopRange(
        LoopRange(start: updated.start, end: updated.end),
      );
      await controller.setSpeed(updated.preferredSpeed);
      if (mounted) _showMessage('已更新「${value.title}」');
    } on Object {
      if (mounted) _showMessage('片段已更新，但播放器切换失败');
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
            key: const Key('confirm_delete_segment'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final activeRange = _playbackController?.loopController.range;
      final wasActive =
          activeRange?.start == segment.start &&
          activeRange?.end == segment.end;
      await ref.read(practiceSegmentServiceProvider).delete(segment);
      if (wasActive) _playbackController?.clearLoop();
      if (mounted) _showMessage('已删除「${segment.title}」');
    } on Object {
      if (mounted) _showMessage('删除片段失败，请稍后重试');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final webController = _webController;
    final playbackController = _playbackController;
    if (_playerUri == null ||
        webController == null ||
        playbackController == null) {
      return PracticePage(
        scene: PracticeScene.playing,
        child: Column(
          children: [
            PracticeHeading(widget.source.title),
            const SizedBox(height: 24),
            const Text('这个 B 站链接缺少可播放的视频编号，可打开原内容查看。'),
            const SizedBox(height: 16),
            OpenOriginalSourceButton(source: widget.source),
          ],
        ),
      );
    }

    final segments = ref.watch(practiceSegmentsProvider(widget.source.id));
    final hasDraft =
        ref
            .watch(practiceRecordingDraftForSourceProvider(widget.source.id))
            .asData
            ?.value !=
        null;

    final segmentItems = segments.asData?.value ?? const <PracticeSegment>[];
    final p = playbackController;
    final scaffold = PopScope(
      canPop: !_isAppFullscreen || _webCustomFullscreenWidget != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isAppFullscreen && _webCustomFullscreenWidget == null) {
          unawaited(_toggleAppFullscreen());
        }
      },
      child: OnlinePracticeFrame(
        title: widget.source.title,
        actions: [
          if (hasDraft)
            RoundAction(
              Icons.mic_rounded,
              '录音草稿',
              () => setState(() => _tool = OnlineTool.recording),
              plain: true,
            ),
          RoundAction(
            Icons.refresh_rounded,
            '刷新播放器',
            _recordingWorkflowActive ? null : webController.reload,
            plain: true,
          ),
          RoundAction(
            Icons.fullscreen_rounded,
            '全屏练习',
            _recordingWorkflowActive ? null : _toggleAppFullscreen,
            key: const Key('bilibili_app_fullscreen'),
          ),
        ],
        fullscreen: _isAppFullscreen,
        video: AnimatedBuilder(
          animation: playbackController,
          child: ColoredBox(
            color: Colors.black,
            child: WebViewWidget(
              key: const ValueKey('bilibili_web_player_surface'),
              controller: webController,
            ),
          ),
          builder: (context, webSurface) {
            return FullscreenControlsVisibility(
              enabled: _isAppFullscreen,
              isPlaying: playbackController.isPlaying,
              controls: Stack(
                fit: StackFit.expand,
                children: [
                  if (_isAppFullscreen)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 12,
                      child: SafeArea(
                        minimum: const EdgeInsets.symmetric(horizontal: 24),
                        child: FullscreenLocalVideoControls(
                          position: playbackController.position,
                          duration: playbackController.duration,
                          segments: segmentItems,
                          isPlaying: playbackController.isPlaying,
                          enabled:
                              playbackController.bridgeReady &&
                              playbackController.duration > Duration.zero,
                          onPreviewPosition: playbackController.previewPosition,
                          onSeek: (position) => _runWebPlayerAction(
                            context,
                            () => playbackController.seek(position),
                          ),
                          onPlayPause: () => _runWebPlayerAction(
                            context,
                            playbackController.isPlaying
                                ? playbackController.pause
                                : playbackController.play,
                          ),
                          onSeekBackward: () => _runWebPlayerAction(
                            context,
                            () => playbackController.seek(
                              playbackController.position -
                                  const Duration(seconds: 5),
                            ),
                          ),
                          onSeekForward: () => _runWebPlayerAction(
                            context,
                            () => playbackController.seek(
                              playbackController.position +
                                  const Duration(seconds: 5),
                            ),
                          ),
                          practiceActions: FullscreenPracticeActions(
                            loop: playbackController.loopController,
                            enabled:
                                playbackController.bridgeReady &&
                                playbackController.duration > Duration.zero,
                            onSetA: playbackController.setLoopStart,
                            onSetB: playbackController.setLoopEnd,
                            onChangeLoop: playbackController.setLoopEnabled,
                            speed: playbackController.speed,
                            onOpenSpeed: playbackController.bridgeReady
                                ? () => showPracticeSpeedSheet(
                                    context: context,
                                    player: playbackController,
                                    buildControl: (sheetContext) =>
                                        PrecisePlaybackSpeedControl(
                                          value: playbackController.speed,
                                          enabled:
                                              playbackController.bridgeReady,
                                          onChanged: (_) {},
                                          onChangeEnd: (value) =>
                                              _runWebPlayerAction(
                                                sheetContext,
                                                () => playbackController
                                                    .setSpeed(value),
                                              ),
                                        ),
                                  )
                                : null,
                          ),
                          onSegmentTap: (segment) =>
                              unawaited(_activateSegment(segment)),
                          volume: playbackController.volume,
                          volumeEnabled: playbackController.bridgeReady,
                          onPreviewVolume: playbackController.previewVolume,
                          onVolumeChangeEnd: (value) => _runWebPlayerAction(
                            context,
                            () => playbackController.setVolume(value),
                          ),
                        ),
                      ),
                    ),
                  if (_isAppFullscreen)
                    PositionedDirectional(
                      top: 0,
                      end: 0,
                      child: SafeArea(
                        minimum: const EdgeInsets.all(8),
                        child: IconButton.filledTonal(
                          key: const Key('bilibili_exit_app_fullscreen'),
                          tooltip: '退出全屏',
                          onPressed: _toggleAppFullscreen,
                          icon: const Icon(Icons.fullscreen_exit_rounded),
                        ),
                      ),
                    ),
                ],
              ),
              child: webSurface!,
            );
          },
        ),
        transport: ListenableBuilder(
          listenable: p,
          builder: (context, _) {
            final ready = p.bridgeReady && p.duration > Duration.zero;
            return PracticeTransportBar(
              id: 'bilibili',
              compact: true,
              ready: ready,
              loopController: p.loopController,
              position: p.position,
              duration: p.duration,
              segments: segmentItems,
              onActivateSegment: _activateSegment,
              onPlayPause: ready
                  ? () => _runWebPlayerAction(
                      context,
                      p.isPlaying ? p.pause : p.play,
                    )
                  : null,
              isPlaying: p.isPlaying,
              speed: p.speed,
              previewPosition: p.previewPosition,
              seek: (time) => _runWebPlayerAction(context, () => p.seek(time)),
              extraAction: PracticeVolumeButton(
                player: p,
                enabled: () => p.bridgeReady && p.duration > Duration.zero,
                volume: () => p.volume,
                onChanged: p.previewVolume,
                onChangeEnd: (v) =>
                    _runWebPlayerAction(context, () => p.setVolume(v)),
              ),
              onSpeed: () => showPracticeSpeedSheet(
                context: context,
                player: p,
                buildControl: (_) => PrecisePlaybackSpeedControl(
                  value: p.speed,
                  enabled: p.bridgeReady,
                  onChanged: (_) {},
                  onChangeEnd: (v) =>
                      _runWebPlayerAction(context, () => p.setSpeed(v)),
                ),
              ),
            );
          },
        ),
        tools: ListenableBuilder(
          listenable: p,
          builder: (context, _) {
            final ready = p.bridgeReady && p.duration > Duration.zero;
            final wide =
                MediaQuery.orientationOf(context) == Orientation.landscape;
            return OnlinePracticeTools(
              active: _tool,
              onSelect: (tab) => setState(() => _tool = tab),
              recordingActive: _recordingWorkflowActive,
              notice: ready && p.playerError == null
                  ? null
                  : PracticeSurface(
                      padding: const EdgeInsets.all(12),
                      child: Text(p.playerError ?? '先在上方点按播放，连接后即可调速和设置循环。'),
                    ),
              original: OpenOriginalSourceButton(
                source: widget.source,
                label: '打开 B 站原内容',
              ),
              loop: PracticeLoopPanel(
                id: 'bilibili',
                loop: p.loopController,
                ready: ready,
                landscape: wide,
                onSetA: p.setLoopStart,
                onSetB: p.setLoopEnd,
                onToggle: p.setLoopEnabled,
                onClear: p.clearLoop,
                onSave: _saveCurrentLoop,
                saveKey: const Key('save_loop_segment'),
              ),
              recording: PracticeRecordingPanel(
                studio: true,
                sourceId: widget.source.id,
                planId: _sessionRecorder.activePlanId,
                enabled: ready,
                captureReference: () =>
                    _captureRecordingReference(p, segmentItems),
                referencePosition: () => p.position,
                referenceIsPlaying: () => p.isPlaying,
                seekReference: p.seek,
                playReference: p.play,
                pauseReference: p.pause,
                onWorkflowActiveChanged: (value) {
                  if (mounted && _recordingWorkflowActive != value) {
                    setState(() => _recordingWorkflowActive = value);
                  }
                },
              ),
              segments: PracticeSegmentPanel(
                id: 'bilibili',
                loop: p.loopController,
                duration: p.duration,
                playing: p.isPlaying,
                canActivate: ready,
                onPause: () => _runWebPlayerAction(context, p.pause),
                segments: segments,
                onSave: _saveCurrentLoop,
                onActivate: _activateSegment,
                onPlay: (segment) => _activateSegment(segment, play: true),
                onEdit: _editSegment,
                onDelete: _deleteSegment,
                landscape: wide,
              ),
            );
          },
        ),
      ),
    );
    return WebCustomFullscreenHost(
      fullscreenChild: _webCustomFullscreenWidget,
      onExitFullscreen: _requestExitWebCustomFullscreen,
      child: scaffold,
    );
  }

  PracticeRecordingReference _captureRecordingReference(
    BilibiliWebPlaybackController controller,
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

void _runWebPlayerAction(BuildContext context, Future<void> Function() action) {
  unawaited(() async {
    try {
      await action();
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('播放器操作失败，请重试')));
    }
  }());
}

class _WebViewScriptExecutor implements JavaScriptExecutor {
  const _WebViewScriptExecutor(this._controller);

  final WebViewController _controller;

  @override
  Future<void> runJavaScript(String javaScript) {
    return _controller.runJavaScript(javaScript);
  }
}

bool _isAllowedBilibiliNavigation(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null) return false;
  if (uri.scheme == 'about') return true;
  final host = uri.host.toLowerCase();
  return uri.scheme == 'https' &&
      (host == 'bilibili.com' || host.endsWith('.bilibili.com'));
}

String _formatSpeed(double value) {
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
}
