import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../app/practice_design/practice_design.dart';
import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../../media/adapters/online_video_links.dart';
import '../../media/playback/loop_controller.dart';
import '../../media/playback/youtube_playback_controller.dart';
import '../../media/playback/youtube_player_document.dart';
import '../library/practice_source_providers.dart';
import '../plans/application/practice_player_session_tracker.dart';
import '../plans/practice_plan_providers.dart';
import '../segments/practice_segment_providers.dart';
import '../segments/presentation/practice_segment_editor_sheet.dart';
import '../segments/presentation/practice_segment_progress_slider.dart';
import '../segments/presentation/practice_segment_timecode.dart';
import 'application/practice_resume.dart';
import 'practice_resume_providers.dart';
import 'presentation/fullscreen_practice_actions.dart';
import 'widgets/online_practice_segments.dart';
import 'widgets/online_practice_frame.dart';
import 'widgets/practice_segment_panel.dart';
import 'widgets/practice_transport_bar.dart';
import 'widgets/open_original_source_button.dart';
import 'widgets/precise_playback_speed_control.dart';

class YouTubePracticeScreen extends ConsumerStatefulWidget {
  const YouTubePracticeScreen({
    required this.source,
    required this.videoId,
    required this.defaultPlaybackSpeed,
    this.initialSegment,
    this.planId,
    this.resumeBookmark,
    this.resumeSegment,
    super.key,
  });

  final PracticeSource source;
  final String videoId;
  final double defaultPlaybackSpeed;
  final PracticeSegment? initialSegment;
  final String? planId;
  final PracticeResumeBookmark? resumeBookmark;
  final PracticeSegment? resumeSegment;

  @override
  ConsumerState<YouTubePracticeScreen> createState() => _YouTubePracticeState();
}

class _YouTubePracticeState extends ConsumerState<YouTubePracticeScreen>
    with WidgetsBindingObserver {
  static const _display = MethodChannel('com.guitarpal/playback_display');
  late final PracticePlayerSessionTracker _session;
  late final PracticeResumeBinding _resume;
  WebViewController? _web;
  YouTubePlaybackController? _player;
  Timer? _loadTimeout;
  bool _appliedInitialSettings = false;
  bool _resumeReady = false;
  bool _persistedDuration = false;
  bool _foreground = true;
  int _loadRevision = 0;
  int _displayRevision = 0;
  bool _fullscreen = false;
  OnlineTool _tool = OnlineTool.loop;
  Duration? _scrub;

  Uri get _origin => Uri.https(
    defaultTargetPlatform == TargetPlatform.iOS
        ? 'com.guitarpal.guitarpal'
        : 'com.guitarpal.guitar_pal',
    '/youtube-practice',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = PracticePlayerSessionTracker(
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
    final platform = WebViewPlatform.instance;
    if (platform == null) return;
    final controller = platform is WebKitWebViewPlatform
        ? WebViewController.fromPlatformCreationParams(
            WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
              mediaTypesRequiringUserAction: const {},
            ),
          )
        : WebViewController();
    _web = controller;
    _player = YouTubePlaybackController(controller.runJavaScript)
      ..addListener(_observe);
    unawaited(_load());
  }

  Future<void> _load() async {
    final web = _web!;
    final player = _player!;
    final revision = ++_loadRevision;
    _appliedInitialSettings = false;
    _resumeReady = false;
    player.reset();
    _loadTimeout?.cancel();
    _loadTimeout = Timer(const Duration(seconds: 16), () {
      if (mounted && !player.ready) player.fail('YouTube 播放器连接超时');
    });
    try {
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(Colors.black);
      if (revision == 1) {
        await web.addJavaScriptChannel(
          'MelPalYouTube',
          onMessageReceived: (message) {
            player.onMessage(message.message);
          },
        );
        final platform = web.platform;
        if (platform is AndroidWebViewController) {
          await platform.setMediaPlaybackRequiresUserGesture(false);
        }
      }
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == _origin ||
                (!request.isMainFrame &&
                    uri != null &&
                    uri.scheme == 'https' &&
                    uri.userInfo.isEmpty &&
                    isYouTubeHost(uri.host))) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            // WebKit also reports an intentionally cancelled navigation as an error.
            if (error.errorCode == -999) return;
            if (error.isForMainFrame == true &&
                mounted &&
                revision == _loadRevision) {
              player.fail('暂时无法连接 YouTube');
            }
          },
        ),
      );
      if (!mounted || revision != _loadRevision) return;
      await web.loadHtmlString(
        youtubePlayerDocument(
          videoId: widget.videoId,
          origin: _origin,
          startSeconds:
              widget.initialSegment == null && widget.resumeBookmark == null
              ? widget.source.youtubeStartSeconds
              : 0,
        ),
        baseUrl: _origin.toString(),
      );
    } on Object {
      if (mounted && revision == _loadRevision) {
        player.fail('暂时无法加载 YouTube 播放器');
      }
    }
  }

  void _observe() {
    final player = _player!;
    _session.observe(
      isPlaying:
          _foreground &&
          (widget.resumeBookmark == null || _resumeReady) &&
          player.isPlaying,
      loop: player.loop,
    );
    if (player.ready || player.error != null) _loadTimeout?.cancel();
    if (!player.canSeek) return;
    if (_resumeReady) _captureResume(player);
    if (!_persistedDuration) {
      _persistedDuration = true;
      unawaited(_recordDuration(player.duration));
    }
    if (_appliedInitialSettings) return;
    _appliedInitialSettings = true;
    unawaited(_applyInitialSettings(player, _loadRevision));
  }

  Future<void> _applyInitialSettings(
    YouTubePlaybackController player,
    int revision,
  ) async {
    if (widget.resumeBookmark case final bookmark?) {
      if (widget.resumeSegment case final segment?) _selectSegment(segment);
      await player.pause();
      if (!mounted || revision != _loadRevision) return;
      bookmark.applyLoop(player.loop, player.duration);
      await player.seek(bookmark.positionFor(player.duration));
      await player.pause();
      await player.setSpeed(bookmark.speed);
    } else if (widget.initialSegment case final segment?) {
      await _activate(segment);
    } else {
      await player.setSpeed(widget.defaultPlaybackSpeed);
    }
    if (!mounted || revision != _loadRevision) return;
    _resumeReady = true;
    _captureResume(player, initial: true);
  }

  void _captureResume(
    YouTubePlaybackController player, {
    bool initial = false,
  }) {
    _resume.observe(
      position: player.position,
      duration: player.duration,
      speed: player.speed,
      isPlaying: _foreground && player.isPlaying,
      loop: player.loop,
      planId: _session.activePlanId,
      initial: initial,
    );
  }

  void _selectSegment(PracticeSegment segment) {
    _session.selectSegment(segment);
    _resume.selectSegment(segment);
  }

  Future<void> _recordDuration(Duration duration) async {
    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .recordDuration(widget.source, duration);
      if (mounted) ref.invalidate(practiceSourceByIdProvider(widget.source.id));
    } on Object {
      // Duration is optional metadata for online sources.
    }
  }

  Future<void> _activate(PracticeSegment segment) async {
    final player = _player!;
    if (player.canSeek && segment.end <= player.duration) {
      _selectSegment(segment);
    }
    final applied = await player.activateRange(
      LoopRange(start: segment.start, end: segment.end),
    );
    if (!mounted) return;
    if (applied) {
      await player.setSpeed(segment.preferredSpeed);
    } else {
      _message('这个片段超出了当前视频时长');
    }
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    await _syncDisplay(_fullscreen);
  }

  Future<void> _syncDisplay(bool fullscreen) async {
    final revision = ++_displayRevision;
    try {
      await SystemChrome.setPreferredOrientations(
        fullscreen
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [],
      );
      if (_displayRevision != revision) return;
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _display.invokeMethod<void>('setFullscreen', fullscreen);
      } else {
        await SystemChrome.setEnabledSystemUIMode(
          fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      }
    } on Object {
      // The layout still expands on devices that manage orientation themselves.
    }
  }

  Future<void> _showSpeed(
    YouTubePlaybackController player, [
    BuildContext? host,
  ]) => showPracticeSpeedSheet(
    context: host ?? context,
    player: player,
    buildControl: (_) => _speed(player),
  );

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _session.resume();
    } else {
      _session.suspend();
      unawaited(_resume.checkpoint());
      unawaited(_player?.pause());
      unawaited(_saveSession(finish: false));
    }
  }

  Future<void> _saveSession({required bool finish}) async {
    try {
      if (finish) {
        await _session.finish();
      } else {
        await _session.checkpoint();
      }
    } on Object {
      // A failed practice record should not block leaving the player.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_resume.checkpoint());
    _loadTimeout?.cancel();
    if (_fullscreen) unawaited(_syncDisplay(false));
    _player?.dispose();
    unawaited(_saveSession(finish: true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final segments = ref.watch(practiceSegmentsProvider(widget.source.id));
    final items = segments.asData?.value ?? const <PracticeSegment>[];
    if (player == null || _web == null) {
      return PracticePage(
        scene: PracticeScene.playing,
        child: Column(
          children: [
            PracticeHeading(widget.source.title),
            const SizedBox(height: 28),
            const Text('此设备暂时无法加载 YouTube 播放器。'),
            const SizedBox(height: 16),
            OpenOriginalSourceButton(source: widget.source),
          ],
        ),
      );
    }
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) unawaited(_toggleFullscreen());
      },
      child: OnlinePracticeFrame(
        title: widget.source.title,
        fullscreen: _fullscreen,
        actions: [
          RoundAction(Icons.refresh_rounded, '刷新播放器', _load, plain: true),
          RoundAction(
            Icons.fullscreen_rounded,
            '全屏练习',
            _toggleFullscreen,
            key: const Key('youtube_app_fullscreen'),
          ),
        ],
        video: WebViewWidget(
          key: const Key('youtube_web_surface'),
          controller: _web!,
        ),
        fullscreenFooter: ListenableBuilder(
          listenable: player,
          builder: (_, _) => _fullscreenControls(player, items),
        ),
        transport: ListenableBuilder(
          listenable: player,
          builder: (context, _) => PracticeTransportBar(
            id: 'youtube',
            compact: true,
            ready: player.canSeek,
            loopController: player.loop,
            position: _scrub ?? player.position,
            duration: player.duration,
            segments: items,
            onActivateSegment: _activate,
            onPlayPause: player.ready ? player.playPause : null,
            isPlaying: player.isPlaying,
            speed: player.speed,
            previewPosition: (time) => setState(() => _scrub = time),
            seek: (time) {
              if (_scrub != null) setState(() => _scrub = null);
              unawaited(player.seek(time));
            },
            onSpeed: () => _showSpeed(player, context),
            extraAction: OpenOriginalSourceButton(
              source: widget.source,
              compact: true,
            ),
          ),
        ),
        tools: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final range = player.loop.range;
            final editor = OnlineSegmentEditor(
              source: widget.source,
              duration: player.duration,
              initialValue: range == null
                  ? null
                  : PracticeSegmentEditorResult(
                      title:
                          '片段 ${formatPracticeTimecode(range.start)}–${formatPracticeTimecode(range.end)}',
                      start: range.start,
                      end: range.end,
                      preferredSpeed: player.speed,
                    ),
              onBeforeEdit: player.pause,
              onActivate: player.canSeek ? _activate : null,
            );
            void create() => unawaited(editor.edit(context, ref));
            final wide =
                MediaQuery.orientationOf(context) == Orientation.landscape;
            return OnlinePracticeTools(
              active: _tool,
              onSelect: (tab) => setState(() => _tool = tab),
              notice: player.error != null
                  ? PracticeSurface(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(player.error!),
                          TextButton(
                            onPressed: _load,
                            child: const Text('重试加载'),
                          ),
                          OpenOriginalSourceButton(source: widget.source),
                        ],
                      ),
                    )
                  : !player.ready
                  ? const LinearProgressIndicator()
                  : null,
              loop: PracticeLoopPanel(
                id: 'youtube',
                loop: player.loop,
                ready: player.canSeek,
                landscape: wide,
                onSetA: player.setA,
                onSetB: player.setB,
                onToggle: player.toggleLoop,
                onClear: player.clearLoop,
                onSave: create,
                saveKey: const Key('online_create_segment'),
              ),
              segments: PracticeSegmentPanel(
                id: 'youtube',
                loop: player.loop,
                duration: player.duration,
                playing: player.isPlaying,
                onPause: player.pause,
                allowNew: true,
                canActivate: player.canSeek,
                segments: segments,
                onSave: create,
                onActivate: _activate,
                onPlay: (segment) async {
                  if (segment.end > player.duration) {
                    _message('这个片段超出了当前视频时长');
                    return;
                  }
                  await _activate(segment);
                  if (mounted && player.ready && !player.isPlaying) {
                    await player.playPause();
                  }
                },
                onEdit: (s) => editor.edit(context, ref, s),
                onDelete: (s) => editor.delete(context, ref, s),
                landscape: wide,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _fullscreenControls(
    YouTubePlaybackController player,
    List<PracticeSegment> segments,
  ) {
    return Theme(
      data: ThemeData.dark(),
      child: Material(
        color: const Color(0xff171717),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 490;
            final time = Text(
              _timeLine(player),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            );
            final exit = IconButton(
              key: const Key('youtube_exit_fullscreen'),
              onPressed: _toggleFullscreen,
              tooltip: '退出全屏',
              icon: const Icon(Icons.fullscreen_exit_rounded),
            );
            final actions = FullscreenPracticeActions(
              loop: player.loop,
              enabled: player.canSeek,
              onSetA: player.setA,
              onSetB: player.setB,
              onChangeLoop: player.toggleLoop,
              speed: player.speed,
              onOpenSpeed: player.ready ? () => _showSpeed(player) : null,
            );
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                children: [
                  if (narrow)
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [_playPause(player), actions, exit],
                    )
                  else
                    Row(
                      children: [
                        _playPause(player),
                        Expanded(child: time),
                        actions,
                        exit,
                      ],
                    ),
                  _progress(player, segments, fullscreen: true),
                  if (narrow) time,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String _timeLine(YouTubePlaybackController player) =>
      '${formatPracticeTimecode(player.position)} / ${formatPracticeTimecode(player.duration)}';

  Widget _playPause(YouTubePlaybackController player) => IconButton(
    onPressed: player.ready ? player.playPause : null,
    tooltip: player.isPlaying ? '暂停' : '播放',
    icon: Icon(
      player.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
    ),
  );

  Widget _progress(
    YouTubePlaybackController player,
    List<PracticeSegment> segments, {
    bool fullscreen = false,
  }) => PracticeSegmentProgressSlider(
    duration: player.duration,
    position: player.position,
    segments: segments,
    activeLoop: fullscreen ? player.loop : null,
    enabled: player.canSeek,
    onChanged: (_) {},
    onChangeEnd: (value) =>
        unawaited(player.seek(Duration(milliseconds: value.round()))),
    onSegmentTap: _activate,
    sliderKey: Key(
      fullscreen
          ? 'youtube_fullscreen_position_slider'
          : 'youtube_position_slider',
    ),
    semanticLabel: fullscreen ? '全屏播放进度' : '播放进度',
  );

  Widget _speed(YouTubePlaybackController player) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      PrecisePlaybackSpeedControl(
        key: const Key('youtube_playback_speed'),
        value: player.speed,
        enabled: player.ready,
        availableRates: player.rates,
        onChanged: (_) {},
        onChangeEnd: (value) => unawaited(player.setSpeed(value)),
      ),
      Text(
        player.rates.length > 1 ? '按此视频提供的倍速档位调节' : '此视频当前只提供一个倍速档位',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}
