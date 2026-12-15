import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart' as db;
import '../../../domain/practice_recording/practice_recording.dart' as domain;
import '../../../domain/practice_recording/practice_recording_repository.dart';

class DriftPracticeRecordingRepository
    implements
        PracticeRecordingRepository,
        PracticeRecordingDraftRepository,
        PerformanceTakeRecordingWriter {
  const DriftPracticeRecordingRepository(this._database);

  static const _draftKind = 'segmentDraft';
  final db.AppDatabase _database;

  @override
  Stream<List<domain.PracticeRecording>> watchAll() {
    final query = _database.select(_database.practiceRecordings)
      ..where((row) => row.kind.equals(_draftKind).not())
      ..orderBy([(row) => OrderingTerm.desc(row.recordedAt)]);
    return query.watch().map(_mapRows);
  }

  @override
  Stream<List<domain.PracticeRecording>> watchBySource(String sourceId) {
    final query = _database.select(_database.practiceRecordings)
      ..where(
        (row) =>
            row.sourceId.equals(sourceId) & row.kind.equals(_draftKind).not(),
      )
      ..orderBy([(row) => OrderingTerm.desc(row.recordedAt)]);
    return query.watch().map(_mapRows);
  }

  @override
  Stream<List<domain.PracticeRecording>> watchByPlan(String planId) {
    final query = _database.select(_database.practiceRecordings)
      ..where(
        (row) => row.planId.equals(planId) & row.kind.equals(_draftKind).not(),
      )
      ..orderBy([(row) => OrderingTerm.desc(row.recordedAt)]);
    return query.watch().map(_mapRows);
  }

  @override
  Future<domain.PracticeRecording?> getById(String id) async {
    final query = _database.select(_database.practiceRecordings)
      ..where((row) => row.id.equals(id) & row.kind.equals(_draftKind).not());
    final row = await query.getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<void> save(domain.PracticeRecording recording) =>
      _write(recording, kind: recording.kind.name);

  @override
  Stream<domain.PracticeRecording?> watchLatestDraft(
    String sourceId, {
    String? planId,
  }) {
    final query = _database.select(_database.practiceRecordings)
      ..where(
        (row) =>
            row.sourceId.equals(sourceId) &
            row.kind.equals(_draftKind) &
            (planId == null ? const Constant(true) : row.planId.equals(planId)),
      )
      ..orderBy([(row) => OrderingTerm.desc(row.recordedAt)])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _toDomain(row),
    );
  }

  @override
  Future<void> saveDraft(domain.PracticeRecording recording) =>
      _database.transaction(() async {
        final existing = await (_database.select(
          _database.practiceRecordings,
        )..where((row) => row.id.equals(recording.id))).getSingleOrNull();
        // A delayed draft write must never change an already saved recording.
        if (existing != null && existing.kind != _draftKind) return;
        await _write(recording, kind: _draftKind);
      });

  @override
  Future<bool> deleteDraft(domain.PracticeRecording recording) async {
    final deleted =
        await (_database.delete(_database.practiceRecordings)..where(
              (row) =>
                  row.id.equals(recording.id) &
                  row.sourceId.equals(recording.sourceId) &
                  row.filePath.equals(recording.filePath) &
                  row.kind.equals(_draftKind),
            ))
            .go();
    return deleted > 0;
  }

  Future<void> _write(
    domain.PracticeRecording recording, {
    required String kind,
  }) async {
    await _database
        .into(_database.practiceRecordings)
        .insertOnConflictUpdate(
          db.PracticeRecordingsCompanion(
            id: Value(recording.id),
            sourceId: Value(recording.sourceId),
            segmentId: Value(recording.segmentId),
            planId: Value(recording.planId),
            sessionId: Value(recording.sessionId),
            kind: Value(kind),
            performanceContextJson: Value(recording.performanceContextJson),
            filePath: Value(recording.filePath),
            durationMilliseconds: Value(recording.duration.inMilliseconds),
            referenceStartMilliseconds: Value(
              recording.referenceStart.inMilliseconds,
            ),
            referenceEndMilliseconds: Value(
              recording.referenceEnd?.inMilliseconds,
            ),
            referenceSpeed: Value(recording.referenceSpeed),
            title: Value(recording.title.trim()),
            note: Value(recording.note?.trim()),
            recordedAt: Value(recording.recordedAt.toUtc()),
          ),
        );
  }

  @override
  Future<void> savePerformanceTake(domain.PracticeRecording recording) =>
      _database.transaction(() async {
        final existing = await getById(recording.id);
        if (recording.kind != domain.PracticeRecordingKind.performanceTake ||
            (existing != null &&
                (existing.kind != recording.kind ||
                    existing.filePath != recording.filePath ||
                    existing.sourceId != recording.sourceId ||
                    existing.duration != recording.duration))) {
          throw const FormatException('演奏录音信息已变化，请重新打开');
        }
        if (existing == null) {
          await save(recording);
        } else {
          await (_database.update(
            _database.practiceRecordings,
          )..where((row) => row.id.equals(recording.id))).write(
            db.PracticeRecordingsCompanion(
              title: Value(recording.title.trim()),
              performanceContextJson: Value(recording.performanceContextJson),
            ),
          );
        }
      });

  @override
  Future<void> delete(String id) async {
    await (_database.delete(
      _database.practiceRecordings,
    )..where((row) => row.id.equals(id))).go();
  }

  List<domain.PracticeRecording> _mapRows(List<db.PracticeRecording> rows) {
    return rows.map(_toDomain).toList(growable: false);
  }

  domain.PracticeRecording _toDomain(db.PracticeRecording row) {
    return domain.PracticeRecording(
      id: row.id,
      sourceId: row.sourceId,
      segmentId: row.segmentId,
      planId: row.planId,
      sessionId: row.sessionId,
      kind: row.kind == _draftKind
          ? domain.PracticeRecordingKind.segmentTake
          : domain.PracticeRecordingKind.values.byName(row.kind),
      filePath: row.filePath,
      performanceContextJson: row.performanceContextJson,
      duration: Duration(milliseconds: row.durationMilliseconds),
      referenceStart: Duration(milliseconds: row.referenceStartMilliseconds),
      referenceEnd: row.referenceEndMilliseconds == null
          ? null
          : Duration(milliseconds: row.referenceEndMilliseconds!),
      referenceSpeed: row.referenceSpeed,
      title: row.title,
      note: row.note,
      recordedAt: row.recordedAt.toUtc(),
    );
  }
}
