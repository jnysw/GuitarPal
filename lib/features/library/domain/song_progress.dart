import '../../../domain/practice_source/practice_source.dart';
import '../../../domain/practice_session/practice_session.dart';
import '../../../domain/practice_segment/practice_segment.dart';

/// A segment counts once, only after real playback. A completed session does
/// not by itself mark the song as completed, which is a user decision.
class SongProgress {
  const SongProgress({
    this.lastPlayed,
    this.resumable = false,
    this.practised = 0,
    this.total = 0,
    this.noteCount = 0,
  });
  final DateTime? lastPlayed;
  final bool resumable;
  bool get started => lastPlayed != null || resumable;
  final int practised, total, noteCount;

  String status(PracticeSource song) => song.isCompleted
      ? '已完成'
      : started
      ? '练习中'
      : '未开始';

  String summary(PracticeSource song) {
    final state = status(song);
    return total == 0 ? state : '$state · $practised/$total 个片段';
  }

  static Map<String, SongProgress> index(
    List<PracticeSegment> segments,
    List<PracticeSession> sessions, {
    String? resumeSourceId,
  }) {
    final recent = <String, DateTime>{};
    final played = <(String, String)>{};
    for (final s in sessions) {
      if (!s.hasPracticeActivity) continue;
      if (recent[s.sourceId]?.isAfter(s.startedAt) != true) {
        recent[s.sourceId] = s.startedAt;
      }
      if (s.segmentId != null) played.add((s.sourceId, s.segmentId!));
    }
    final counts = <String, int>{},
        practised = <String, int>{},
        notes = <String, int>{};
    for (final s in segments) {
      final id = s.sourceId;
      counts[id] = (counts[id] ?? 0) + 1;
      if (played.contains((id, s.id))) practised[id] = (practised[id] ?? 0) + 1;
      if (s.note?.trim().isNotEmpty == true) notes[id] = (notes[id] ?? 0) + 1;
    }
    return {
      for (final id in {...counts.keys, ...recent.keys, ?resumeSourceId})
        id: SongProgress(
          lastPlayed: recent[id],
          resumable: id == resumeSourceId,
          total: counts[id] ?? 0,
          practised: practised[id] ?? 0,
          noteCount: notes[id] ?? 0,
        ),
    };
  }
}

enum SongOrder {
  lastPlayed('最近练习优先'),
  newest('最近导入优先'),
  name('按曲名排序'),
  duration('时长从短到长');

  const SongOrder(this.label);
  final String label;
  int compare(
    PracticeSource a,
    PracticeSource b,
    Map<String, SongProgress> progress,
  ) {
    final primary = switch (this) {
      SongOrder.lastPlayed =>
        (progress[b.id]?.lastPlayed?.millisecondsSinceEpoch ?? 0).compareTo(
          progress[a.id]?.lastPlayed?.millisecondsSinceEpoch ?? 0,
        ),
      SongOrder.newest => 0,
      SongOrder.name => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      SongOrder.duration =>
        (a.duration?.inMilliseconds ?? 0x7fffffffffffffff).compareTo(
          b.duration?.inMilliseconds ?? 0x7fffffffffffffff,
        ),
    };
    if (primary != 0) return primary;
    final created = b.createdAt.compareTo(a.createdAt);
    return created == 0 ? a.id.compareTo(b.id) : created;
  }
}

String songPlatform(SourcePlatform platform) => switch (platform) {
  SourcePlatform.local => '本地视频',
  SourcePlatform.youtube => 'YouTube',
  SourcePlatform.bilibili => 'Bilibili',
  SourcePlatform.douyin => '抖音',
  SourcePlatform.instagram => 'Instagram',
  SourcePlatform.xiaohongshu => '小红书',
  SourcePlatform.genericWeb => '网页',
};
