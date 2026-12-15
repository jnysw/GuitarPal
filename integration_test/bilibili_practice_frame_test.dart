import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:guitar_pal/features/player/bilibili_web_player_screen.dart';
import 'package:guitar_pal/core/database/app_database.dart';
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart'
    as domain;
import 'package:guitar_pal/features/library/data/drift_practice_source_repository.dart';
import 'package:guitar_pal/features/player/practice_player_screen.dart';
import 'package:guitar_pal/features/segments/presentation/practice_segment_progress_slider.dart';

import 'support/practice_screen_capture.dart';
import 'support/video_analysis_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Bilibili keeps the WebView and A/B points while rotating, recording tab and fullscreen',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final now = DateTime.now();
      final source = domain.PracticeSource(
        id: 'bili-practice-ui',
        externalId: 'BV1xx411c7mD',
        platform: domain.SourcePlatform.bilibili,
        kind: domain.SourceKind.webReference,
        title: '晴天',
        canonicalUri: Uri.parse('https://www.bilibili.com/video/BV1xx411c7mD'),
        createdAt: now,
        updatedAt: now,
      );
      Finder key(String name) => find.byKey(Key(name));
      Future<void> until(String step, bool Function() condition) async {
        for (var i = 0; i < 95; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          if (condition()) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail('Bilibili fixture timed out at $step');
      }

      Future<void> tap(String id) async {
        final finder = key(id);
        await until(id, () => finder.evaluate().isNotEmpty);
        await tester.ensureVisible(finder);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(finder);
        await tester.pump(const Duration(milliseconds: 240));
      }

      try {
        await DriftPracticeSourceRepository(db).save(source);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              bilibiliPageLoaderProvider.overrideWithValue(
                (web, _) => web.loadHtmlString(
                  '<html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>'
                  '<body style="margin:0;background:black"><video playsinline preload="auto" '
                  'style="width:100%;height:100%" src="data:video/mp4;base64,$videoAnalysisFixtureBase64"></video></body></html>',
                  baseUrl: 'https://player.bilibili.com/fixture',
                ),
              ),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: PracticePlayerScreen(source: source),
            ),
          ),
        );
        final surface = key('bilibili_web_player_surface');
        await until('web surface', () => surface.evaluate().isNotEmpty);
        final element = tester.element(surface);
        PracticeSegmentProgressSlider progress() =>
            tester.widget<PracticeSegmentProgressSlider>(
              find.byType(PracticeSegmentProgressSlider),
            );
        await until(
          'loaded',
          () =>
              (progress().duration.inMilliseconds - 8000).abs() < 150 &&
              progress().enabled,
        );
        await tap('bilibili_play_pause');
        await until('playing', () => progress().position.inMilliseconds >= 180);
        await tap('bilibili_play_pause');
        await until('paused', () => find.byTooltip('播放').evaluate().isNotEmpty);
        Future<void> seek(int ms) async {
          progress().onChangeEnd!(ms.toDouble());
          await until(
            'seek $ms',
            () => (progress().position.inMilliseconds - ms).abs() < 200,
          );
        }

        await seek(1400);
        await tap('bilibili_set_loop_a');
        await seek(5550);
        await tap('bilibili_set_loop_b');
        await tap('practice_loop_switch');
        expect(progress().activeLoop!.enabled, isTrue);
        await capturePracticeScreen(tester, 'bili-loop');
        await tap('practice_volume_settings');
        await tap('playback_volume_mute');
        await until('muted', () => find.text('0%').evaluate().isNotEmpty);
        await tap('playback_volume_mute');
        await until('restored', () => find.text('100%').evaluate().isNotEmpty);
        await tester.binding.handlePopRoute();
        await until(
          'volume closed',
          () => key('playback_volume_slider').evaluate().isEmpty,
        );
        await tap('practice_speed_settings');
        await tap('precise_playback_speed_preset_75');
        await until('speed', () => find.text('0.75×').evaluate().isNotEmpty);
        await tester.binding.handlePopRoute();
        await until(
          'speed closed',
          () => key('precise_playback_speed_control').evaluate().isEmpty,
        );
        expect(tester.element(surface), same(element));
        expect(progress().activeLoop!.enabled, isTrue);
        await tap('online_section_recording');
        expect(key('practice_recording_start'), findsOneWidget);
        await tap('online_section_segments');
        expect(find.text('还没有练习片段'), findsOneWidget);
        await tap('online_section_loop');
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
        ]);
        await until(
          'landscape',
          () =>
              MediaQuery.orientationOf(tester.element(surface)) ==
              Orientation.landscape,
        );
        await tester.pump(const Duration(milliseconds: 550));
        expect(tester.element(surface), same(element));
        expect(key('practice_loop_switch').hitTestable(), findsOneWidget);
        expect(key('bilibili_play_pause').hitTestable(), findsOneWidget);
        await capturePracticeScreen(tester, 'bili-landscape');
        await tap('bilibili_app_fullscreen');
        await until(
          'fullscreen',
          () =>
              key('bilibili_exit_app_fullscreen')
                  .hitTestable()
                  .evaluate()
                  .isNotEmpty,
        );
        expect(tester.element(surface), same(element));
        await tap('bilibili_exit_app_fullscreen');
        await until(
          'restore',
          () => key('bilibili_play_pause').hitTestable().evaluate().isNotEmpty,
        );
        expect(tester.element(surface), same(element));
        expect(progress().activeLoop!.enabled, isTrue);
        expect(progress().activeLoop!.completedLoops, 0);
        expect(tester.takeException(), isNull);
      } finally {
        await SystemChrome.setPreferredOrientations(const []);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
        await db.close();
      }
    },
  );
}
