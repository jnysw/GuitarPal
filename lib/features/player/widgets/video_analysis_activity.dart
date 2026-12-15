import '../../audio_tools/domain/legacy_algorithm_models.dart';

enum VideoAnalysisActivityStage {
  preparing,
  connecting,
  uploading,
  queued,
  analysing,
  downloading,
  downloadPaused,
  downloadInterrupted,
  loadingTracks,
  tracksDownloaded,
  resultAvailable,
  needsAttention,
}

/// The current action and its location in the analysis tools. Byte counts and
/// percentages stay in the detailed panel so the shortcut stays stable.
class VideoAnalysisActivity {
  const VideoAnalysisActivity({
    required this.operation,
    required this.stage,
    this.taskId,
  });

  final AlgorithmOperation operation;
  final VideoAnalysisActivityStage stage;
  final String? taskId;

  String get label {
    final chords = operation == AlgorithmOperation.chords;
    return switch (stage) {
      VideoAnalysisActivityStage.preparing => '准备音频',
      VideoAnalysisActivityStage.connecting => '连接分析服务',
      VideoAnalysisActivityStage.uploading => '上传音频',
      VideoAnalysisActivityStage.queued => chords ? '等待扒和弦' : '等待分轨',
      VideoAnalysisActivityStage.analysing => chords ? '扒和弦中' : '分轨中',
      VideoAnalysisActivityStage.downloading => '下载音轨中',
      VideoAnalysisActivityStage.downloadPaused => '音轨下载已暂停',
      VideoAnalysisActivityStage.downloadInterrupted => '音轨下载待继续',
      VideoAnalysisActivityStage.loadingTracks => '载入音轨中',
      VideoAnalysisActivityStage.tracksDownloaded => '音轨已下载，可载入',
      VideoAnalysisActivityStage.resultAvailable =>
        chords ? '和弦结果可查看' : '分轨结果可查看',
      VideoAnalysisActivityStage.needsAttention => '查看分析状态',
    };
  }

  @override
  bool operator ==(Object other) =>
      other is VideoAnalysisActivity &&
      operation == other.operation &&
      stage == other.stage &&
      taskId == other.taskId;

  @override
  int get hashCode => Object.hash(operation, stage, taskId);
}
