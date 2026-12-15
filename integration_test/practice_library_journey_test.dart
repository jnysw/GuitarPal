import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/practice_screen_capture.dart';

import 'package:guitar_pal/app/router.dart';
import 'package:guitar_pal/core/database/app_database.dart' as db;
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/core/platform/local_video_gateway.dart';
import 'package:guitar_pal/domain/practice_plan/calendar_date.dart';
import 'package:guitar_pal/domain/practice_segment/practice_segment.dart';
import 'package:guitar_pal/domain/practice_session/practice_session.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/features/library/data/drift_practice_source_repository.dart';
import 'package:guitar_pal/features/library/data/song_collections.dart';
import 'package:guitar_pal/features/library/presentation/landscape_library.dart';
import 'package:guitar_pal/features/plans/data/drift_practice_session_repository.dart';
import 'package:guitar_pal/features/segments/data/drift_practice_segment_repository.dart';
import 'package:guitar_pal/media/metadata/source_metadata.dart';
import 'package:guitar_pal/media/metadata/source_metadata_providers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'library to folder, search, segment goal and both import previews',
    (tester) async {
      final database = db.AppDatabase(NativeDatabase.memory());
      final source = DriftPracticeSourceRepository(database);
      final sessions = DriftPracticeSessionRepository(database);
      final segments = DriftPracticeSegmentRepository(database);
      final store = SongCollectionStore(database);
      final now = DateTime.now();
      final folder = await store.saveName('指弹练习');
      final second = await store.saveName('弹唱曲集');
      final items = ['晴天', '小星星', '奇妙能力歌'];
      for (final (i, title) in items.indexed) {
        final id = 'source-$i';
        await source.save(
          PracticeSource(
            id: id,
            title: title,
            canonicalUri: Uri.file('/fixtures/$id.mp4'),
            kind: SourceKind.video,
            platform: SourcePlatform.local,
            duration: const Duration(minutes: 2, seconds: 40),
            note: i == 0 ? '换 G 前先松开食指。' : null,
            createdAt: now.subtract(Duration(minutes: i)),
            updatedAt: now,
            completedAt: i == 1 ? now : null,
          ),
        );
        await store.add(i == 1 ? second : folder, [id]);
        if (i == 2) continue;
        for (final (j, name) in ['前奏', '主歌换指', '副歌 A', '副歌 B'].indexed) {
          final clip = 'segment-$i-$j';
          final at = now.subtract(Duration(minutes: 20 * i + j + 10));
          await segments.save(
            PracticeSegment(
              id: clip,
              sourceId: id,
              title: name,
              start: Duration(seconds: j * 21),
              end: Duration(seconds: j * 21 + 20),
              note: j == 2 ? '先慢弹两遍' : null,
              preferredSpeed: .75,
              createdAt: at,
              updatedAt: at,
            ),
          );
          if (i == 0 && j > 1) continue;
          await sessions.save(
            PracticeSession(
              id: 'session-$clip',
              sourceId: id,
              segmentId: clip,
              startedAt: at,
              endedAt: at.add(const Duration(seconds: 40)),
              practiceDate: CalendarDate.fromDateTime(at),
              activeDuration: const Duration(seconds: 40),
              loopCount: 2,
              completed: true,
            ),
          );
        }
      }
      final gateway = _Picker();
      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> until(Finder target) async {
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (target.evaluate().isNotEmpty) return;
        }
        fail('Not found: $target');
      }

      Future<void> tap(Finder target) async {
        await until(target);
        await tester.ensureVisible(target.first);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(target.first);
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 500));
      }

      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              localVideoGatewayProvider.overrideWithValue(gateway),
              sourceMetadataLoaderProvider.overrideWithValue(
                const NoopSourceMetadataLoader(),
              ),
            ],
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              routerConfig: appRouter,
            ),
          ),
        );
        await until(key('library_source_source-0'));
        await until(find.text('指弹练习'));
        await capturePracticeScreen(tester, 'journey-library');
        await tap(find.text('指弹练习'));
        await until(key('collection_add_songs'));
        await capturePracticeScreen(tester, 'journey-collection');
        expect(find.text('奇妙能力歌'), findsWidgets);
        await back();
        await tap(key('library_filter_button'));
        await until(key('library_search_field'));
        await capturePracticeScreen(tester, 'journey-search');
        await tester.enterText(key('library_search_field'), '副歌 A');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 550));
        await tap(key('library_apply_filters'));
        await until(key('library_source_source-0'));
        expect(key('library_source_source-2'), findsNothing);
        await tap(key('library_source_source-0'));
        await until(key('source_detail_add_to_plan'));
        await until(find.text('练习中'));
        expect(find.text('继续练习'), findsOneWidget);
        await capturePracticeScreen(tester, 'journey-detail');
        await tap(key('source_detail_add_to_plan'));
        await until(key('quick_plan_save'));
        await tap(key('plan_choose_segment'));
        await tap(find.text('副歌 A'));
        await tap(find.text('30 分钟'));
        await capturePracticeScreen(tester, 'journey-plan');
        await tap(key('quick_plan_save'));
        await until(key('source_detail_add_to_plan'));
        final plan =
            (await database.select(database.practicePlans).get()).single;
        expect(plan.segmentId, 'segment-0-2');
        expect(plan.sourceId, 'source-0');
        expect(
          plan.targetDurationMilliseconds,
          const Duration(minutes: 30).inMilliseconds,
        );
        expect(plan.startDay, plan.endDay);
        await back();
        await until(key('library_navigation'));
        // A success notice must never block another import.
        expect(key('navigation_create').hitTestable(), findsOneWidget);
        if (const bool.fromEnvironment('PRACTICE_UI_QA')) {
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
        }
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
        ]);
        await until(find.byType(LandscapeLibrary));
        await capturePracticeScreen(tester, 'journey-landscape');
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
        ]);
        await until(key('navigation_create'));
        await tap(key('navigation_create'));
        await until(key('create_local_file'));
        await capturePracticeScreen(tester, 'journey-create');
        await tap(key('create_local_file'));
        // The choice of 文件 itself opens the system picker exactly once.
        await until(key('local_video_title_field'));
        await capturePracticeScreen(tester, 'journey-local');
        await back();
        expect(gateway.discarded, ['/fixtures/draft.mp4']);
        await until(key('create_share_text_field'));
        await tester.enterText(
          key('create_share_text_field'),
          'https://www.bilibili.com/video/BV1xx411c7mD',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 500));
        await tap(key('create_continue_button'));
        await until(key('shared_source_title'));
        await tester.enterText(key('shared_source_title'), '晴天 · 前奏教学');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 500));
        await capturePracticeScreen(tester, 'journey-review');
        await tap(key('plan_shared_source'));
        await until(key('plan_name_field'));
        await capturePracticeScreen(tester, 'journey-import-plan');
        await tap(key('plan_segment_dropdown'));
        await capturePracticeScreen(tester, 'journey-scope');
        await tap(key('plan_create_segment'));
        await tester.enterText(key('practice_segment_editor_title'), '前奏换把');
        await tester.enterText(
          key('practice_segment_editor_start'),
          '0:04.125',
        );
        await tester.enterText(key('practice_segment_editor_end'), '0:16.750');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 500));
        await capturePracticeScreen(tester, 'journey-new-segment');
        await tap(key('practice_segment_editor_save'));
        await until(find.textContaining('前奏换把 · '));
        await tap(key('plan_save_button'));
        await until(key('plan_ready_edit'));
        await capturePracticeScreen(tester, 'journey-ready');
        await tap(key('plan_ready_edit'));
        await until(key('plan_name_field'));
        await tester.enterText(key('plan_name_field'), '晴天 · 每日十次');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 500));
        await tap(key('plan_save_button'));
        await until(key('plan_ready_edit'));
        await until(find.text('晴天 · 每日十次'));
        await tap(find.text('返回练习库'));
        await until(key('navigation_create'));
        await tester.pump(const Duration(milliseconds: 450));
        final rows = await database.select(database.practiceSources).get();
        expect(rows, hasLength(4));
        final imported = rows.singleWhere((v) => v.title == '晴天 · 前奏教学');
        final plans = await database.select(database.practicePlans).get();
        expect(plans, hasLength(2));
        final attached = plans.singleWhere((v) => v.sourceId == imported.id);
        expect(attached.name, '晴天 · 每日十次');
        final clip = await segments.getById(attached.segmentId!);
        expect(clip?.start, const Duration(milliseconds: 4125));
        expect(clip?.end, const Duration(milliseconds: 16750));
        expect(tester.takeException(), isNull);
      } finally {
        await SystemChrome.setPreferredOrientations(const []);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
        await database.close();
      }
    },
  );
}

class _Picker implements LocalVideoGateway {
  final discarded = <String>[];
  @override
  Future<LocalVideoFileInfo?> pickVideo(LocalVideoPickOrigin origin) async =>
      const LocalVideoFileInfo(
        path: '/fixtures/draft.mp4',
        displayName: '晴天 · 弹唱示范.mp4',
        sizeBytes: 8721495,
        duration: Duration(minutes: 2, seconds: 40),
        width: 1920,
        height: 1080,
      );
  @override
  Future<void> discardDraft(String draftPath) async => discarded.add(draftPath);
  @override
  Future<LocalVideoFileInfo> commitDraft({
    required String draftPath,
    required String sourceId,
  }) async => throw UnimplementedError();
  @override
  Future<void> deleteManagedVideo(String path) async =>
      throw UnimplementedError();
}
