import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/core/database/app_database.dart' as db;
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/domain/practice_plan/calendar_date.dart';
import 'package:guitar_pal/domain/practice_segment/practice_segment.dart';
import 'package:guitar_pal/domain/practice_session/practice_session.dart';
import 'package:guitar_pal/features/library/data/drift_practice_source_repository.dart';
import 'package:guitar_pal/features/library/data/song_collections.dart';
import 'package:guitar_pal/features/library/domain/song_progress.dart';

void main() {
  final now = DateTime.utc(2026, 12, 15);
  final title = PracticeSource(
    id: 'song',
    title: 'Intro',
    kind: SourceKind.video,
    platform: SourcePlatform.local,
    createdAt: now,
    updatedAt: now,
  );
  late db.AppDatabase database;
  late SongCollectionStore store;
  late DriftPracticeSourceRepository repo;
  setUp(() {
    database = db.AppDatabase(NativeDatabase.memory());
    store = SongCollectionStore(database);
    repo = DriftPracticeSourceRepository(database);
  });
  tearDown(() => database.close());

  test('organising, archiving, unarchiving and deleting a collection never deletes the song', () async {
    await repo.save(title);
    final f = await store.saveName('  指弹  ');
    final g = await store.saveName('弹唱');
    expect((await store.watch().first).byId(f)?.name, '指弹');
    await expectLater(store.saveName('指弹'), throwsFormatException);
    await expectLater(store.saveName('  '), throwsFormatException);
    await store.saveName('我的指弹', id: f);
    await store.add(f, ['song', 'song']);
    await store.add(g, ['song']);
    final loaded = await store.watch().first;
    expect(loaded.byId(f)?.name, '我的指弹');
    expect(loaded.byId(g)?.sourceIds, {'song'});
    await store.setArchived(['song'], true);
    expect((await store.watch().first).archived, {'song'});
    await store.setArchived(['song'], false);
    final restored = await store.watch().first;
    expect(restored.archived, isEmpty);
    expect(restored.byId(f)?.sourceIds, {'song'});
    await store.remove(f, ['song']);
    expect((await store.watch().first).byId(f)?.sourceIds, isEmpty);
    await store.delete(g);
    expect((await store.watch().first).byId(g), isNull);
    expect((await repo.getById('song'))?.title, 'Intro');
  });

  test('deleting the song cascades without deleting its collection', () async {
    await repo.save(title);
    final id = await store.saveName('Test');
    await store.add(id, ['song']);
    await store.setArchived(['song'], true);
    await repo.delete('song');
    final state = await store.watch().first;
    expect(state.archived, isEmpty);
    expect(state.byId(id)?.sourceIds, isEmpty);
  });

  test(
    'v14 migration preserves source rows and enables organisation',
    () async {
      final old = db.AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute(
              'CREATE TABLE practice_sources(id TEXT NOT NULL PRIMARY KEY)',
            );
            raw.execute("INSERT INTO practice_sources VALUES ('before')");
            raw.execute('PRAGMA user_version = 14');
          },
        ),
      );
      addTearDown(old.close);
      final store = SongCollectionStore(old);
      final id = await store.saveName('升级前的练习');
      await store.add(id, ['before']);
      expect((await store.watch().first).byId(id)?.sourceIds, {'before'});
      expect(
        (await old.customSelect('PRAGMA foreign_key_check').get()),
        isEmpty,
      );
    },
  );

  test('a resume point matches the in-progress filter without crediting a practice session', () {
    final indexed = SongProgress.index(
      const [],
      const [],
      resumeSourceId: title.id,
    );
    final bookmarked = indexed[title.id]!;
    expect(bookmarked.status(title), '练习中');
    expect(bookmarked.started, isTrue);
    expect(bookmarked.practised, 0);
    expect(bookmarked.lastPlayed, isNull);
    expect(bookmarked.status(title.copyWith(completedAt: now)), '已完成');
    expect(const SongProgress().status(title), '未开始');
  });

  test('progress counts only playable, non-deleted segments with distinct real activity', () {
    final segments = [
      for (final id in ['a', 'b'])
        PracticeSegment(
          id: id,
          sourceId: 'song',
          title: id,
          start: Duration.zero,
          end: const Duration(seconds: 5),
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final sessions = [
      for (final (i, id) in ['a', 'a', 'b', 'deleted'].indexed)
        PracticeSession(
          id: 'session$i',
          sourceId: 'song',
          segmentId: id,
          practiceDate: CalendarDate(2026, 12, 15),
          startedAt: now,
          activeDuration: Duration(seconds: id == 'b' ? 0 : 5),
          loopCount: 0,
          completed: true,
        ),
    ];
    final value = SongProgress.index(segments, sessions)['song']!;
    expect(value.total, 2);
    expect(value.practised, 1);
    expect(value.summary(title), '练习中 · 1/2 个片段');
    expect(value.summary(title.copyWith(completedAt: now)), '已完成 · 1/2 个片段');
  });
}
