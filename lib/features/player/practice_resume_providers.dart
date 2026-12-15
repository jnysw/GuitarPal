import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/practice_segment/practice_segment.dart';
import '../../media/playback/loop_controller.dart';
import 'application/practice_resume.dart';

final practiceResumeStoreProvider = Provider<PracticeResumeStore>((ref) {
  return const MethodChannelPracticeResumeStore();
});

final practiceResumeProvider =
    AsyncNotifierProvider<PracticeResumeController, PracticeResumeBookmark?>(
      PracticeResumeController.new,
    );

class MethodChannelPracticeResumeStore implements PracticeResumeStore {
  const MethodChannelPracticeResumeStore([
    this._channel = const MethodChannel('com.guitarpal/app_settings'),
  ]);

  final MethodChannel _channel;

  @override
  Future<PracticeResumeBookmark?> load() async {
    try {
      return PracticeResumeBookmark.decode(
        await _channel.invokeMethod<String>('loadPracticeResume'),
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> save(PracticeResumeBookmark bookmark) async {
    try {
      await _channel.invokeMethod<void>(
        'savePracticeResume',
        bookmark.encode(),
      );
    } on MissingPluginException {
      // Keep the in-memory checkpoint on hosts without the settings bridge.
    }
  }
}

class PracticeResumeController extends AsyncNotifier<PracticeResumeBookmark?> {
  int _revision = 0;
  int _lastQueuedRevision = 0;
  Future<void> _pendingWrite = Future<void>.value();

  @override
  Future<PracticeResumeBookmark?> build() =>
      ref.watch(practiceResumeStoreProvider).load();

  int _nextRevision() => ++_revision;

  Future<void> _save(PracticeResumeBookmark bookmark, int revision) {
    if (revision < _lastQueuedRevision) return Future<void>.value();
    _lastQueuedRevision = revision;
    final loaded = future;
    final store = ref.read(practiceResumeStoreProvider);
    final write = _pendingWrite.then((_) async {
      await loaded;
      if (revision < _lastQueuedRevision || !ref.mounted) return;
      await store.save(bookmark);
      if (ref.mounted) state = AsyncData(bookmark);
    });
    _pendingWrite = write.catchError((Object _) {});
    return write;
  }
}

/// Captures controllable media after the user starts or configures a practice.
/// Saves periodically during playback and flushes the most recent position
/// when the player pauses, leaves the screen or goes to the background.
class PracticeResumeBinding {
  PracticeResumeBinding(
    this._controller, {
    required this.sourceId,
    PracticeSegment? initialSegment,
  }) : _selected = initialSegment,
       _planSegmentId = initialSegment?.id;

  final PracticeResumeController _controller;
  final String sourceId;
  final String? _planSegmentId;
  PracticeSegment? _selected;
  PracticeResumeBookmark? _initialBookmark;
  PracticeResumeBookmark? _bookmark;
  final _sinceWrite = Stopwatch();
  int _revision = 0;
  int? _scheduledRevision;
  Future<void> _lastWrite = Future<void>.value();
  bool _wasPlaying = false;

  void selectSegment(PracticeSegment segment) => _selected = segment;

  void observe({
    required Duration position,
    required Duration duration,
    required double speed,
    required bool isPlaying,
    required LoopController loop,
    String? planId,
    bool initial = false,
  }) {
    if (duration <= Duration.zero || !speed.isFinite || speed <= 0) return;
    final selected = _selected;
    final bookmark = PracticeResumeBookmark(
      sourceId: sourceId,
      position: Duration(
        milliseconds: position.inMilliseconds.clamp(0, duration.inMilliseconds),
      ),
      speed: speed,
      segmentId:
          selected != null &&
              selected.start == loop.start &&
              selected.end == loop.end
          ? selected.id
          : null,
      planId: planId,
      planSegmentId: planId == null ? null : _planSegmentId,
      loopStart: loop.start,
      loopEnd: loop.end,
      loopEnabled: loop.enabled,
    );
    if (initial) {
      _initialBookmark = bookmark;
      return;
    }
    final previous = _bookmark;
    if (previous == null && !isPlaying) {
      final baseline = _initialBookmark;
      if (baseline == bookmark ||
          (baseline == null &&
              position <= Duration.zero &&
              loop.start == null)) {
        return;
      }
    }
    if (previous != bookmark) {
      _bookmark = bookmark;
      _revision = _controller._nextRevision();
    }
    final paused = _wasPlaying && !isPlaying;
    _wasPlaying = isPlaying;
    if (paused ||
        !_sinceWrite.isRunning ||
        _sinceWrite.elapsed.inSeconds >= 5) {
      unawaited(checkpoint());
    }
  }

  Future<void> checkpoint() {
    final bookmark = _bookmark;
    final revision = _revision;
    if (bookmark == null || revision == _scheduledRevision) return _lastWrite;
    _scheduledRevision = revision;
    _sinceWrite
      ..reset()
      ..start();
    _lastWrite = _controller._save(bookmark, revision).catchError((Object _) {
      if (_scheduledRevision == revision) _scheduledRevision = null;
    });
    return _lastWrite;
  }
}
