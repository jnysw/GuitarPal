import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../audio_tools/algorithm_providers.dart';
import '../../audio_tools/domain/algorithm_task.dart';
import '../../audio_tools/domain/legacy_algorithm_models.dart';
import '../../audio_tools/domain/video_analysis_binding.dart';
import '../../audio_tools/domain/video_chord_playback.dart';

typedef ChordTrack = ({AlgorithmTaskRecord task, VideoChordPlayback playback});
typedef ChordMedia = ({String sourceId, String path, String? bindingPath});

/// Parse at most once per task revision, shared by both panes and fullscreen.
/// A stale path, changed file, duplicate or invalid calibration is never shown.
final chordTracksProvider = Provider.autoDispose
    .family<List<ChordTrack>, ChordMedia>((ref, media) {
      final tasks =
          ref.watch(algorithmTasksProvider).asData?.value ??
          const <AlgorithmTaskRecord>[];
      final results = <ChordTrack>[];
      FileStat? stat;
      final ranges = <(int, int)>{};
      for (final task in tasks) {
        if (task.linkedSourceId != media.sourceId ||
            task.operation != AlgorithmOperation.chords ||
            task.resultJson == null ||
            task.mediaBindingJson == null) {
          continue;
        }
        try {
          final binding = VideoAnalysisBinding.fromJson(
            algorithmObject(jsonDecode(task.mediaBindingJson!)),
          );
          if (!binding.matches(
            media.sourceId,
            media.bindingPath ?? media.path,
            stat ??= File(media.path).statSync(),
          )) {
            continue;
          }
          final range = (binding.startMs, binding.endMs);
          if (ranges.contains(range)) continue;
          final result = LegacyChordResult.fromJson(
            algorithmObject(jsonDecode(task.resultJson!)),
          );
          if (binding.manualChordZeroMs != null &&
              binding.manualChordZeroMs! + result.duration.inMilliseconds >
                  binding.endMs + 20) {
            continue;
          }
          ranges.add(range);
          results.add((
            task: task,
            playback: VideoChordPlayback(result, binding),
          ));
        } on Object {
          continue;
        }
      }

      return List.unmodifiable(results);
    });
