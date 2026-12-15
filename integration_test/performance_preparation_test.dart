import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import 'support/practice_screen_capture.dart';

import 'package:guitar_pal/core/database/app_database.dart';
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart'
    as domain;
import 'package:guitar_pal/features/audio_tools/algorithm_providers.dart';
import 'package:guitar_pal/features/audio_tools/data/algorithm_mix_platform.dart';
import 'package:guitar_pal/features/audio_tools/data/algorithm_stem_store.dart';
import 'package:guitar_pal/features/audio_tools/data/algorithm_task_repository.dart';
import 'package:guitar_pal/features/audio_tools/data/video_mix_preferences.dart';
import 'package:guitar_pal/features/audio_tools/domain/algorithm_task.dart';
import 'package:guitar_pal/features/audio_tools/domain/video_analysis_binding.dart';
import 'package:guitar_pal/features/audio_tools/domain/legacy_algorithm_models.dart';
import 'package:guitar_pal/features/audio_tools/domain/video_mix_selection.dart';
import 'package:guitar_pal/features/audio_tools/domain/stem_mix_settings.dart';
import 'package:guitar_pal/features/performance/data/backing_preset_store.dart';
import 'package:guitar_pal/features/performance/performance_prepare_screen.dart';
import 'package:guitar_pal/features/performance/performance_stage_screen.dart';
import 'package:guitar_pal/features/performance/performance_review_screen.dart';
import 'package:guitar_pal/features/performance/performance_takes_screen.dart';
import 'package:guitar_pal/features/performance/data/performance_take_store.dart';
import 'package:guitar_pal/core/platform/practice_audio_recorder.dart';
import 'package:guitar_pal/features/performance/performance_route_observer.dart';
import 'package:guitar_pal/features/player/local_video_player_screen.dart';
import 'package:guitar_pal/features/player/widgets/video_analysis_panel.dart';
import 'package:guitar_pal/features/player/widgets/scrolling_chord_lane.dart';

import '../test/support/algorithm_fixtures.dart';
import 'support/video_analysis_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'practice pauses before real native backing preview; saved guitar-free preset stays separate and return does not auto-play or add practice time',
    (tester) async {
      final database = AppDatabase(NativeDatabase.memory());
      final root = await const AlgorithmStemPlatform().directory();
      final video = File(
        '${root.parent.path}/guitarpal_videos/performance-source.mp4',
      );
      await video.parent.create(recursive: true);
      await video.writeAsBytes(base64Decode(videoAnalysisFixtureBase64));
      final now = DateTime.now();
      final source = domain.PracticeSource(
        id: 'performance-source',
        platform: domain.SourcePlatform.local,
        kind: domain.SourceKind.video,
        title: '演奏伴奏验证',
        canonicalUri: video.uri,
        createdAt: now,
        updatedAt: now,
      );
      final store = AlgorithmStemStore(
        () async => root,
        clientFactory: () => throw StateError(
          'No network is allowed in this cached native test',
        ),
      );
      final drafts = PerformanceTakeStore(() async => root);
      for (final old in await drafts.list(source.id)) {
        await const MethodChannelPracticeAudioRecorder().deleteRecording(
          old.filePath,
        );
        await drafts.delete(old.id);
      }
      final prefs = BackingPresetStore(() async => root);
      await prefs.delete(source.id);
      // A fresh store simulates a new app lifetime after cleaning previous test artifacts.
      final activePrefs = BackingPresetStore(() async => root);
      final mixPrefs = VideoMixPreferences(() async => root);
      await mixPrefs.save(
        source.id,
        VideoMixSelection(
          taskId: 'performance-task',
          inputSha256: 'a' * 64,
          useStems: false,
          selectedTrackIds: ['guitar'],
          controls: {'guitar': const StemMixControl(volume: .23, pan: -.2)},
        ),
      );
      final oldMix = await File(
        '${root.path}/video_workspace/${source.id}.json',
      ).readAsString();
      final stat = await video.stat();
      final binding = VideoAnalysisBinding(
        sourceId: source.id,
        path: video.path,
        sourceBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
        sourceDurationMs: 8000,
        startMs: 0,
        durationMs: 8000,
        inputSha256: 'a' * 64,
        waveform: [],
      );
      await database
          .into(database.practiceSources)
          .insert(
            PracticeSourcesCompanion.insert(
              id: source.id,
              platform: 'local',
              kind: 'video',
              title: source.title,
              canonicalUrl: Value(video.uri.toString()),
              createdAt: now,
              updatedAt: now,
            ),
          );
      final repository = AlgorithmTaskRepository(database);
      await repository.insert(
        AlgorithmTaskRecord(
          id: 'performance-task',
          endpoint: 'https://algorithm.example',
          inputPath: '/test-input',
          inputName: 'test.wav',
          inputSizeBytes: 256044,
          inputDurationMs: 8000,
          ownsInput: false,
          state: AlgorithmTaskState.completed,
          createdAt: now,
          updatedAt: now,
          failures: 0,
          operation: AlgorithmOperation.separation,
          linkedSourceId: source.id,
          mediaBindingJson: jsonEncode(binding.toJson()),
        ),
      );
      await repository.update(
        'performance-task',
        AlgorithmTaskState.completed,
        jobId: 'contract_job_1',
        resultJson: jsonEncode(separationFixture()),
      );
      await repository.insert(
        AlgorithmTaskRecord(
          id: 'stage-chords',
          endpoint: 'https://algorithm.example',
          inputPath: '/test-input',
          inputName: 'test.wav',
          inputSizeBytes: 256044,
          inputDurationMs: 8000,
          ownsInput: false,
          state: AlgorithmTaskState.completed,
          createdAt: now,
          updatedAt: now,
          failures: 0,
          operation: AlgorithmOperation.chords,
          linkedSourceId: source.id,
          mediaBindingJson: jsonEncode(binding.toJson()),
        ),
      );
      await repository.update(
        'stage-chords',
        AlgorithmTaskState.completed,
        jobId: 'contract_job_1',
        resultJson: r'''{
  "job_id": "contract_job_1",
  "status": "completed",
  "audio_filename": "测试.wav",
  "duration_seconds": 8.0,
  "tempo_bpm": 120.0,
  "key": "C major",
  "progression": "I → vi → ?",
  "chord_count": 2,
  "segments": [
    {"chord": "C", "roman": "I", "start": 0, "end": 3.25, "duration": 3.25, "confidence": 1.0},
    {"chord": "A:min", "roman": "vi", "start": 3.25, "end": 7, "duration": 3.75, "confidence": 1.0},
    {"chord": "X", "roman": "?", "start": 7, "end": 8, "duration": 1, "confidence": 1.0}
  ],
  "raw_chords": null,
  "processing_time_seconds": 12.34,
  "created_at": "2026-10-27T03:00:12.340Z"
}
''',
      );
      for (final stem in [
        'vocals',
        'drums',
        'bass',
        'guitar',
        'piano',
        'other',
        'instrumental',
      ]) {
        await File('${root.path}/performance-task_$stem.wav')
            .writeAsBytes(syntheticAlgorithmWav());
      }
      final router = GoRouter(
        initialLocation: '/player',
        observers: [performanceRouteObserver],
        routes: [
          GoRoute(
            path: '/performance/review',
            builder: (context, state) => PerformanceReviewRouteScreen(
              takeId: state.uri.queryParameters['takeId']!,
            ),
          ),
          GoRoute(
            path: '/performance/takes',
            builder: (context, state) => PerformanceTakesScreen(
              sourceId: state.uri.queryParameters['sourceId']!,
            ),
          ),
          GoRoute(
            path: '/performance/stage',
            builder: (context, state) => PerformanceStageRouteScreen(
              sourceId: state.uri.queryParameters['sourceId']!,
            ),
          ),
          GoRoute(
            path: '/player',
            builder: (context, state) => LocalVideoPlayerScreen(source: source),
          ),
          GoRoute(
            path: '/performance/prepare',
            builder: (context, state) => PerformancePrepareRouteScreen(
              sourceId: state.uri.queryParameters['sourceId']!,
            ),
          ),
        ],
      );
      const player = AlgorithmMixPlatform();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              algorithmStemStoreProvider.overrideWithValue(store),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              debugShowCheckedModeBanner: false,
            ),
          ),
        );
        await _until(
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
                  .isReady,
        );
        final controller = tester
            .widget<VideoAnalysisPanel>(
              find.byType(VideoAnalysisPanel, skipOffstage: false),
            )
            .controller;
        await controller.play();
        await _until(tester, () => controller.isPlaying);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        await tester.tap(find.byKey(const Key('local_video_performance')));
        await _until(
          tester,
          () =>
              find.byType(PerformancePrepareScreen).evaluate().isNotEmpty &&
              find
                  .byKey(const Key('performance_prepare'))
                  .evaluate()
                  .isNotEmpty,
        );
        expect(controller.isPlaying, isFalse);
        final heldPosition = controller.position.inMilliseconds;
        final before =
            (await database.select(database.practiceSessions).get()).single;
        expect(before.activeDurationMilliseconds, greaterThan(500));
        await capturePracticeScreen(tester, 'stage-prepare');
        await tester.tap(find.byKey(const Key('performance_prepare')));
        await _until(
          tester,
          () => find
              .byKey(const Key('performance_preview_play'))
              .evaluate()
              .isNotEmpty,
        );
        await capturePracticeScreen(tester, 'stage-ready');
        if (const bool.fromEnvironment('PRACTICE_UI_QA')) {
          await _tap(tester, find.byKey(const Key('performance_mix')));
          await tester.pumpAndSettle();
          await capturePracticeScreen(tester, 'stage-mix');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        final snapshot = await player.snapshot();
        expect(snapshot['isLoaded'], isTrue);
        expect(snapshot['isPlaying'], isFalse);
        expect((snapshot['gains'] as Map).keys.toSet(), {
          'vocals',
          'drums',
          'bass',
          'piano',
          'other',
        });
        if (const bool.fromEnvironment('CAPTURE_PERFORMANCE_QA')) {
          await tester.pump(const Duration(milliseconds: 400));
          debugPrint('PERFORMANCE_QA_READY');
          await Future<void>.delayed(const Duration(seconds: 15));
        }
        await _tap(tester, find.byKey(const Key('performance_preview_play')));
        await _nativeUntil(
          tester,
          player,
          (s) => s['isPlaying'] == true && (s['positionMs'] as num) > 200,
        );
        expect(controller.isPlaying, isFalse);
        await _tap(tester, find.byKey(const Key('performance_save')));
        await _until(
          tester,
          () => find.text('伴奏方案已保存，下次可继续使用').evaluate().isNotEmpty,
        );
        final saved = await activePrefs.load(source.id);
        expect(saved, isNotNull);
        expect(saved!.controls.containsKey('guitar'), isFalse);
        expect(saved.controls.containsKey('instrumental'), isFalse);
        expect(saved.startMs, 0);
        expect(saved.durationMs, 8000);
        expect(
          await File('${root.path}/video_workspace/${source.id}.json')
              .readAsString(),
          oldMix,
        );
        expect(
          (await database.select(database.practiceSessions).get())
              .single
              .activeDurationMilliseconds,
          before.activeDurationMilliseconds,
        );
        await _tap(tester, find.byKey(const Key('performance_enter_stage')));
        await _until(
          tester,
          () => find.text('伴奏就绪，轮到你上台了').evaluate().isNotEmpty,
        );
        expect((await player.snapshot())['isPlaying'], isFalse);
        await capturePracticeScreen(tester, 'stage-band');
        if (Platform.isAndroid &&
            const bool.fromEnvironment('PRACTICE_UI_QA')) {
          try {
            await SystemChrome.setPreferredOrientations(const [
              DeviceOrientation.landscapeLeft,
            ]);
            await _until(
              tester,
              () => tester.view.physicalSize.aspectRatio > 1,
            );
            await capturePracticeScreen(tester, 'stage-landscape');
            expect(
              find.byKey(const Key('stage_play')).hitTestable(),
              findsOneWidget,
            );
            expect(find.byType(StageSpeaker), findsNWidgets(2));
          } finally {
            await SystemChrome.setPreferredOrientations(const [
              DeviceOrientation.portraitUp,
            ]);
            await _until(
              tester,
              () => tester.view.physicalSize.aspectRatio < 1,
            );
            await tester.pump(const Duration(milliseconds: 450));
            await SystemChrome.setPreferredOrientations(const []);
          }
        }
        expect(find.byType(PerformanceCharacterSlot), findsOneWidget);
        expect(find.byType(ScrollingChordLane), findsOneWidget);
        expect(find.byType(StageSpeaker), findsNWidgets(2));
        expect(
          (await database.select(database.practiceSessions).get()).length,
          1,
        );
        await tester.tap(find.byKey(const Key('stage_play')));
        await _nativeUntil(
          tester,
          player,
          (s) => (s['positionMs'] as num) > 1200 && (s['leftRms'] as num) > .01,
        );
        await _until(
          tester,
          () =>
              tester
                  .widget<StageSpeaker>(
                    find.byKey(const Key('stage_left_speaker')),
                  )
                  .level >
              0,
        );
        final coneScales = <double>[];
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 35));
          coneScales.add(
            tester
                .widget<Transform>(find.byKey(const ValueKey('左音响_cone')))
                .transform
                .entry(0, 0),
          );
        }
        expect(
          coneScales.reduce((a, b) => a > b ? a : b) -
              coneScales.reduce((a, b) => a < b ? a : b),
          greaterThan(.01),
        );
        expect(find.textContaining('音响跟随伴奏'), findsOneWidget);
        await capturePracticeScreen(tester, 'stage-playing');
        if (const bool.fromEnvironment('CAPTURE_STAGE_QA')) {
          debugPrint('STAGE_QA_READY');
          await Future<void>.delayed(const Duration(seconds: 10));
        }
        await tester.tap(find.byKey(const Key('stage_play')));
        await _nativeUntil(tester, player, (s) => s['isPlaying'] == false);
        await _until(
          tester,
          () =>
              tester
                  .widget<StageSpeaker>(
                    find.byKey(const Key('stage_left_speaker')),
                  )
                  .level ==
              0,
        );
        await tester.tap(find.byTooltip('舞台设置'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await capturePracticeScreen(tester, 'stage-settings');
        final volume = tester.widget<Slider>(
          find.byKey(const Key('stage_master')),
        );
        volume.onChanged!(0);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('完成'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const Key('stage_play')));
        await _nativeUntil(
          tester,
          player,
          (s) =>
              s['isPlaying'] == true && s['master'] == 0 && s['leftRms'] == 0,
        );
        expect(
          tester
              .widget<StageSpeaker>(find.byKey(const Key('stage_left_speaker')))
              .level,
          0,
        );
        // Formal capture uses the same stage recorder, then review must never add practice time.
        await tester.tap(find.byKey(const Key('stage_play')));
        await _nativeUntil(tester, player, (s) => s['isPlaying'] == false);
        await tester.tap(find.byKey(const Key('stage_capture_start')));
        await tester.pumpAndSettle();
        await capturePracticeScreen(tester, 'stage-check');
        await tester.tap(find.text('开始'));
        await _until(
          tester,
          () =>
              find.byKey(const Key('stage_capture_stop')).evaluate().isNotEmpty,
        );
        await _nativeUntil(
          tester,
          player,
          (s) => s['isPlaying'] == true && (s['positionMs'] as num) > 1200,
        );
        await capturePracticeScreen(tester, 'stage-record');
        await tester.tap(find.byKey(const Key('stage_capture_stop')));
        await _until(
          tester,
          () => find
              .byKey(const Key('stage_capture_review'))
              .evaluate()
              .isNotEmpty,
        );
        await tester.tap(find.byKey(const Key('stage_capture_review')));
        await _until(
          tester,
          () => find
              .byKey(const Key('performance_review_play'))
              .evaluate()
              .isNotEmpty,
        );
        await _until(
          tester,
          () =>
              tester
                  .widget<FilledButton>(
                    find.byKey(const Key('performance_review_play')),
                  )
                  .onPressed !=
              null,
        );
        await capturePracticeScreen(tester, 'stage-review');
        await _tap(tester, find.byKey(const Key('performance_review_mix')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('performance_review_mic')), findsOneWidget);
        await capturePracticeScreen(tester, 'stage-review-mix');
        await _tap(tester, find.byKey(const Key('performance_review_apply')));
        await tester.pumpAndSettle();
        final beforeReview =
            (await database.select(database.practiceSessions).get()).fold<int>(
              0,
              (v, s) => v + s.activeDurationMilliseconds,
            );
        await tester.tap(find.byKey(const Key('performance_review_play')));
        await _until(tester, () => find.text('暂停回听').evaluate().isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (const bool.fromEnvironment('CAPTURE_TAKE_QA')) {
          debugPrint('PERFORMANCE_TAKE_QA_READY');
          await Future<void>.delayed(const Duration(seconds: 3));
        }
        await _tap(tester, find.byKey(const Key('performance_take_save')));
        await _until(
          tester,
          () => find.text('演奏已保存，可以从同曲演奏录音再次回听').evaluate().isNotEmpty,
        );
        await capturePracticeScreen(tester, 'stage-saved');
        if (const bool.fromEnvironment('PRACTICE_UI_QA')) {
          await _tap(tester, find.byKey(const Key('performance_take_export')));
          await _until(
            tester,
            () => find
                .byKey(const Key('performance_export_render'))
                .evaluate()
                .isNotEmpty,
          );
          await capturePracticeScreen(tester, 'stage-export');
          await _tap(
            tester,
            find.byKey(const Key('performance_export_render')),
          );
          await _until(
            tester,
            () => find
                .byKey(const Key('performance_export_save'))
                .evaluate()
                .isNotEmpty,
          );
          await capturePracticeScreen(tester, 'stage-exported');
          await tester.binding.handlePopRoute();
          await _until(
            tester,
            () => find
                .byKey(const Key('performance_take_export'))
                .evaluate()
                .isNotEmpty,
          );
        }
        final takes = await database.select(database.practiceRecordings).get();
        expect(takes.length, 1);
        expect(takes.single.kind, 'performanceTake');
        final context = jsonDecode(takes.single.performanceContextJson!) as Map;
        expect((context['preset'] as Map)['master'], 0);
        expect(context['deviceLatencyCalibrated'], false);
        expect(
          (await database.select(database.practiceSessions).get()).fold<int>(
            0,
            (v, s) => v + s.activeDurationMilliseconds,
          ),
          beforeReview,
        );
        await tester.binding.handlePopRoute();
        await _until(
          tester,
          () => find.byType(PerformanceReviewScreen).evaluate().isEmpty,
        );
        expect(find.byKey(const Key('stage_capture_start')), findsOneWidget);
        expect((await player.snapshot())['isPlaying'], isFalse);
        await tester.binding.handlePopRoute();
        await _until(
          tester,
          () => find.byType(PerformanceStageScreen).evaluate().isEmpty,
        );
        await _nativeUntil(tester, player, (s) => s['isLoaded'] == false);
        final sessions = await database.select(database.practiceSessions).get();
        expect(sessions.length, 2);
        expect(
          sessions.where((s) => s.id != before.id).single.completed,
          isTrue,
        );
        expect(
          sessions
              .singleWhere((s) => s.id == before.id)
              .activeDurationMilliseconds,
          before.activeDurationMilliseconds,
        );
        expect(controller.isPlaying, isFalse);
        await tester.binding.handlePopRoute();
        await _until(
          tester,
          () => find.byType(PerformancePrepareScreen).evaluate().isEmpty,
        );
        await _nativeUntil(tester, player, (s) => s['isLoaded'] == false);
        expect(controller.isPlaying, isFalse);
        expect(
          (controller.position.inMilliseconds - heldPosition).abs(),
          lessThan(250),
        );
        expect(
          tester
              .widget<VideoAnalysisPanel>(
                find.byType(VideoAnalysisPanel, skipOffstage: false),
              )
              .controller,
          same(controller),
        );
        expect(
          (await database.select(database.practiceSessions).get()).length,
          2,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await Future<void>.delayed(const Duration(milliseconds: 200));
      } finally {
        await tester.pumpWidget(const SizedBox());
        router.dispose();
        await player.stop();
        await activePrefs.delete(source.id);
        await mixPrefs.delete(source.id);
        await store.deleteTask('performance-task');
        for (final take
            in await database.select(database.practiceRecordings).get()) {
          await const MethodChannelPracticeAudioRecorder().deleteRecording(
            take.filePath,
          );
          await drafts.delete(take.id);
        }
        for (final draft in await drafts.list(source.id)) {
          await const MethodChannelPracticeAudioRecorder().deleteRecording(
            draft.filePath,
          );
          await drafts.delete(draft.id);
        }
        await database.close();
        if (await video.exists()) await video.delete();
      }
    },
  );
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 160; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail(
    'UI did not settle: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(" | ")}',
  );
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 20; i++) {
    if (target.evaluate().isNotEmpty) {
      await tester.ensureVisible(target);
      await tester.pump(const Duration(milliseconds: 250));
      if (target.hitTestable().evaluate().isNotEmpty) {
        await tester.tap(target);
        return;
      }
    } else {
      await tester.drag(find.byType(ListView).first, const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  fail('Control not reachable: $target');
}

Future<void> _nativeUntil(
  WidgetTester tester,
  AlgorithmMixPlatform player,
  bool Function(Map<String, Object?>) done,
) async {
  for (var i = 0; i < 100; i++) {
    final s = await player.snapshot();
    if (done(s)) return;
    await tester.pump(const Duration(milliseconds: 40));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('Native preview did not reach expected state');
}
