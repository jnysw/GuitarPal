import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/domain/practice_segment/practice_segment.dart';
import 'package:guitar_pal/features/player/application/practice_resume.dart';
import 'package:guitar_pal/features/player/practice_resume_providers.dart';
import 'package:guitar_pal/media/playback/loop_controller.dart';

void main() {
  const start = Duration(seconds: 2);
  const end = Duration(seconds: 6);
  const duration = Duration(seconds: 10);

  test(
    'round trips the complete checkpoint and validates its media bounds',
    () {
      const bookmark = PracticeResumeBookmark(
        sourceId: 'song',
        position: Duration(milliseconds: 3800),
        speed: .25,
        segmentId: 'segment',
        planId: 'plan',
        planSegmentId: 'segment',
        loopStart: start,
        loopEnd: end,
        loopEnabled: true,
      );
      final restored = PracticeResumeBookmark.decode(bookmark.encode())!;
      expect(restored, bookmark);
      final loop = LoopController();
      restored.applyLoop(loop, duration);
      expect(loop.start, start);
      expect(loop.end, end);
      expect(loop.enabled, isTrue);
      expect(loop.totalCompletedLoops, 0);

      const shorterVideo = Duration(seconds: 3);
      restored.applyLoop(loop, shorterVideo);
      expect(restored.positionFor(shorterVideo), shorterVideo);
      expect(loop.start, start);
      expect(loop.end, isNull);
      expect(loop.enabled, isFalse);
      expect(PracticeResumeBookmark.decode('malformed'), isNull);
      expect(PracticeResumeBookmark.decode('{"version":99}'), isNull);
    },
  );

  test(
    'initial settings do not overwrite history until a real change',
    () async {
      const existing = PracticeResumeBookmark(
        sourceId: 'previous',
        position: start,
        speed: 1,
      );
      final store = _MemoryStore(existing);
      final container = ProviderContainer(
        overrides: [practiceResumeStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      expect(await container.read(practiceResumeProvider.future), existing);
      final segment = PracticeSegment(
        id: 'segment',
        sourceId: 'next',
        title: '副歌',
        start: start,
        end: end,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final loop = LoopController()
        ..setRange(LoopRange(start: segment.start, end: segment.end));
      final tracker = PracticeResumeBinding(
        container.read(practiceResumeProvider.notifier),
        sourceId: 'next',
        initialSegment: segment,
      );
      void observe(Duration position, {bool initial = false}) {
        tracker.observe(
          position: position,
          duration: duration,
          speed: .75,
          isPlaying: false,
          loop: loop,
          initial: initial,
          planId: 'plan',
        );
      }

      observe(start, initial: true);
      observe(start);
      await tracker.checkpoint();
      expect(store.saved, existing);

      observe(const Duration(seconds: 4));
      loop.setEnabled(false);
      observe(const Duration(seconds: 5));
      await tracker.checkpoint();
      expect(await container.read(practiceResumeProvider.future), store.saved);
      expect(store.saved!.sourceId, 'next');
      expect(store.saved!.position, const Duration(seconds: 5));
      expect(store.saved!.speed, .75);
      expect(store.saved!.segmentId, segment.id);
      expect(store.saved!.loopEnabled, isFalse);
    },
  );

  test(
    'an older player cannot overwrite the current practice on exit',
    () async {
      final store = _MemoryStore(null);
      final container = ProviderContainer(
        overrides: [practiceResumeStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await container.read(practiceResumeProvider.future);
      final controller = container.read(practiceResumeProvider.notifier);
      final old = PracticeResumeBinding(controller, sourceId: 'old');
      final latest = PracticeResumeBinding(controller, sourceId: 'latest');

      void observe(PracticeResumeBinding tracker, Duration position) {
        tracker.observe(
          position: position,
          duration: duration,
          speed: 1,
          isPlaying: true,
          loop: LoopController(),
        );
      }

      observe(old, start);
      await old.checkpoint();
      observe(old, end);
      observe(latest, start);
      await latest.checkpoint();
      await old.checkpoint();
      expect(store.saved!.sourceId, 'latest');
    },
  );
}

class _MemoryStore implements PracticeResumeStore {
  _MemoryStore(this.saved);

  PracticeResumeBookmark? saved;

  @override
  Future<PracticeResumeBookmark?> load() async => saved;

  @override
  Future<void> save(PracticeResumeBookmark bookmark) async {
    saved = bookmark;
  }
}
