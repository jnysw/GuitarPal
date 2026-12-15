import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/practice_screen_capture.dart';

import 'package:guitar_pal/core/database/app_database.dart'
    hide PracticeRecording;
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart'
    as domain;
import 'package:guitar_pal/features/audio_tools/algorithm_providers.dart';
import 'package:guitar_pal/features/audio_tools/application/algorithm_task_service.dart';
import 'package:guitar_pal/features/audio_tools/data/algorithm_task_repository.dart';
import 'package:guitar_pal/features/audio_tools/data/algorithm_stem_store.dart';
import 'package:guitar_pal/features/audio_tools/data/algorithm_audio_import.dart';
import 'package:guitar_pal/features/audio_tools/data/legacy_algorithm_api.dart';
import 'package:guitar_pal/features/audio_tools/domain/legacy_algorithm_models.dart';
import 'package:guitar_pal/features/player/local_video_player_screen.dart';
import 'package:guitar_pal/features/player/widgets/video_analysis_panel.dart';
import 'package:guitar_pal/features/segments/presentation/practice_segment_editor_sheet.dart';

import 'package:guitar_pal/features/chords/chord_providers.dart';
import 'package:guitar_pal/features/chords/data/chord_preferences.dart';
import 'package:guitar_pal/features/player/widgets/guitar_chord_diagram.dart';

import 'package:guitar_pal/core/platform/practice_audio_recorder.dart';
import 'package:guitar_pal/domain/practice_recording/practice_recording.dart';
import 'package:guitar_pal/features/recordings/data/drift_practice_recording_repository.dart';

import 'support/performance_comparison_fixture.dart';
import 'support/video_analysis_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'video toolbar runs extraction, automatic task binding and in-place chord calibration without extra routes',
    (tester) async {
      final database = AppDatabase(NativeDatabase.memory());
      final root = (await const AlgorithmStemPlatform().directory()).parent;
      final chordPrefsRoot = Directory(
        '${root.path}/workspace-test-chord-prefs',
      );
      if (await chordPrefsRoot.exists()) {
        await chordPrefsRoot.delete(recursive: true);
      }
      final chordPrefs = ChordPreferencesStore(() async => chordPrefsRoot);
      final folder = Directory('${root.path}/guitarpal_videos');
      await folder.create(recursive: true);
      final video = File('${folder.path}/workspace-test.mp4');
      await video.writeAsBytes(base64Decode(videoAnalysisFixtureBase64));
      final now = DateTime.now();
      final source = domain.PracticeSource(
        id: 'workspace-source',
        platform: domain.SourcePlatform.local,
        kind: domain.SourceKind.video,
        title: '晴天',
        canonicalUri: video.uri,
        createdAt: now,
        updatedAt: now,
      );
      await database
          .into(database.practiceSources)
          .insert(
            PracticeSourcesCompanion.insert(
              id: source.id,
              platform: 'local',
              kind: 'video',
              title: source.title,
              createdAt: now,
              updatedAt: now,
            ),
          );
      final repository = AlgorithmTaskRepository(database);
      final api = _WorkspaceApi();
      final takeId = 'history-${now.microsecondsSinceEpoch}';
      final recording = PracticeRecording(
        id: takeId,
        sourceId: source.id,
        kind: PracticeRecordingKind.segmentTake,
        filePath: 'practice_recordings/$takeId.m4a',
        title: '副歌 A · 第 2 遍',
        duration: const Duration(milliseconds: 6200),
        referenceStart: const Duration(seconds: 1),
        referenceEnd: const Duration(milliseconds: 5650),
        referenceSpeed: .75,
        recordedAt: now,
      );
      final file = File('${root.path}/${recording.filePath}');
      try {
        await file.parent.create(recursive: true);
        await file.writeAsBytes(base64Decode(comparisonAudioABase64));
        await DriftPracticeRecordingRepository(database).save(recording);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              chordPreferencesStoreProvider.overrideWithValue(chordPrefs),
              algorithmEndpointProvider.overrideWithValue(
                'https://algorithm.example',
              ),
              algorithmTaskServiceProvider.overrideWithValue(
                AlgorithmTaskService(
                  repository,
                  allowLocalHttp: false,
                  apiFactory: (_) => api,
                ),
              ),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => LocalVideoPlayerScreen(source: source),
                      ),
                    ),
                    child: const Text('打开视频'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开视频'));
        await _spin(
          tester,
          () =>
              find
                  .byType(VideoAnalysisPanel, skipOffstage: false)
                  .evaluate()
                  .isNotEmpty &&
              tester
                  .widget<VideoAnalysisPanel>(
                    find.byType(VideoAnalysisPanel, skipOffstage: false),
                  )
                  .controller
                  .isReady &&
              tester
                  .widget<PopupMenuButton<AlgorithmOperation>>(
                    find.byKey(const Key('local_video_analysis_menu')),
                  )
                  .enabled,
        );
        await capturePracticeScreen(tester, 'studio-portrait');
        await tester.tap(find.byKey(const Key('local_video_analysis_menu')));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('扒和弦'));
        await tester.pump(const Duration(milliseconds: 500));
        final transport = tester
            .widget<VideoAnalysisPanel>(find.byType(VideoAnalysisPanel))
            .controller;
        final playDuringAnalysis = Stopwatch()..start();
        await transport.play();
        await _spin(tester, () => transport.isPlaying);
        await _tapVisible(
          tester,
          find.byKey(const Key('video_analysis_submit')),
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(transport.isPlaying, isTrue);
        await tester.tap(find.byKey(const Key('video_analysis_confirm')));
        await _spin(tester, () => api.uploads == 1);
        expect(transport.isPlaying, isTrue);
        await transport.pause();
        playDuringAnalysis.stop();
        await transport.seek(Duration.zero);
        await _spin(
          tester,
          () => !transport.isPlaying && transport.position == Duration.zero,
        );
        const automatic = bool.fromEnvironment('AUTO_CHORD_TIMELINE');
        await _spin(
          tester,
          () =>
              find.text(automatic ? '微调和弦时间' : '与视频时间校准').evaluate().isNotEmpty,
        );
        expect(api.uploads, 1);
        expect(api.audioBytes, greaterThan(100000));
        final task =
            (await database.select(database.algorithmTasks).get()).single;
        expect(task.linkedSourceId, source.id);
        expect(jsonDecode(task.mediaBindingJson!)['startMs'], 0);
        expect(find.text('关联曲目／计划'), findsNothing);
        await capturePracticeScreen(tester, 'studio-audio');
        final compact = find.bySemanticsLabel(RegExp('当前和弦 '));
        expect(compact, findsWidgets);
        if (automatic) {
          expect(find.bySemanticsLabel(RegExp('当前和弦 —')), findsOneWidget);
          expect(find.textContaining('自动对齐原音频'), findsOneWidget);
        } else {
          expect(find.bySemanticsLabel(RegExp('当前和弦 C')), findsOneWidget);
          expect(find.textContaining('静音偏移待校准'), findsOneWidget);
        }
        await _tapVisible(tester, find.text(automatic ? '微调和弦时间' : '与视频时间校准'));
        await tester.pump(const Duration(milliseconds: 350));
        await capturePracticeScreen(tester, 'studio-calibrate');
        await tester.enterText(find.byType(TextFormField), '99');
        await tester.tap(find.text('确认'));
        await tester.pump();
        expect(find.textContaining('可选范围'), findsOneWidget);
        await tester.enterText(find.byType(TextFormField), '0');
        await tester.tap(find.text('确认'));
        await _spin(tester, () => find.text('调整人工校准').evaluate().isNotEmpty);
        if (automatic) {
          await _tapVisible(
            tester,
            find.byKey(Key('video_restore_auto_alignment_${task.id}')),
          );
          await _spin(tester, () => find.text('微调和弦时间').evaluate().isNotEmpty);
          final c = tester
              .widget<VideoAnalysisPanel>(find.byType(VideoAnalysisPanel))
              .controller;
          await c.seek(const Duration(milliseconds: 1500));
          await _spin(
            tester,
            () => find.bySemanticsLabel(RegExp('当前和弦 C')).evaluate().isNotEmpty,
          );
        }
        await _tapVisible(
          tester,
          find.byKey(const Key('video_analysis_chord_3250')),
        );
        final controller = tester
            .widget<VideoAnalysisPanel>(find.byType(VideoAnalysisPanel))
            .controller;
        await _spin(tester, () => controller.position.inMilliseconds >= 3000);
        await _spin(
          tester,
          () => find.bySemanticsLabel(RegExp('当前和弦 Am')).evaluate().isNotEmpty,
        );
        await tester.tap(find.text('展开预览'));
        await tester.pump(const Duration(milliseconds: 400));
        await _spin(
          tester,
          () =>
              find
                  .byKey(const Key('chord_follow_scroll'))
                  .evaluate()
                  .isNotEmpty &&
              tester
                      .widget<SingleChildScrollView>(
                        find.byKey(const Key('chord_follow_scroll')),
                      )
                      .controller!
                      .offset >
                  50,
        );
        expect(find.byKey(const Key('chord_follow_cursor')), findsOneWidget);

        await _tapVisible(
          tester,
          find.byKey(const Key('video_chord_settings')).hitTestable(),
        );
        await _spin(
          tester,
          () =>
              find
                  .byKey(const Key('chord_show_diagrams'))
                  .evaluate()
                  .isNotEmpty &&
              tester
                      .widget<SwitchListTile>(
                        find.byKey(const Key('chord_show_diagrams')),
                      )
                      .onChanged !=
                  null,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('chord_show_diagrams')),
              )
              .value,
          isTrue,
        );
        await _tapVisible(tester, find.byKey(const Key('chord_show_diagrams')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('chord_show_diagrams')),
              )
              .value,
          isFalse,
        );
        await _tapVisible(tester, find.byKey(const Key('chord_show_diagrams')));
        await _tapVisible(tester, find.byKey(const Key('chord_left_handed')));
        await _spin(
          tester,
          () =>
              find.byKey(const Key('chord_next_voicing')).evaluate().isNotEmpty,
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('chord_next_voicing')).last,
        );
        await _spin(
          tester,
          () => tester
              .widget<Text>(find.byKey(const Key('chord_voicing_index')).last)
              .data!
              .startsWith('2 /'),
        );
        final choice = (await chordPrefs.load()).preferred['9:min'];
        expect(choice, isNotNull);
        expect((await chordPrefs.load()).leftHanded, isTrue);
        if (const bool.fromEnvironment('CAPTURE_CHORD_QA')) {
          await tester.pump(const Duration(milliseconds: 400));
          debugPrint('CHORD_QA_READY');
          await Future<void>.delayed(const Duration(seconds: 20));
        }
        await capturePracticeScreen(tester, 'studio-finger');
        await tester.tap(find.byTooltip('关闭指法设置'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(GuitarChordDiagram), findsOneWidget);
        expect(find.byType(LocalVideoPlayerScreen), findsOneWidget);
        expect(controller.hasVideoFrame, isTrue);
        await _tapVisible(
          tester,
          find.byKey(const Key('video_analysis_selection_loop')),
        );
        await _spin(
          tester,
          () =>
              controller.loopController.enabled &&
              controller.loopController.range?.start.inMilliseconds == 3250,
        );
        expect(controller.loopController.range!.end.inMilliseconds, 8000);
        await tester.tap(find.byKey(const Key('practice_section_0')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('local_video_position_slider')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('local_video_play_pause')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byKey(const Key('local_video_set_loop_a')), findsOneWidget);
        expect(controller.loopController.range!.start.inMilliseconds, 3250);
        await capturePracticeScreen(tester, 'studio-loop');
        await tester.tap(find.byKey(const Key('practice_toggle_preview')));
        await tester.pump(const Duration(milliseconds: 360));
        expect(find.byKey(const Key('local_video_fullscreen')), findsNothing);
        expect(find.byKey(const Key('chord_follow_scroll')), findsOneWidget);
        await capturePracticeScreen(tester, 'studio-dual');
        await _tapVisible(
          tester,
          find.byKey(const Key('practice_volume_settings')),
        );
        final volumeSlider = find.byKey(const Key('playback_volume_slider'));
        await _spin(
          tester,
          () => volumeSlider.hitTestable().evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 300));
        final rect = tester.getRect(volumeSlider);
        expect(rect.height, greaterThan(rect.width));
        await tester.tapAt(rect.center);
        await _spin(tester, () => (controller.volume - .50).abs() <= .02);
        await capturePracticeScreen(tester, 'studio-volume');
        await _tapVisible(
          tester,
          find.byKey(const Key('playback_volume_mute')),
        );
        await _spin(tester, () => controller.volume == 0);
        await tester.tapAt(const Offset(20, 100));
        await _spin(tester, () => volumeSlider.evaluate().isEmpty);
        await _tapVisible(
          tester,
          find.byKey(const Key('practice_volume_settings')),
        );
        await _spin(
          tester,
          () => volumeSlider.hitTestable().evaluate().isNotEmpty,
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('playback_volume_mute')),
        );
        await _spin(tester, () => (controller.volume - .50).abs() <= .02);
        await tester.binding.handlePopRoute();
        await _spin(tester, () => volumeSlider.evaluate().isEmpty);
        await _tapVisible(
          tester,
          find.byKey(const Key('practice_speed_settings')),
        );
        final speedPanel = find.byTooltip('关闭倍速设置');
        await _spin(tester, () => speedPanel.evaluate().isNotEmpty);
        await capturePracticeScreen(tester, 'studio-speed');
        await _tapVisible(tester, speedPanel);
        await _spin(tester, () => speedPanel.evaluate().isEmpty);
        expect(controller.loopController.range!.start.inMilliseconds, 3250);
        await tester.tap(find.byKey(const Key('practice_toggle_preview')));
        await tester.pump();
        if (const bool.fromEnvironment('CAPTURE_PRACTICE_LAYOUT_QA')) {
          debugPrint('PRACTICE_LAYOUT_QA_READY');
          await Future<void>.delayed(const Duration(seconds: 15));
        }
        await tester.tap(find.byKey(const Key('practice_section_3')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('已存片段'), findsOneWidget);
        await tester.tap(find.byKey(const Key('practice_section_2')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('practice_recording_start')),
          findsOneWidget,
        );
        await capturePracticeScreen(tester, 'studio-record');
        const mic = MethodChannelPracticeAudioRecorder();
        await _tapVisible(tester, find.byKey(Key('history_play_$takeId')));
        await _spin(
          tester,
          () => find.byKey(const Key('review_waveform')).evaluate().isNotEmpty,
        );
        await _spin(tester, () => find.byTooltip('暂停录音').evaluate().isNotEmpty);
        expect((await mic.playbackSnapshot()).isPlaying, isTrue);
        await capturePracticeScreen(tester, 'studio-review');
        await _tapVisible(tester, find.byKey(const Key('review_toggle')));
        await tester.pump(const Duration(milliseconds: 260));
        expect((await mic.playbackSnapshot()).isPlaying, isFalse);
        await _tapVisible(tester, find.byKey(const Key('review_back_5')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester
              .widget<Slider>(
                find.byKey(const Key('review_recording_position')),
              )
              .value,
          0,
        );
        await _tapVisible(tester, find.byTooltip('关闭录音回听'));
        await tester.pump(const Duration(milliseconds: 500));
        expect((await mic.playbackSnapshot()).isLoaded, isFalse);
        expect(controller.isPlaying, isFalse);
        await tester.tap(find.byKey(const Key('practice_section_1')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester
              .widget<VideoAnalysisPanel>(find.byType(VideoAnalysisPanel))
              .controller,
          same(controller),
        );
        if (const bool.fromEnvironment('CAPTURE_TIMELINE_QA')) {
          await tester.ensureVisible(
            find.byKey(const Key('video_analysis_waveform')),
          );
          await tester.pump(const Duration(milliseconds: 400));
          debugPrint('TIMELINE_QA_READY');
          await Future<void>.delayed(const Duration(seconds: 30));
        }
        await _tapVisible(
          tester,
          find.byKey(const Key('video_analysis_save_loop')),
        );
        await _spin(
          tester,
          () =>
              find.byKey(PracticeSegmentEditorKeys.title).evaluate().isNotEmpty,
        );
        await tester.enterText(
          find.byKey(PracticeSegmentEditorKeys.title),
          '和弦选区练习',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await capturePracticeScreen(tester, 'studio-save');
        await _tapVisible(tester, find.byKey(PracticeSegmentEditorKeys.save));
        await _spin(tester, () => find.text('片段已保存并应用').evaluate().isNotEmpty);
        final segments = await database.select(database.practiceSegments).get();
        expect(segments.single.sourceId, source.id);
        expect(segments.single.startMilliseconds, 3250);
        expect(segments.single.endMilliseconds, 8000);
        expect(segments.single.title, '和弦选区练习');
        await tester.tap(find.byKey(const Key('practice_section_3')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('和弦选区练习'), findsOneWidget);
        final noteCard = find.byKey(const Key('active_segment_note'));
        if (const bool.fromEnvironment('PRACTICE_UI_QA')) {
          ScaffoldMessenger.of(tester.element(noteCard))
              .removeCurrentSnackBar();
        }
        await capturePracticeScreen(tester, 'studio-clips');
        final previousSpeed = controller.speed;
        await _tapVisible(tester, noteCard);
        final noteEditor = find.byKey(PracticeSegmentEditorKeys.note);
        await _spin(tester, () => noteEditor.evaluate().isNotEmpty);
        expect(find.text('片段笔记'), findsOneWidget);
        expect(find.byKey(PracticeSegmentEditorKeys.title), findsNothing);
        const note = '换 G 前先松开食指。';
        await tester.enterText(noteEditor, note);
        FocusManager.instance.primaryFocus?.unfocus();
        await capturePracticeScreen(tester, 'studio-note');
        await _tapVisible(tester, find.byKey(PracticeSegmentEditorKeys.save));
        await _spin(
          tester,
          () =>
              find.text(note).evaluate().isNotEmpty &&
              noteEditor.evaluate().isEmpty,
        );
        expect(
          (await database.select(database.practiceSegments).getSingle()).note,
          note,
        );
        expect(controller.loopController.range!.start.inMilliseconds, 3250);
        expect(controller.loopController.range!.end.inMilliseconds, 8000);
        expect(controller.speed, previousSpeed);
        await tester.tap(find.byKey(const Key('practice_section_0')));
        await tester.pump(const Duration(milliseconds: 300));
        final chordLane = find.byKey(const Key('chord_follow_scroll'));
        final toggleChords = find.byKey(
          const Key('video_chord_display_toggle'),
        );
        await _spin(
          tester,
          () => toggleChords.hitTestable().evaluate().isNotEmpty,
        );
        await tester.tap(toggleChords);
        await tester.pump();
        expect(chordLane, findsNothing);
        await tester.tap(find.byKey(const Key('local_video_fullscreen')));
        final fullscreen = find.byKey(
          const Key('local_video_fullscreen_position_slider'),
        );
        await _spin(tester, () => fullscreen.evaluate().isNotEmpty);
        expect(find.text('当前和弦 Am'), findsOneWidget);
        expect(chordLane, findsNothing);
        await _tapVisible(tester, toggleChords);
        await tester.pump();
        expect(chordLane, findsOneWidget);
        expect(find.byKey(const Key('chord_follow_cursor')), findsOneWidget);
        expect(find.byType(GuitarChordDiagram), findsOneWidget);
        expect(
          tester
              .widget<GuitarChordDiagram>(find.byType(GuitarChordDiagram))
              .leftHanded,
          isTrue,
        );
        expect(
          tester
              .widget<VideoAnalysisPanel>(
                find.byType(VideoAnalysisPanel, skipOffstage: false),
              )
              .controller,
          same(controller),
        );
        await tester.binding.handlePopRoute();
        await _spin(tester, () => fullscreen.evaluate().isEmpty);
        await tester.pump(const Duration(milliseconds: 600));
        expect(chordLane, findsOneWidget);
        expect(
          find.text(automatic ? '微调和弦时间' : '调整人工校准', skipOffstage: false),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('practice_orientation')));
        final menu = find.byKey(const Key('practice_layout_menu'));
        await _spin(tester, () => menu.hitTestable().evaluate().isNotEmpty);
        await tester.pump(const Duration(milliseconds: 600));
        await capturePracticeScreen(tester, 'studio-land-tools');
        await tester.tap(find.byKey(const Key('practice_follow_tab')));
        await tester.pump(const Duration(milliseconds: 350));
        await capturePracticeScreen(tester, 'studio-land-follow');
        await tester.tap(find.byKey(const Key('video_chord_settings')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.byKey(const Key('local_video_position_slider')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('chord_show_diagrams')), findsOneWidget);
        await capturePracticeScreen(tester, 'studio-land-fingers');
        await tester.tap(find.byTooltip('关闭指法设置'));
        await tester.pump();
        for (final choice in ['教学优先', '工具优先', '收起教学']) {
          await tester.tap(menu);
          await tester.pump(const Duration(milliseconds: 350));
          await tester.tap(find.text(choice));
          await tester.pump(const Duration(milliseconds: 400));
          expect(controller.loopController.range!.start.inMilliseconds, 3250);
          expect(
            find.byKey(const Key('local_video_position_slider')),
            findsOneWidget,
          );
        }
        await capturePracticeScreen(tester, 'studio-land-wide');
        await tester.tap(find.byKey(const Key('practice_peek')));
        await tester.pump();
        await tester.tap(find.text('恢复分栏'));
        await tester.pump();
        await tester.drag(
          find.byKey(const Key('practice_layout_handle')),
          const Offset(75, 0),
        );
        await tester.pump();
        await tester.drag(
          find.byKey(const Key('practice_layout_handle')),
          const Offset(-460, 0),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('practice_peek')));
        await tester.pump();
        await capturePracticeScreen(tester, 'studio-land-peek');
        await tester.tap(find.byTooltip('收起预览'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('practice_peek')));
        await tester.pump();
        await tester.tap(find.text('恢复分栏'));
        await tester.pump();
        expect(controller.loopController.range!.start.inMilliseconds, 3250);
        await tester.tap(find.byKey(const Key('practice_tools_tab')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('practice_section_1')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          tester
              .widget<VideoAnalysisPanel>(find.byType(VideoAnalysisPanel))
              .controller,
          same(controller),
        );
        final scopeButton = find.byKey(const Key('practice_analysis_scope'));
        await _tapVisible(tester, scopeButton);
        final rangeChoice = find.byKey(const Key('practice_scope_range'));
        await _spin(tester, () => rangeChoice.evaluate().isNotEmpty);
        expect(tester.widget<Switch>(rangeChoice).value, isFalse);
        await _tapVisible(tester, rangeChoice);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.widget<Switch>(rangeChoice).value, isTrue);
        expect(find.text('00:03.25 – 00:08'), findsWidgets);
        await capturePracticeScreen(tester, 'studio-land-scope');
        await _tapVisible(tester, find.byTooltip('关闭分析范围'));
        await _spin(tester, () => rangeChoice.evaluate().isEmpty);
        await _tapVisible(tester, scopeButton);
        await _spin(tester, () => rangeChoice.evaluate().isNotEmpty);
        expect(tester.widget<Switch>(rangeChoice).value, isFalse);
        await tester.binding.handlePopRoute();
        await _spin(tester, () => rangeChoice.evaluate().isEmpty);
        expect(api.uploads, 1);
        await tester.tap(find.byKey(const Key('practice_orientation')));
        await _spin(tester, () => menu.evaluate().isEmpty);
        await tester.pump(const Duration(milliseconds: 500));
        await _tapVisible(tester, find.byKey(const Key('video_stems_tab')));
        await _spin(tester, () => find.text('分离音轨').evaluate().isNotEmpty);
        await _tapVisible(
          tester,
          find.byKey(const Key('video_analysis_range')),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('00:03.25 – 00:08'), findsWidgets);
        await capturePracticeScreen(tester, 'studio-first-stems');
        expect(api.uploads, 1);
        expect(controller.loopController.range!.start.inMilliseconds, 3250);
        await controller.play();
        await _spin(tester, () => controller.isPlaying);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        await controller.pause();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byTooltip('返回').first);
        await _spin(
          tester,
          () => find.byType(LocalVideoPlayerScreen).evaluate().isEmpty,
        );
        await tester.pumpAndSettle();
        final sessions = await database
            .select(database.practiceSessions)
            .watch()
            .firstWhere((rows) => rows.length >= 2)
            .timeout(const Duration(seconds: 5));
        // Saving the new segment switches attribution. Resizing, opening
        // fingering and toggling fullscreen must not start any more sessions.
        expect(sessions, hasLength(2));
        expect(
          sessions.map((s) => s.segmentId),
          unorderedEquals([null, segments.single.id]),
        );
        expect(
          sessions.every(
            (s) =>
                s.sourceId == source.id &&
                s.activeDurationMilliseconds > 0 &&
                s.completed,
          ),
          isTrue,
        );
        expect(
          sessions.fold<int>(0, (sum, s) => sum + s.activeDurationMilliseconds),
          inInclusiveRange(
            playDuringAnalysis.elapsedMilliseconds + 1000,
            playDuringAnalysis.elapsedMilliseconds + 2500,
          ),
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        for (final task
            in await database.select(database.algorithmTasks).get()) {
          await const MethodChannelAlgorithmAudioImport().deleteInput(
            task.inputPath,
          );
        }
        await database.close();
        await video.delete();
        if (await file.exists()) await file.delete();
        if (await chordPrefsRoot.exists()) {
          await chordPrefsRoot.delete(recursive: true);
        }
      }
    },
  );
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 5; i++) {
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 300));
    if (target.hitTestable().evaluate().isNotEmpty) {
      await tester.tap(target);
      return;
    }
  }
  fail('Expected an unobscured control: $target');
}

Future<void> _spin(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail('Video workspace did not reach expected state');
}

class _WorkspaceApi implements AlgorithmApi {
  int uploads = 0, audioBytes = 0;
  @override
  Future<void> ping({
    AlgorithmOperation operation = AlgorithmOperation.chords,
  }) async {}
  @override
  void close() {}
  @override
  Future<LegacyUploadReceipt> upload(
    String path,
    String filename, {
    AlgorithmOperation operation = AlgorithmOperation.chords,
    void Function(int, int)? onProgress,
  }) async {
    final bytes = await File(path).readAsBytes();
    audioBytes = bytes.length;
    uploads++;
    expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
    expect(ByteData.sublistView(bytes).getUint32(24, Endian.little), 16000);
    return LegacyUploadReceipt.fromJson(
      {
        'job_id': 'workspace-job',
        'status': 'queued',
        'poll_url': '/api/v1/jobs/workspace-job/status',
        'result_url': '/api/v1/jobs/workspace-job/result',
      },
      AlgorithmEndpoint('https://algorithm.example', allowLocalHttp: false),
      operation,
    );
  }

  @override
  Future<LegacyAlgorithmStatus> status(
    String id,
    AlgorithmOperation operation,
  ) async => LegacyAlgorithmStatus.fromJson({
    'job_id': id,
    'status': 'completed',
    'progress': 100,
    'message': 'completed',
  }, operation);
  @override
  Future<Map<String, Object?>> result(
    String id,
    AlgorithmOperation operation,
  ) async => {
    'job_id': id,
    'status': 'completed',
    'duration_seconds': const bool.fromEnvironment('AUTO_CHORD_TIMELINE')
        ? 7.0
        : 8.0,
    if (const bool.fromEnvironment('AUTO_CHORD_TIMELINE'))
      'timeline': {
        'version': 1,
        'coordinate_system': 'trimmed_input_seconds',
        'sample_rate_hz': 22050,
        'input_sample_count': 176400,
        'analysis_start_sample': 22050,
        'analysis_sample_count': 154350,
        'frame_hop_samples': 2048,
      },
    'key': 'C major',
    'progression': 'C–Am',
    'segments': [
      {
        'chord': 'C',
        'roman': 'I',
        'start': 0.0,
        'end': const bool.fromEnvironment('AUTO_CHORD_TIMELINE') ? 2.25 : 3.25,
      },
      {
        'chord': 'Am',
        'roman': 'vi',
        'start': const bool.fromEnvironment('AUTO_CHORD_TIMELINE')
            ? 2.25
            : 3.25,
        'end': const bool.fromEnvironment('AUTO_CHORD_TIMELINE') ? 7.0 : 8.0,
      },
    ],
  };
}
