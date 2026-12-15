import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/domain/practice_plan/calendar_date.dart';
import 'package:guitar_pal/domain/practice_segment/practice_segment.dart';
import 'package:guitar_pal/domain/practice_session/practice_session.dart';
import 'package:guitar_pal/domain/practice_session/practice_session_repository.dart';
import 'package:guitar_pal/features/plans/application/practice_player_session_tracker.dart';
import 'package:guitar_pal/features/plans/application/practice_session_service.dart';
import 'package:guitar_pal/media/playback/loop_controller.dart';

void main() {
  final origin = DateTime(2026, 12, 5, 12);
  late DateTime now;
  late _SessionRepository repository;
  late PracticeSessionService service;

  PracticeSegment segment(String id) => PracticeSegment(
    id: id,
    sourceId: 'song',
    title: id,
    start: const Duration(seconds: 2),
    end: const Duration(seconds: 4),
    createdAt: origin,
    updatedAt: origin,
  );

  final a = segment('a');
  final b = segment('b');
  late LoopController loop;

  void advance(int seconds) => now = now.add(Duration(seconds: seconds));

  setUp(() {
    now = origin;
    repository = _SessionRepository();
    service = PracticeSessionService(repository, clock: () => now);
    loop = LoopController(tolerance: Duration.zero);
  });

  void useSegment(PracticePlayerSessionTracker tracker, PracticeSegment value) {
    tracker.selectSegment(value);
    loop.setRange(LoopRange(start: value.start, end: value.end));
    tracker.observe(isPlaying: true, loop: loop);
  }

  void finishLoop(PracticePlayerSessionTracker tracker) {
    loop.seekTargetFor(loop.start!, isAdvancing: true);
    loop.seekTargetFor(loop.end!, isAdvancing: true);
    tracker.observe(isPlaying: true, loop: loop);
  }

  test(
    'switches away from a segment plan and resumes the same plan on return',
    () async {
      final tracker = PracticePlayerSessionTracker(
        service,
        sourceId: 'song',
        planId: 'plan',
        initialSegment: a,
      );

      useSegment(tracker, a);
      advance(2);
      finishLoop(tracker);

      // B has the same time range as A, but is a separate saved segment.
      useSegment(tracker, b);
      expect(tracker.activePlanId, isNull);
      advance(3);
      finishLoop(tracker);
      await tracker.checkpoint();
      final planCheckpoint = repository.sessions.values.singleWhere(
        (session) => session.planId == 'plan',
      );
      expect(planCheckpoint.activeDuration, const Duration(seconds: 2));
      expect(planCheckpoint.loopCount, 1);

      useSegment(tracker, a);
      expect(tracker.activePlanId, 'plan');
      advance(4);
      finishLoop(tracker);
      await tracker.finish();

      expect(repository.sessions, hasLength(2));
      final plan = repository.sessions[planCheckpoint.id]!;
      expect(plan.segmentId, a.id);
      expect(plan.activeDuration, const Duration(seconds: 6));
      expect(plan.loopCount, 2);
      expect(plan.completed, isTrue);
      final free = repository.sessions.values.singleWhere(
        (session) => session.planId == null,
      );
      expect(free.segmentId, b.id);
      expect(free.activeDuration, const Duration(seconds: 3));
      expect(free.loopCount, 1);
      expect(free.completed, isTrue);
    },
  );

  test(
    'manual markers and background playback do not advance a segment plan',
    () async {
      final tracker = PracticePlayerSessionTracker(
        service,
        sourceId: 'song',
        planId: 'plan',
        initialSegment: a,
      );
      useSegment(tracker, a);
      advance(2);
      tracker.suspend();
      advance(10);
      finishLoop(tracker);
      await tracker.checkpoint();
      tracker.resume();
      tracker.observe(isPlaying: true, loop: loop);
      advance(3);
      loop.setEnd(const Duration(seconds: 6));
      tracker.observe(isPlaying: true, loop: loop);
      expect(tracker.activePlanId, isNull);
      advance(2);
      finishLoop(tracker);
      await tracker.finish();

      final planned = repository.sessions.values.singleWhere(
        (session) => session.planId == 'plan',
      );
      expect(planned.activeDuration, const Duration(seconds: 5));
      expect(planned.loopCount, 0);
      final free = repository.sessions.values.singleWhere(
        (session) => session.planId == null,
      );
      expect(free.segmentId, isNull);
      expect(free.activeDuration, const Duration(seconds: 2));
      expect(free.loopCount, 1);
    },
  );

  test(
    'a whole-song plan uses one recording session across segment switches',
    () async {
      final tracker = PracticePlayerSessionTracker(
        service,
        sourceId: 'song',
        planId: 'whole-song',
      );
      useSegment(tracker, a);
      advance(2);
      finishLoop(tracker);
      useSegment(tracker, b);
      advance(3);
      finishLoop(tracker);
      await tracker.finish();

      final planned = repository.sessions.values.single;
      expect(planned.planId, 'whole-song');
      expect(planned.segmentId, isNull);
      expect(planned.activeDuration, const Duration(seconds: 5));
      expect(planned.loopCount, 2);
    },
  );
}

class _SessionRepository implements PracticeSessionRepository {
  final sessions = <String, PracticeSession>{};

  @override
  Future<void> save(PracticeSession session) async {
    sessions[session.id] = session;
  }

  @override
  Stream<List<PracticeSession>> watchAll() =>
      Stream.value(sessions.values.toList());

  @override
  Stream<List<PracticeSession>> watchForDate(CalendarDate date) => Stream.value(
    sessions.values.where((session) => session.practiceDate == date).toList(),
  );

  @override
  Stream<List<PracticeSession>> watchBetween(
    CalendarDate start,
    CalendarDate end,
  ) => Stream.value(
    sessions.values.where((session) {
      final date = session.practiceDate;
      return date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
    }).toList(),
  );
}
