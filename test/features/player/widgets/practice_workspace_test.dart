import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/features/audio_tools/domain/legacy_algorithm_models.dart';
import 'package:guitar_pal/features/player/widgets/practice_workspace.dart';
import 'package:guitar_pal/features/player/widgets/local_practice_frame.dart';
import 'package:guitar_pal/features/player/widgets/practice_chord_board.dart';
import 'package:guitar_pal/features/player/widgets/precise_playback_speed_control.dart';
import 'package:guitar_pal/features/player/widgets/playback_volume_control.dart';
import 'package:guitar_pal/features/player/widgets/video_analysis_activity.dart';
import 'package:guitar_pal/media/playback/local_video_playback_controller.dart';

void main() {
  Future<LocalVideoPlaybackController> ready() async {
    final c = LocalVideoPlaybackController(_Bridge());
    await c.requestSnapshot();
    return c;
  }

  Widget app(
    LocalVideoPlaybackController controller, {
    Widget? audio,
    ValueNotifier<VideoAnalysisActivity?>? analysisActivity,
    VoidCallback? onOpenAnalysisActivity,
    bool recording = false,
    Size? workspaceSize,
    double scale = 1,
    double bottomInset = 0,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          textScaler: TextScaler.linear(scale),
          viewInsets: EdgeInsets.only(bottom: bottomInset),
        ),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: workspaceSize?.width ?? 360,
              height: workspaceSize?.height ?? 560,
              child: StatefulBuilder(
                builder: (context, update) {
                  // The owning route controls the active section independently of playback.
                  return _Harness(
                    controller: controller,
                    audio: audio,
                    analysisActivity: analysisActivity,
                    onOpenAnalysisActivity: onOpenAnalysisActivity,
                    recording: recording,
                    keyboardVisible: bottomInset > 0,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'video cue toggles the same player and vanishes after the first play',
    (tester) async {
      final c = await ready();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 170,
              width: 300,
              child: AnimatedBuilder(
                animation: c,
                builder: (_, _) => PracticeVideoCue(
                  controller: c,
                  initial: c.position == Duration.zero,
                ),
              ),
            ),
          ),
        ),
      );
      final tap = find.byKey(const Key('practice_video_tap'));
      expect(find.text('轻点播放'), findsOneWidget);
      await tester.tap(tap);
      await tester.pump();
      expect(c.isPlaying, isTrue);
      expect(find.text('轻点播放'), findsNothing);
      await c.seek(const Duration(milliseconds: 900));
      await tester.tap(tap);
      await tester.pump();
      expect(c.isPlaying, isFalse);
      expect(find.text('轻点播放'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets(
    'small practice frame keeps its transport usable across split layouts',
    (tester) async {
      final c = await ready();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final screen = MaterialApp(
        home: LocalPracticeFrame(
          title: '副歌 A · 教学视频 · 速度与和弦转换',
          video: const ColoredBox(color: Colors.black),
          controller: c,
          fullscreen: false,
          selectedSection: 0,
          actions: [
            for (var i = 0; i < 3; i++)
              IconButton(icon: const Icon(Icons.headphones), onPressed: () {}),
          ],
          tracks: const [],
          chordsExpanded: true,
          onActivateSegment: (_) {},
          segments: const [],
          recording: false,
          onRotate: () {},
          openToolsRevision: 0,
          board: (mode, preview, _) =>
              ChordPrompt(layout: mode, onTogglePreview: preview),
          workspace: (wide) => PracticeWorkspace(
            controller: c,
            showTransport: !wide,
            selectedSection: 0,
            segments: const AsyncData([]),
            onSelectSection: (_) {},
            recordingActive: false,
            keyboardVisible: false,
            recordingPanel: const Text('record'),
            analysisPanel: const Text('audio'),
            onSaveSegment: () {},
            onActivateSegment: (_) {},
            onEditSegment: (_) {},
            onDeleteSegment: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      final play = find.byKey(const Key('local_video_play_pause'));
      expect(play.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(568, 320);
      await tester.pumpAndSettle();
      for (final layout in ['教学优先', '工具优先', '收起教学', '默认分栏']) {
        await tester.tap(find.byKey(const Key('practice_layout_menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(layout));
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull, reason: layout);
      }
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets(
    'analysis activity stays reachable while another tool is active',
    (tester) async {
      final c = await ready();
      final activity = ValueNotifier<VideoAnalysisActivity?>(null);
      var opens = 0;
      await tester.pumpWidget(
        app(
          c,
          audio: const Text('analysis panel'),
          analysisActivity: activity,
          onOpenAnalysisActivity: () => opens++,
          workspaceSize: const Size(320, 320),
          scale: 2,
        ),
      );
      await tester.tap(find.byKey(const Key('practice_section_3')));
      await tester.pumpAndSettle();
      final status = find.byKey(const Key('practice_audio_activity'));
      expect(status, findsNothing);
      activity.value = const VideoAnalysisActivity(
        operation: AlgorithmOperation.separation,
        stage: VideoAnalysisActivityStage.downloadPaused,
      );
      await tester.pump();
      expect(find.text('已存片段'), findsOneWidget);
      expect(find.text('音轨下载已暂停'), findsOneWidget);
      expect(status.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(status);
      await tester.pumpAndSettle();
      expect(opens, 1);
      expect(find.text('analysis panel'), findsOneWidget);
      expect(c.position, Duration.zero);
      activity.value = null;
      await tester.pump();
      expect(status, findsNothing);
      await tester.pumpWidget(const SizedBox());
      activity.dispose();
      c.dispose();
    },
  );

  testWidgets(
    'switching tools preserves panel state and keeps progress and play reachable after scrolling',
    (tester) async {
      final c = await ready();
      var mounts = 0;
      await tester.pumpWidget(app(c, audio: _Probe(onMount: () => mounts++)));
      await tester.pumpAndSettle();
      expect(mounts, 1);
      await tester.tap(find.byKey(const Key('practice_section_1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('layout_draft')),
        'keep this draft',
      );
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('local_video_play_pause')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('local_video_position_slider')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('practice_section_3')));
      await tester.pumpAndSettle();
      expect(find.text('已存片段'), findsOneWidget);
      await tester.tap(find.byKey(const Key('practice_section_1')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('layout_draft')))
            .controller!
            .text,
        'keep this draft',
      );
      expect(mounts, 1);
      expect(c.position, Duration.zero);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'speed and volume sheets use the shared controller and retain exact loop points',
    (tester) async {
      final c = await ready();
      await c.seek(const Duration(milliseconds: 12250));
      c.setLoopStart();
      await c.seek(const Duration(milliseconds: 22500));
      c.setLoopEnd();
      await tester.pumpWidget(app(c));
      await tester.pumpAndSettle();
      expect(find.text('0:12.25'), findsOneWidget);
      await tester.tap(find.byKey(const Key('practice_speed_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(PrecisePlaybackSpeedControlKeys.exactValue));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(PrecisePlaybackSpeedControlKeys.input),
        '1.37',
      );
      await tester.tap(find.byKey(PrecisePlaybackSpeedControlKeys.confirm));
      await tester.pumpAndSettle();
      expect(c.speed, 1.37);
      expect(c.loopController.range!.start.inMilliseconds, 12250);
      await tester.tap(find.byTooltip('关闭倍速设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('practice_volume_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(PlaybackVolumeControlKeys.mute));
      await tester.pumpAndSettle();
      expect(c.volume, 0);
      expect(c.loopController.range!.end.inMilliseconds, 22500);
      expect(c.position.inMilliseconds, 22500);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'keyboard on a short viewport keeps the mounted draft and restores transport',
    (tester) async {
      final c = await ready();
      var mounts = 0;
      final audio = _Probe(onMount: () => mounts++);
      await tester.pumpWidget(
        app(c, audio: audio, workspaceSize: const Size(320, 320)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('practice_section_1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('layout_draft')),
        'draft before keyboard',
      );
      await tester.pumpWidget(
        app(
          c,
          audio: audio,
          workspaceSize: const Size(320, 180),
          bottomInset: 280,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('local_video_position_slider')),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('layout_draft')))
            .controller!
            .text,
        'draft before keyboard',
      );
      await tester.pumpWidget(
        app(c, audio: audio, workspaceSize: const Size(320, 320)),
      );
      await tester.pumpAndSettle();
      expect(mounts, 1);
      expect(
        find.byKey(const Key('local_video_position_slider')).hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'scrolling audio cannot collide with a newly inserted expansion card',
    (tester) async {
      final c = await ready();
      final expanded = ValueNotifier(false);
      final audio = ValueListenableBuilder<bool>(
        valueListenable: expanded,
        builder: (context, show, _) => Column(
          children: [
            const SizedBox(height: 900),
            if (show)
              const ExpansionTile(
                title: Text('new mixer details'),
                children: [Text('mixer values')],
              ),
          ],
        ),
      );
      await tester.pumpWidget(app(c, audio: audio));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('practice_section_1')));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      expanded.value = true;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('new mixer details'));
      await tester.tap(find.text('new mixer details'));
      await tester.pumpAndSettle();
      expect(find.text('mixer values'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      expanded.dispose();
    },
  );
  testWidgets('recording workflow keeps the active recording pane visible', (
    tester,
  ) async {
    final c = await ready();
    await tester.pumpWidget(app(c, recording: true));
    await tester.pumpAndSettle();
    expect(find.text('recording panel'), findsOneWidget);
    await tester.tap(find.byKey(const Key('practice_section_0')));
    await tester.pumpAndSettle();
    expect(find.text('recording panel'), findsOneWidget);
    expect(find.text('A–B 循环'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    '320px large text leaves transport and tools usable without overflow',
    (tester) async {
      final c = await ready();
      await tester.pumpWidget(
        app(c, workspaceSize: const Size(320, 320), scale: 2),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('local_video_play_pause')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('practice_section_3')));
      await tester.pumpAndSettle();
      expect(find.text('已存片段'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}

class _Harness extends StatefulWidget {
  const _Harness({
    required this.controller,
    this.audio,
    this.analysisActivity,
    this.onOpenAnalysisActivity,
    this.recording = false,
    this.keyboardVisible = false,
  });
  final LocalVideoPlaybackController controller;
  final Widget? audio;
  final ValueNotifier<VideoAnalysisActivity?>? analysisActivity;
  final VoidCallback? onOpenAnalysisActivity;
  final bool recording, keyboardVisible;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late int section = widget.recording ? 2 : 0;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) => PracticeWorkspace(
      controller: widget.controller,
      segments: const AsyncData([]),
      selectedSection: section,
      onSelectSection: (v) => setState(() => section = v),
      recordingActive: widget.recording,
      keyboardVisible: widget.keyboardVisible,
      recordingPanel: const Text('recording panel'),
      analysisPanel: widget.audio,
      analysisActivity: widget.analysisActivity,
      onOpenAnalysisActivity: () {
        widget.onOpenAnalysisActivity?.call();
        setState(() => section = 1);
      },
      onSaveSegment: () {},
      onActivateSegment: (_) {},
      onEditSegment: (_) {},
      onDeleteSegment: (_) {},
    ),
  );
}

class _Probe extends StatefulWidget {
  const _Probe({required this.onMount});
  final VoidCallback onMount;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  final text = TextEditingController();
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(key: const Key('layout_draft'), controller: text),
      const SizedBox(height: 900),
      const Text('bottom of audio'),
    ],
  );
}

class _Bridge implements LocalVideoPlayerBridge {
  LocalVideoStateListener? listener;
  bool playing = false;
  int position = 0;
  double speed = 1, volume = 1;
  @override
  void setStateListener(LocalVideoStateListener? l) => listener = l;
  @override
  Future<void> requestSnapshot() async => listener?.call({
    'ready': true,
    'playing': playing,
    'hasVideoFrame': true,
    'durationMilliseconds': 30000,
    'positionMilliseconds': position,
    'speed': speed,
    'volume': volume,
  });
  @override
  Future<void> seek(Duration p) async {
    position = p.inMilliseconds;
    await requestSnapshot();
  }

  @override
  Future<void> setSpeed(double s) async {
    speed = s;
    await requestSnapshot();
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    await requestSnapshot();
  }

  @override
  Future<void> play() async {
    playing = true;
    await requestSnapshot();
  }

  @override
  Future<void> pause() async {
    playing = false;
    await requestSnapshot();
  }

  @override
  Future<void> dispose() async {}
}
