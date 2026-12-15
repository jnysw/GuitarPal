import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';

final songCollectionStoreProvider = Provider(
  (ref) => SongCollectionStore(ref.watch(databaseProvider)),
);

final songCollectionsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(songCollectionStoreProvider).watch(),
);

class SongFolder {
  const SongFolder({
    required this.id,
    required this.name,
    required this.sourceIds,
  });
  final String id, name;
  final Set<String> sourceIds;
}

class SongFolders {
  const SongFolders({this.folders = const [], this.archived = const {}});
  final List<SongFolder> folders;
  final Set<String> archived;

  SongFolder? byId(String? id) => folders.where((f) => f.id == id).firstOrNull;
}

class SongCollectionStore {
  const SongCollectionStore(this.db);
  final AppDatabase db;

  // One stream includes empty folders and archived songs without multiplying
  // rows by the number of playlists a song belongs to.
  Stream<SongFolders> watch() => db
      .customSelect(
        '''
    SELECT c.id, c.name, i.source_id, c.created_at
    FROM song_collections c
    LEFT JOIN song_collection_items i ON i.collection_id = c.id
    UNION ALL
    SELECT NULL, NULL, source_id, NULL FROM archived_songs
    ORDER BY created_at DESC, id
  ''',
        readsFrom: {
          db.songCollections,
          db.songCollectionItems,
          db.archivedSongs,
        },
      )
      .watch()
      .map((rows) {
        final folders = <String, SongFolder>{};
        final archived = <String>{};
        for (final row in rows) {
          final id = row.readNullable<String>('id');
          final source = row.readNullable<String>('source_id');
          if (id == null) {
            if (source != null) archived.add(source);
          } else {
            final folder = folders.putIfAbsent(
              id,
              () => SongFolder(
                id: id,
                name: row.read<String>('name'),
                sourceIds: <String>{},
              ),
            );
            if (source != null) folder.sourceIds.add(source);
          }
        }
        return SongFolders(
          folders: folders.values.toList(growable: false),
          archived: archived,
        );
      });

  Future<String> saveName(String name, {String? id}) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 48) {
      throw const FormatException('请输入 1 至 48 个字符的曲集名称');
    }
    final existing = await (db.select(
      db.songCollections,
    )..where((row) => row.name.equals(clean))).getSingleOrNull();
    if (existing != null && id != existing.id) {
      throw const FormatException('已经有同名曲集了');
    }
    final key = id ?? const Uuid().v4();
    if (id == null) {
      await db
          .into(db.songCollections)
          .insert(
            SongCollectionsCompanion.insert(
              id: key,
              name: clean,
              createdAt: DateTime.now().toUtc(),
            ),
          );
    } else {
      await (db.update(db.songCollections)..where((row) => row.id.equals(key)))
          .write(SongCollectionsCompanion(name: Value(clean)));
    }
    return key;
  }

  Future<void> delete(String id) async {
    await (db.delete(
      db.songCollections,
    )..where((row) => row.id.equals(id))).go();
  }

  Future<void> add(String collectionId, Iterable<String> ids) =>
      db.batch((batch) {
        batch.insertAll(db.songCollectionItems, [
          for (final sourceId in ids.toSet())
            SongCollectionItemsCompanion.insert(
              collectionId: collectionId,
              sourceId: sourceId,
            ),
        ], mode: InsertMode.insertOrIgnore);
      });

  Future<void> remove(String collectionId, Iterable<String> ids) =>
      db.batch((batch) {
        for (final sourceId in ids.toSet()) {
          batch.deleteWhere(
            db.songCollectionItems,
            (row) =>
                row.collectionId.equals(collectionId) &
                row.sourceId.equals(sourceId),
          );
        }
      });

  Future<void> setArchived(Iterable<String> ids, bool archived) =>
      db.batch((batch) {
        if (archived) {
          batch.insertAll(db.archivedSongs, [
            for (final sourceId in ids.toSet())
              ArchivedSongsCompanion.insert(sourceId: sourceId),
          ], mode: InsertMode.insertOrIgnore);
        } else {
          for (final sourceId in ids.toSet()) {
            batch.deleteWhere(
              db.archivedSongs,
              (row) => row.sourceId.equals(sourceId),
            );
          }
        }
      });
}
