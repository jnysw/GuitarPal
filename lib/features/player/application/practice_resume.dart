import 'dart:convert';

import '../../../media/playback/loop_controller.dart';

/// Local playback settings from the most recently used practice player.
class PracticeResumeBookmark {
  const PracticeResumeBookmark({
    required this.sourceId,
    required this.position,
    required this.speed,
    this.segmentId,
    this.planId,
    this.planSegmentId,
    this.loopStart,
    this.loopEnd,
    this.loopEnabled = false,
  });

  final String sourceId;
  final Duration position;
  final double speed;
  final String? segmentId;
  final String? planId;
  final String? planSegmentId;
  final Duration? loopStart;
  final Duration? loopEnd;
  final bool loopEnabled;

  Duration positionFor(Duration duration) {
    if (position.isNegative || duration <= Duration.zero) return Duration.zero;
    return position > duration ? duration : position;
  }

  void applyLoop(LoopController loop, Duration duration) {
    loop.clear();
    final start = loopStart;
    if (start == null || start.isNegative || start >= duration) return;
    final end = loopEnd;
    if (end != null && end > start && end <= duration) {
      loop.setRange(
        LoopRange(start: start, end: end),
        enabled: loopEnabled,
      );
    } else {
      loop.setStart(start);
    }
  }

  String encode() => jsonEncode({
    'version': 1,
    'sourceId': sourceId,
    'positionMs': position.inMilliseconds,
    'speed': speed,
    'segmentId': segmentId,
    'planId': planId,
    'planSegmentId': planSegmentId,
    'loopStartMs': loopStart?.inMilliseconds,
    'loopEndMs': loopEnd?.inMilliseconds,
    'loopEnabled': loopEnabled,
  });

  static PracticeResumeBookmark? decode(String? value) {
    if (value == null || value.length > 4096) return null;
    final Object? data;
    try {
      data = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (data is! Map<String, dynamic> || data['version'] != 1) return null;
    final sourceId = _id(data['sourceId']);
    final position = _time(data['positionMs']);
    final speed = data['speed'];
    if (sourceId == null ||
        position == null ||
        speed is! num ||
        !speed.isFinite ||
        speed <= 0) {
      return null;
    }
    final start = _time(data['loopStartMs']);
    final end = _time(data['loopEndMs']);
    final hasValidRange = start != null && end != null && end > start;
    return PracticeResumeBookmark(
      sourceId: sourceId,
      position: position,
      speed: speed.toDouble(),
      segmentId: hasValidRange ? _id(data['segmentId']) : null,
      planId: _id(data['planId']),
      planSegmentId: _id(data['planSegmentId']),
      loopStart: start,
      loopEnd: hasValidRange ? end : null,
      loopEnabled: hasValidRange && data['loopEnabled'] == true,
    );
  }

  static String? _id(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;

  static Duration? _time(Object? value) =>
      value is int && value >= 0 && value <= 9223372036854775
      ? Duration(milliseconds: value)
      : null;

  Object get _fields => (
    sourceId,
    position,
    speed,
    segmentId,
    planId,
    planSegmentId,
    loopStart,
    loopEnd,
    loopEnabled,
  );

  @override
  bool operator ==(Object other) =>
      other is PracticeResumeBookmark && _fields == other._fields;

  @override
  int get hashCode => _fields.hashCode;
}

abstract interface class PracticeResumeStore {
  Future<PracticeResumeBookmark?> load();

  Future<void> save(PracticeResumeBookmark bookmark);
}
