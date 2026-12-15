import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:guitar_pal/app/router.dart';
import 'package:guitar_pal/core/database/app_database.dart' as db;
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/features/library/data/drift_practice_source_repository.dart';
import 'package:guitar_pal/features/player/application/practice_resume.dart';
import 'package:guitar_pal/features/player/practice_resume_providers.dart';
import 'package:guitar_pal/features/player/widgets/practice_workspace.dart';
import 'package:guitar_pal/media/playback/loop_controller.dart';

import 'support/practice_screen_capture.dart';
import 'support/video_analysis_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Home and library resume local playback paused at the last practice state',
    (tester) async {
      final database = db.AppDatabase(NativeDatabase.memory());
      final directory = await Directory.systemTemp.createTemp(
        'resume_practice_',
      );
      final store = _ResumeStore();
      try {
        final video = await File(
          '${directory.path}/resume.m4v',
        ).writeAsBytes(base64Decode(videoAnalysisFixtureBase64), flush: true);
        final now = DateTime.now();
        const sourceId = 'resume-source';
        await DriftPracticeSourceRepository(database).save(
          PracticeSource(
            id: sourceId,
            platform: SourcePlatform.local,
            kind: SourceKind.video,
            canonicalUri: Uri.file(video.path),
            title: '续练样本',
            createdAt: now,
            updatedAt: now,
          ),
        );
        appRouter.go('/today');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              practiceResumeStoreProvider.overrideWithValue(store),
            ],
            child: MaterialApp.router(routerConfig: appRouter),
          ),
        );
        await tester.pumpAndSettle();
        unawaited(appRouter.push<void>('/practice/$sourceId'));
        final workspace = find.byType(PracticeWorkspace);
        await _waitFor(tester, () => workspace.evaluate().isNotEmpty);
        final first = tester.widget<PracticeWorkspace>(workspace).controller;
        await _waitFor(
          tester,
          () => first.isReady && first.duration.inSeconds > 4,
        );
        await tester.pump(const Duration(milliseconds: 350));
        await capturePracticeScreen(tester, 'studio-welcome');
        expect(first.isPlaying, isFalse);
        expect(first.position, Duration.zero);
        expect(store.bookmark, isNull);
        expect(await database.select(database.practiceSessions).get(), isEmpty);
        final range = LoopRange(
          start: const Duration(milliseconds: 500),
          end: const Duration(seconds: 4),
        );
        await first.activateLoopRange(range);
        await first.setSpeed(1.25);
        await tester.pump(const Duration(milliseconds: 350));
        expect(first.isPlaying, isFalse);
        expect(first.loopController.totalCompletedLoops, 0);
        await first.seek(const Duration(seconds: 2));
        await first.play();
        await _waitFor(
          tester,
          () => first.isPlaying && first.position.inSeconds >= 2,
        );
        await first.pause();
        await _waitFor(tester, () => !first.isPlaying);
        final pausedPosition = first.position;

        appRouter.pop();
        final resume = find.byKey(const Key('today_resume_practice'));
        await _waitFor(
          tester,
          () => resume.hitTestable().evaluate().isNotEmpty,
        );
        expect(store.bookmark?.sourceId, sourceId);
        expect(store.bookmark?.speed, closeTo(1.25, .01));
        await tester.tap(resume);
        await _waitFor(tester, () => workspace.evaluate().isNotEmpty);
        final restored = tester.widget<PracticeWorkspace>(workspace).controller;
        expect(restored, isNot(same(first)));
        await _waitFor(tester, () {
          final loop = restored.loopController;
          return restored.isReady &&
              loop.start == range.start &&
              loop.end == range.end &&
              (restored.speed - 1.25).abs() < .01 &&
              (restored.position - pausedPosition).abs() <
                  const Duration(milliseconds: 300);
        });
        expect(restored.isPlaying, isFalse);
        expect(restored.loopController.enabled, isTrue);
        expect(restored.loopController.totalCompletedLoops, 0);

        appRouter.pop();
        await _waitFor(
          tester,
          () => resume.hitTestable().evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(const Key('navigation_library')));
        final hero = find.byKey(const Key('library_resume_practice'));
        await _waitFor(
          tester,
          () =>
              hero.hitTestable().evaluate().isNotEmpty &&
              find.text('已暂存').evaluate().isNotEmpty,
        );
        await tester.tap(hero);
        await _waitFor(tester, () => workspace.evaluate().isNotEmpty);
        final library = tester.widget<PracticeWorkspace>(workspace).controller;
        await _waitFor(
          tester,
          () =>
              library.isReady &&
              (library.speed - 1.25).abs() < .01 &&
              (library.position - pausedPosition).abs() <
                  const Duration(milliseconds: 300),
        );
        expect(library.loopController.start, range.start);
        expect(library.loopController.end, range.end);
        expect(library.loopController.enabled, isTrue);
        expect(library.loopController.totalCompletedLoops, 0);
        expect(library.isPlaying, isFalse);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
        appRouter.go('/today');
        await database.close();
        await directory.delete(recursive: true);
      }
    },
    skip: !Platform.isAndroid,
  );
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  do {
    await tester.pump();
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 45));
  } while (DateTime.now().isBefore(deadline));
  fail('The resumable player did not reach the requested state.');
}

class _ResumeStore implements PracticeResumeStore {
  PracticeResumeBookmark? bookmark;

  @override
  Future<PracticeResumeBookmark?> load() async => bookmark;

  @override
  Future<void> save(PracticeResumeBookmark value) async => bookmark = value;
}
