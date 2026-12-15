import 'dart:async';

import '../../../domain/practice_segment/practice_segment.dart';
import '../../../media/playback/loop_controller.dart';
import 'practice_playback_session_recorder.dart';
import 'practice_session_service.dart';

typedef _PracticeTarget = ({String? planId, String? segmentId});

/// Keeps plan statistics tied to the selected segment and its actual A-B range.
class PracticePlayerSessionTracker {
  PracticePlayerSessionTracker(
    this._service, {
    required this.sourceId,
    required this.planId,
    PracticeSegment? initialSegment,
  }) : _planSegmentId = initialSegment?.id,
       _selectedSegment = initialSegment;

  final PracticeSessionService _service;
  final String sourceId;
  final String? planId;
  final String? _planSegmentId;
  final _records = <_PracticeTarget, PracticePlaybackSessionRecorder>{};
  PracticeSegment? _selectedSegment;
  _PracticeTarget? _target;
  int _lastReportedLoops = 0;
  bool _suspended = false;
  bool _finished = false;

  String? get activePlanId => _target?.planId;

  void selectSegment(PracticeSegment segment) {
    _selectedSegment = segment;
  }

  void observe({required bool isPlaying, required LoopController loop}) {
    if (_finished) return;
    final reportedLoops = loop.totalCompletedLoops;
    final loops = !_suspended && reportedLoops >= _lastReportedLoops
        ? reportedLoops - _lastReportedLoops
        : 0;
    _lastReportedLoops = reportedLoops;

    final selected = _selectedSegment;
    final segmentId =
        selected != null &&
            loop.start == selected.start &&
            loop.end == selected.end
        ? selected.id
        : null;
    final countsForPlan =
        planId != null &&
        (_planSegmentId == null ||
            (loop.enabled && segmentId == _planSegmentId));
    final target = (
      planId: countsForPlan ? planId : null,
      segmentId: countsForPlan && _planSegmentId == null ? null : segmentId,
    );

    if (_target != target) {
      final previous = _records[_target];
      if (previous != null) {
        _pause(previous);
        unawaited(_saveOnSwitch(previous));
      }
      _target = target;
    }

    final recorder = _records.putIfAbsent(
      target,
      () => _service.trackPlayback(
        sourceId: sourceId,
        planId: target.planId,
        segmentId: target.segmentId,
      ),
    );
    recorder.observe(
      isPlaying: isPlaying && !_suspended,
      completedLoops: recorder.completedLoops + loops,
    );
  }

  void suspend() {
    _suspended = true;
    final recorder = _records[_target];
    if (recorder != null) _pause(recorder);
  }

  void resume() => _suspended = false;

  Future<void> checkpoint() async {
    await Future.wait(_records.values.map((recorder) => recorder.checkpoint()));
  }

  Future<void> finish() async {
    _finished = true;
    await Future.wait(_records.values.map((recorder) => recorder.finish()));
  }

  void _pause(PracticePlaybackSessionRecorder recorder) {
    recorder.observe(isPlaying: false, completedLoops: recorder.completedLoops);
  }

  Future<void> _saveOnSwitch(PracticePlaybackSessionRecorder recorder) async {
    try {
      await recorder.checkpoint();
    } on Object {
      // Keep the recorder in memory so lifecycle saves can retry.
    }
  }
}
