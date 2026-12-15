class LoopRange {
  LoopRange({required this.start, required this.end}) {
    if (start.isNegative) {
      throw ArgumentError.value(start, 'start', 'must not be negative');
    }
    if (end <= start) {
      throw ArgumentError.value(end, 'end', 'must be after start');
    }
  }

  final Duration start;
  final Duration end;
}

class LoopController {
  LoopController({this.tolerance = const Duration(milliseconds: 180)});

  final Duration tolerance;

  Duration? _start;
  Duration? _end;
  bool _enabled = false;
  int _completedLoops = 0;
  int _totalCompletedLoops = 0;
  bool _loopArmed = true;
  bool _playedBeforeEnd = false;
  bool _seekingPastEnd = false;

  Duration? get start => _start;
  Duration? get end => _end;
  bool get enabled => _enabled;
  int get completedLoops => _completedLoops;
  int get totalCompletedLoops => _totalCompletedLoops;

  LoopRange? get range {
    final start = _start;
    final end = _end;
    if (start == null || end == null || end <= start) return null;
    return LoopRange(start: start, end: end);
  }

  void setStart(Duration position) {
    if (position.isNegative) {
      throw ArgumentError.value(position, 'position', 'must not be negative');
    }
    _start = position;
    if (_end case final end? when end <= position) {
      _end = null;
      _enabled = false;
    }
    _completedLoops = 0;
    _resetPass();
  }

  bool setEnd(Duration position, {Duration? duration}) {
    final start = _start;
    if (start == null || position <= start) return false;
    if (duration != null && position > duration) return false;
    _end = position;
    _completedLoops = 0;
    _resetPass();
    return true;
  }

  bool setEnabled(bool value) {
    if (value && range == null) return false;
    if (value != _enabled) _resetPass();
    _enabled = value;
    return true;
  }

  void setRange(LoopRange value, {bool enabled = true}) {
    _start = value.start;
    _end = value.end;
    _enabled = enabled;
    _completedLoops = 0;
    _resetPass();
  }

  void onManualSeek(Duration target) {
    _resetPass();
    final activeRange = range;
    // A delayed seek can still report its old playing position before it moves.
    _seekingPastEnd = activeRange != null && target >= _boundary(activeRange);
  }

  Duration? seekTargetFor(Duration position, {required bool isAdvancing}) {
    final activeRange = range;
    if (!_enabled || activeRange == null) return null;
    final boundary = _boundary(activeRange);
    if (!isAdvancing) {
      if (position >= boundary) _playedBeforeEnd = false;
      return null;
    }
    if (position < boundary) {
      _loopArmed = true;
      if (!_seekingPastEnd) _playedBeforeEnd = true;
      return null;
    }
    if (!_loopArmed) return null;
    _loopArmed = false;
    if (_playedBeforeEnd) {
      _completedLoops += 1;
      _totalCompletedLoops += 1;
    }
    _playedBeforeEnd = false;
    _seekingPastEnd = false;
    return activeRange.start;
  }

  Duration _boundary(LoopRange range) {
    final early = range.end - tolerance;
    return early > range.start ? early : range.end;
  }

  void _resetPass() {
    _loopArmed = true;
    _playedBeforeEnd = false;
    _seekingPastEnd = false;
  }

  void clear() {
    _start = null;
    _end = null;
    _enabled = false;
    _completedLoops = 0;
    _resetPass();
  }
}
