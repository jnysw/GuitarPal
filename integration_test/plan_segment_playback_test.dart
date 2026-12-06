import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:guitar_pal/core/database/app_database.dart' as db;
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/domain/practice_plan/calendar_date.dart';
import 'package:guitar_pal/domain/practice_plan/practice_plan.dart';
import 'package:guitar_pal/domain/practice_plan/practice_plan_progress.dart';
import 'package:guitar_pal/domain/practice_segment/practice_segment.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/features/library/data/drift_practice_source_repository.dart';
import 'package:guitar_pal/features/plans/application/practice_session_service.dart';
import 'package:guitar_pal/features/plans/data/drift_practice_plan_repository.dart';
import 'package:guitar_pal/features/plans/data/drift_practice_session_repository.dart';
import 'package:guitar_pal/features/plans/practice_plan_providers.dart';
import 'package:guitar_pal/features/player/practice_player_screen.dart';
import 'package:guitar_pal/features/player/widgets/practice_workspace.dart';
import 'package:guitar_pal/features/segments/data/drift_practice_segment_repository.dart';

import 'support/video_analysis_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('attributes only the target A-B segment to its plan', (
    tester,
  ) async {
    final database = db.AppDatabase(NativeDatabase.memory());
    final directory = await Directory.systemTemp.createTemp('plan_playback_');
    var now = DateTime(2026, 12, 5, 12);
    final sessions = DriftPracticeSessionRepository(database);
    try {
      final video = await File('${directory.path}/practice.m4v')
          .writeAsBytes(base64Decode(videoAnalysisFixtureBase64), flush: true);
      const sourceId = 'practice-video';
      await DriftPracticeSourceRepository(database).save(
        PracticeSource(
          id: sourceId,
          platform: SourcePlatform.local,
          kind: SourceKind.video,
          canonicalUri: Uri.file(video.path),
          title: '片段计划测试',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final target = PracticeSegment(
        id: 'target',
        sourceId: sourceId,
        title: '计划片段',
        start: const Duration(milliseconds: 800),
        end: const Duration(seconds: 2),
        createdAt: now,
        updatedAt: now,
      );
      final other = PracticeSegment(
        id: 'other',
        sourceId: sourceId,
        title: '自由片段',
        start: const Duration(seconds: 4),
        end: const Duration(milliseconds: 5700),
        createdAt: now,
        updatedAt: now,
      );
      final segments = DriftPracticeSegmentRepository(database);
      await segments.save(target);
      await segments.save(other);
      final date = CalendarDate.fromDateTime(now);
      final plan = PracticePlan(
        id: 'target-plan',
        name: '目标片段计划',
        sourceId: sourceId,
        segmentId: target.id,
        goal: const PracticeGoal.loops(3),
        startDate: date,
        endDate: date,
        repeatWeekdays: {date.weekday},
        createdAt: now,
        updatedAt: now,
      );
      await DriftPracticePlanRepository(database).save(plan);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            practiceSessionServiceProvider.overrideWithValue(
              PracticeSessionService(sessions, clock: () => now),
            ),
          ],
          child: MaterialApp(
            home: PracticePlayerRouteScreen(
              sourceId: sourceId,
              planId: plan.id,
            ),
          ),
        ),
      );
      final workspace = find.byType(PracticeWorkspace);
      await _waitFor(tester, () => workspace.evaluate().isNotEmpty);
      final controller = tester.widget<PracticeWorkspace>(workspace).controller;
      await _waitFor(
        tester,
        () =>
            controller.isReady &&
            controller.loopController.start == target.start,
      );

      final slider = find.byKey(const Key('local_video_position_slider'));
      final sliderRect = tester.getRect(slider);
      await tester.dragFrom(
        Offset(sliderRect.left + sliderRect.width * .15, sliderRect.center.dy),
        Offset(sliderRect.width * .28, 0),
      );
      await _waitFor(tester, () => controller.position > target.end);
      await controller.requestSnapshot();
      expect(controller.isPlaying, isFalse);
      expect(controller.loopController.totalCompletedLoops, 0);

      await tester.tap(find.byKey(const Key('practice_section_3')));
      Future<void> select(PracticeSegment segment) async {
        final card = find.text(segment.title);
        await _waitFor(tester, () => card.evaluate().isNotEmpty);
        await tester.ensureVisible(card);
        await tester.pump();
        await tester.tap(card);
        await _waitFor(
          tester,
          () =>
              controller.loopController.start == segment.start &&
              controller.loopController.end == segment.end &&
              (controller.position - segment.start).abs() <
                  const Duration(milliseconds: 250),
        );
      }

      final playPause = find.byKey(const Key('local_video_play_pause'));
      Future<int> practice(Duration activeDuration) async {
        final previousLoops = controller.loopController.totalCompletedLoops;
        await tester.tap(playPause);
        await _waitFor(tester, () => controller.isPlaying);
        now = now.add(activeDuration);
        await _waitFor(
          tester,
          () =>
              controller.isPlaying &&
              controller.loopController.totalCompletedLoops > previousLoops,
        );
        await tester.pump();
        await tester.tap(playPause);
        await _waitFor(tester, () => !controller.isPlaying);
        return controller.loopController.totalCompletedLoops - previousLoops;
      }

      await select(target);
      final firstTargetLoops = await practice(const Duration(seconds: 2));
      await select(other);
      final otherLoops = await practice(const Duration(seconds: 3));
      await select(target);
      final lastTargetLoops = await practice(const Duration(seconds: 4));

      await tester.pumpWidget(const SizedBox.shrink());
      final recorded = await sessions
          .watchAll()
          .firstWhere(
            (items) =>
                items.length >= 2 && items.every((item) => item.completed),
          )
          .timeout(const Duration(seconds: 5));
      final planProgress = PracticePlanProgress(plan: plan, sessions: recorded);
      expect(planProgress.completedDuration, const Duration(seconds: 6));
      expect(planProgress.completedLoops, firstTargetLoops + lastTargetLoops);
      final freePractice = recorded.singleWhere((item) => item.planId == null);
      expect(freePractice.segmentId, other.id);
      expect(freePractice.activeDuration, const Duration(seconds: 3));
      expect(freePractice.loopCount, otherLoops);
      expect(
        recorded.every(
          (item) => item.segmentId == target.id || item == freePractice,
        ),
        isTrue,
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await database.close();
      await directory.delete(recursive: true);
    }
  }, skip: !Platform.isAndroid);
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  do {
    await tester.pump();
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 30));
  } while (DateTime.now().isBefore(deadline));
  fail('The native video player did not reach the requested state.');
}
