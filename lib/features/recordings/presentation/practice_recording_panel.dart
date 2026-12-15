import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../core/platform/practice_audio_recorder.dart';
import '../../../domain/practice_recording/practice_recording.dart';
import '../../../domain/practice_recording/practice_recording_repository.dart';
import '../practice_recording_providers.dart';
import 'practice_take_history.dart';
import 'plan_capture_view.dart';

class PracticeRecordingReference {
  const PracticeRecordingReference({
    required this.start,
    required this.speed,
    this.end,
    this.segmentId,
    this.segmentTitle,
  });

  final Duration start;
  final Duration? end;
  final double speed;
  final String? segmentId;
  final String? segmentTitle;
}

class PracticeRecordingPanel extends ConsumerStatefulWidget {
  const PracticeRecordingPanel({
    required this.sourceId,
    required this.captureReference,
    required this.referencePosition,
    required this.referenceIsPlaying,
    required this.seekReference,
    required this.playReference,
    required this.pauseReference,
    this.planId,
    this.outcomeTitle,
    this.initialDraftId,
    this.enabled = true,
    this.studio = false,
    this.onWorkflowActiveChanged,
    this.usesOriginalDuringRecording = false,
    this.restoringPreviousMix = false,
    this.onRestorePreviousMix,
    super.key,
  });

  final String sourceId;
  final String? planId;
  final String? outcomeTitle;
  final String? initialDraftId;
  final bool enabled, studio;
  final PracticeRecordingReference Function() captureReference;
  final Duration Function() referencePosition;
  final bool Function() referenceIsPlaying;
  final Future<void> Function(Duration position) seekReference;
  final Future<void> Function() playReference;
  final Future<void> Function() pauseReference;
  final ValueChanged<bool>? onWorkflowActiveChanged;
  final bool usesOriginalDuringRecording;
  final bool restoringPreviousMix;
  final Future<void> Function()? onRestorePreviousMix;

  @override
  ConsumerState<PracticeRecordingPanel> createState() =>
      _PracticeRecordingPanelState();
}

enum _RecordingPhase { idle, countdown, recording, stopping, preview, saving }

enum _DraftExitAction { keep, discard }

enum _PreviewTrack { original, take }

class _PracticeRecordingPanelState extends ConsumerState<PracticeRecordingPanel>
    with WidgetsBindingObserver {
  late final PracticeAudioRecorder _recorder;
  late final PracticeRecordingDraftRepository _draftRepository;
  _RecordingPhase _phase = _RecordingPhase.idle;
  _PreviewTrack _previewTrack = _PreviewTrack.original;
  PracticeRecordingReference? _reference;
  PracticeRecording? _draft;
  String? _captureId;
  String? _capturePlanId;
  Timer? _recordingTicker;
  Timer? _previewTicker;
  Stopwatch? _recordingStopwatch;
  Duration _recordingElapsed = Duration.zero;
  Duration _previewPosition = Duration.zero;
  bool _previewPlaying = false;
  bool _pollingPreview = false;
  bool _permissionPermanentlyDenied = false;
  bool _draftPersisted = false;
  bool _openingDraft = false;
  String? _handledDraftId;
  bool _starting = false;
  bool _tabVisible = true;
  final _history = GlobalKey<PracticeTakeHistoryState>();
  bool _confirmingExit = false;
  int _workflowRevision = 0;
  String? _message;
  String _title = '';
  String _note = '';

  bool _recordingPaused = false;
  bool _adjustingPause = false;
  bool _readingLevel = false;
  final _levels = <double>[];
  bool get _standalone => widget.outcomeTitle != null;
  PlanCaptureControls? get _capture => _recorder is PlanCaptureControls
      ? _recorder as PlanCaptureControls
      : null;

  bool get _workflowActive => _phase != _RecordingPhase.idle;

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(practiceAudioRecorderProvider);
    _draftRepository = ref.read(practiceRecordingDraftRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabVisible = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final draft = _draft;
    if (_standalone &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      if (_phase == _RecordingPhase.countdown) {
        unawaited(_cancelWorkflow());
      } else if (_phase == _RecordingPhase.recording) {
        unawaited(_stopRecording());
      } else if (_phase == _RecordingPhase.preview && _previewPlaying) {
        unawaited(_togglePreviewPlayback());
      }
    }
    if (state == AppLifecycleState.resumed &&
        _phase == _RecordingPhase.recording) {
      unawaited(_verifyNativeRecording());
    } else if (state == AppLifecycleState.paused &&
        _phase == _RecordingPhase.preview &&
        draft != null) {
      unawaited(_persistReview(_editedDraft(draft)));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _workflowRevision += 1;
    _recordingTicker?.cancel();
    _previewTicker?.cancel();
    final draft = _draft;
    if (_phase == _RecordingPhase.preview && draft != null) {
      unawaited(_persistReview(_editedDraft(draft)));
    }
    unawaited(_disposeNativeResources());
    super.dispose();
  }

  Future<void> _disposeNativeResources() async {
    try {
      if (_phase == _RecordingPhase.recording) await _recorder.cancel();
      await _recorder.stopPlayback();
    } on Object {
      // The Android channel may already be detached during route teardown.
    }
  }

  Future<void> _verifyNativeRecording() async {
    try {
      if (await _recorder.isRecording() || !mounted) return;
      _stopRecordingTicker();
      await widget.pauseReference();
      if (!mounted) return;
      _setPhase(_RecordingPhase.idle);
      setState(() => _message = '录音已因应用离开前台而取消，请重新录制。');
    } on Object {
      // Keep the visible state when a transient platform check fails.
    }
  }

  void _setPhase(_RecordingPhase value) {
    final wasActive = _workflowActive;
    if (mounted) setState(() => _phase = value);
    final isActive = value != _RecordingPhase.idle;
    if (wasActive != isActive) widget.onWorkflowActiveChanged?.call(isActive);
  }

  Future<void> _beginRecording() async {
    if (_starting ||
        !widget.enabled ||
        widget.restoringPreviousMix ||
        _workflowActive) {
      return;
    }
    setState(() {
      _message = null;
      _permissionPermanentlyDenied = false;
      _starting = true;
    });
    try {
      final history = _history.currentState;
      if (history != null) await history.stop();
      if (!mounted || !_tabVisible) return;
      var permission = await _recorder.permissionStatus();
      if (permission != MicrophonePermissionStatus.granted) {
        permission = await _recorder.requestPermission();
      }
      if (!mounted || !_tabVisible || !widget.enabled) return;
      if (permission != MicrophonePermissionStatus.granted) {
        setState(() {
          _permissionPermanentlyDenied =
              permission == MicrophonePermissionStatus.permanentlyDenied;
          _message = _permissionPermanentlyDenied
              ? '麦克风权限已关闭，请到系统设置中允许后再录音。'
              : '需要麦克风权限才能录制练习。';
        });
        return;
      }

      final reference = widget.captureReference();
      _reference = reference;
      _capturePlanId = widget.planId;
      await widget.pauseReference();
      await widget.seekReference(reference.start);
      if (!mounted || !_tabVisible || !widget.enabled) return;

      final revision = ++_workflowRevision;
      _setPhase(_RecordingPhase.countdown);
      for (var seconds = 3; seconds >= 1; seconds -= 1) {
        if (!mounted || revision != _workflowRevision) return;
        setState(() => _recordingElapsed = Duration(seconds: seconds));
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!mounted || revision != _workflowRevision) return;

      final recordingId = const Uuid().v4();
      _captureId = recordingId;
      _recordingPaused = false;
      _levels.clear();
      final capture = _capture;
      if (_standalone && capture != null) {
        await capture.startOutcome(recordingId);
      } else {
        await _recorder.start(recordingId: recordingId);
      }
      if (!mounted || revision != _workflowRevision) {
        await _recorder.cancel();
        return;
      }
      _recordingStopwatch = Stopwatch()..start();
      _recordingElapsed = Duration.zero;
      _recordingTicker = Timer.periodic(
        Duration(milliseconds: _standalone ? 100 : 200),
        (_) {
          if (mounted && !_recordingPaused) {
            if (_standalone) unawaited(_readLevel(revision));
            setState(() {
              _recordingElapsed = _recordingStopwatch?.elapsed ?? Duration.zero;
            });
          }
        },
      );
      _setPhase(_RecordingPhase.recording);
      await widget.playReference();
    } on Object {
      await _safeCancelNativeRecording();
      if (!mounted) return;
      _setPhase(_RecordingPhase.idle);
      setState(() => _message = '无法开始录音，请检查麦克风权限后重试。');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _readLevel(int revision) async {
    final capture = _capture;
    if (capture == null || _readingLevel) return;
    _readingLevel = true;
    try {
      final level = await capture.inputLevel();
      if (!mounted ||
          _workflowRevision != revision ||
          _phase != _RecordingPhase.recording ||
          _recordingPaused ||
          level == null) {
        return;
      }
      _levels.add(level);
      if (_levels.length > 48) _levels.removeAt(0);
    } on Object {
      /* Metering is optional. Keep capturing the take. */
    } finally {
      _readingLevel = false;
    }
  }

  Future<void> _togglePause() async {
    if (_adjustingPause ||
        _phase != _RecordingPhase.recording ||
        _capture == null) {
      return;
    }
    final paused = !_recordingPaused;
    setState(() => _adjustingPause = true);
    try {
      await _capture!.setPaused(paused);
      if (!mounted || _phase != _RecordingPhase.recording) return;
      if (paused) {
        _recordingStopwatch?.stop();
      } else {
        _recordingStopwatch?.start();
      }
      setState(() => _recordingPaused = paused);
    } on Object {
      if (mounted) setState(() => _message = '无法切换暂停状态，可以结束并保存当前录音。');
    } finally {
      if (mounted) setState(() => _adjustingPause = false);
    }
  }

  Future<void> _stopRecording() async {
    final reference = _reference;
    final id = _captureId;
    if (_phase != _RecordingPhase.recording ||
        reference == null ||
        id == null) {
      return;
    }
    final sourceId = widget.sourceId;
    final planId = _capturePlanId;
    _stopRecordingTicker();
    _setPhase(_RecordingPhase.stopping);
    try {
      try {
        await widget.pauseReference();
      } on Object {
        // Detaching the original video must not discard the user's take.
      }
      PracticeAudioRecordingResult result;
      try {
        result = await _recorder.stop();
      } on Object {
        // Native hostStop may beat the Flutter lifecycle callback. In that
        // case the file has been finalized and can be recovered by its id.
        final capture = _capture;
        if (!_standalone || capture == null) rethrow;
        result = await capture.recoverOutcome(id);
      }
      final now = DateTime.now();
      final segmentTitle = reference.segmentTitle?.trim();
      final timestamp =
          '${_twoDigits(now.month)}-${_twoDigits(now.day)} '
          '${_twoDigits(now.hour)}:${_twoDigits(now.minute)}';
      final draft = PracticeRecording(
        id: id,
        sourceId: sourceId,
        planId: planId,
        segmentId: reference.segmentId,
        kind: PracticeRecordingKind.segmentTake,
        filePath: result.relativePath,
        duration: result.duration,
        referenceStart: reference.start,
        referenceEnd: switch (reference.end) {
          final end? when end > reference.start => end,
          _ => null,
        },
        referenceSpeed: reference.speed,
        title: segmentTitle == null || segmentTitle.isEmpty
            ? '练习录音 $timestamp'
            : '${String.fromCharCodes(segmentTitle.runes.take(90))} · $timestamp',
        recordedAt: now,
      );
      _draft = draft;
      await _persistReview(draft);
      if (!mounted) return;
      _openPreview(
        draft,
        track: _standalone ? _PreviewTrack.take : _PreviewTrack.original,
      );
    } on Object {
      await _safeCancelNativeRecording();
      if (!mounted) return;
      _setPhase(_RecordingPhase.idle);
      setState(() => _message = '录音没有成功保存，请重新录制。');
    }
  }

  void _openPreview(PracticeRecording draft, {required _PreviewTrack track}) {
    _draft = draft;
    _reference = PracticeRecordingReference(
      start: draft.referenceStart,
      end: draft.referenceEnd,
      speed: draft.referenceSpeed,
      segmentId: draft.segmentId,
    );
    _previewTrack = track;
    _previewPosition = Duration.zero;
    _previewPlaying = false;
    _title = draft.title;
    _note = draft.note ?? '';
    _setPhase(_RecordingPhase.preview);
    _startPreviewTicker();
  }

  Future<void> _resumeDraft(PracticeRecording draft) async {
    if (!widget.enabled ||
        widget.restoringPreviousMix ||
        _openingDraft ||
        _workflowActive) {
      return;
    }
    setState(() {
      _openingDraft = true;
      _message = null;
    });
    try {
      await _recorder.resolveAbsolutePath(draft.filePath);
      if (!mounted) return;
      _draftPersisted = true;
      _openPreview(draft, track: _PreviewTrack.take);
    } on Object {
      if (mounted) setState(() => _message = '草稿音频暂时无法读取，可以重试或丢弃。');
    } finally {
      if (mounted) setState(() => _openingDraft = false);
    }
  }

  PracticeRecording _editedDraft(PracticeRecording draft) {
    final title = _title.trim();
    final note = _note.trim();
    return draft.copyWith(
      title: title.isEmpty ? draft.title : title,
      note: note.isEmpty ? null : note,
    );
  }

  Future<bool> _persistReview(PracticeRecording draft) async {
    try {
      await _draftRepository.saveDraft(draft);
      _draftPersisted = true;
      return true;
    } on Object {
      if (mounted) {
        setState(() => _message = '这次草稿保存失败，请重试。');
      }
      return false;
    }
  }

  void _closePreview() {
    _draft = null;
    _draftPersisted = false;
    _reference = null;
    _previewPosition = Duration.zero;
    _previewPlaying = false;
    _previewTicker?.cancel();
    _setPhase(_RecordingPhase.idle);
  }

  Future<bool> _discardDraft(PracticeRecording draft) async {
    final previousPhase = _phase;
    final wasPersisted =
        _draftPersisted || previousPhase == _RecordingPhase.idle;
    if (previousPhase == _RecordingPhase.idle) {
      setState(() => _openingDraft = true);
    } else {
      _setPhase(_RecordingPhase.saving);
    }
    try {
      await _recorder.stopPlayback();
      final removed = await _draftRepository.deleteDraft(draft);
      if (removed || !wasPersisted) {
        try {
          await _recorder.deleteRecording(draft.filePath);
        } on Object {
          if (removed) await _draftRepository.saveDraft(draft);
          rethrow;
        }
      }
      if (mounted) {
        _message = null;
        _closePreview();
      }
      return true;
    } on Object {
      if (mounted) {
        _setPhase(previousPhase);
        setState(() => _message = '暂时无法丢弃这个草稿，请重试。');
      }
      return false;
    } finally {
      if (mounted && previousPhase == _RecordingPhase.idle) {
        setState(() => _openingDraft = false);
      }
    }
  }

  Future<void> _confirmDiscard(PracticeRecording draft) async {
    final confirmed = await showPracticeDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('丢弃这份草稿？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('丢弃'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _discardDraft(draft);
  }

  Future<void> _confirmDraftExit(Object? result) async {
    final draft = _draft;
    if (_confirmingExit || _phase != _RecordingPhase.preview || draft == null) {
      return;
    }
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    _confirmingExit = true;
    try {
      final choice = await showPracticeDialog<_DraftExitAction>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('要保留这次录音吗？'),
          content: Text(
            _standalone ? '保留后，可从这个计划的「成果录音」继续回听。' : '保留草稿后，可以在这首曲目的录音区继续回听。',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _DraftExitAction.discard),
              child: const Text('丢弃'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('继续回听'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _DraftExitAction.keep),
              child: const Text('保留草稿'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null || _phase != _RecordingPhase.preview) {
        return;
      }
      final close = switch (choice) {
        _DraftExitAction.keep => await _keepDraft(draft),
        _DraftExitAction.discard => await _discardDraft(draft),
      };
      if (close && mounted && route?.isCurrent == true) navigator.pop(result);
    } finally {
      _confirmingExit = false;
    }
  }

  Future<bool> _keepDraft(PracticeRecording draft) async {
    _setPhase(_RecordingPhase.saving);
    final saved = await _persistReview(_editedDraft(draft));
    if (saved) {
      if (mounted) _closePreview();
    } else {
      _setPhase(_RecordingPhase.preview);
    }
    return saved;
  }

  Future<void> _cancelWorkflow() async {
    final draft = _draft;
    if (draft != null) {
      await _discardDraft(draft);
      return;
    }
    _workflowRevision += 1;
    _stopRecordingTicker();
    try {
      await widget.pauseReference();
      await _recorder.stopPlayback();
      if (await _recorder.isRecording()) await _recorder.cancel();
    } on Object {
      // The local UI can still be safely reset after best-effort cleanup.
    }
    if (!mounted) return;
    _closePreview();
  }

  Future<void> _saveRecording({bool asPlanOutcome = false}) async {
    final draft = _draft;
    if (_phase != _RecordingPhase.preview || draft == null) return;
    if (_title.trim().isEmpty || (asPlanOutcome && draft.planId == null)) {
      setState(() => _message = '请先填写录音名称。');
      return;
    }
    _setPhase(_RecordingPhase.saving);
    try {
      final repository = ref.read(practiceRecordingRepositoryProvider);
      await widget.pauseReference();
      await _recorder.stopPlayback();
      await repository.save(
        _editedDraft(draft).copyWith(
          kind: asPlanOutcome
              ? PracticeRecordingKind.planOutcome
              : PracticeRecordingKind.segmentTake,
        ),
      );
      if (!mounted) return;
      _message = null;
      _closePreview();
      if (_standalone) {
        Navigator.of(context).pop(true);
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(asPlanOutcome ? '已保存为计划成果' : '练习录音已保存')),
        );
    } on Object {
      if (!mounted) return;
      _setPhase(_RecordingPhase.preview);
      setState(() => _message = '保存录音失败，文件仍保留在当前预览中。');
    }
  }

  Future<void> _safeCancelNativeRecording() async {
    try {
      if (await _recorder.isRecording()) await _recorder.cancel();
      await widget.pauseReference();
    } on Object {
      // Best-effort cleanup after a platform failure.
    }
  }

  void _stopRecordingTicker() {
    _recordingTicker?.cancel();
    _recordingTicker = null;
    _recordingStopwatch?.stop();
    _recordingStopwatch = null;
  }

  void _startPreviewTicker() {
    _previewTicker?.cancel();
    _previewTicker = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(_pollPreview()),
    );
  }

  Future<void> _pollPreview() async {
    if (!mounted || _phase != _RecordingPhase.preview || _pollingPreview) {
      return;
    }
    // A paused take has no changing clock. In particular, don't reset a
    // seek to zero when its native player hasn't been opened yet.
    if (_previewTrack == _PreviewTrack.take && !_previewPlaying) return;
    _pollingPreview = true;
    try {
      if (_previewTrack == _PreviewTrack.original) {
        final reference = _reference;
        if (reference == null) return;
        final sourceDelta = widget.referencePosition() - reference.start;
        final wallMilliseconds = sourceDelta.inMilliseconds / reference.speed;
        final value = Duration(
          milliseconds: wallMilliseconds.round().clamp(
            0,
            _previewDuration.inMilliseconds,
          ),
        );
        _setPlaybackClock(value, widget.referenceIsPlaying());
      } else {
        final expectedId = _draft?.id;
        final snapshot = await _recorder.playbackSnapshot();
        if (mounted &&
            _phase == _RecordingPhase.preview &&
            _previewTrack == _PreviewTrack.take &&
            _previewPlaying &&
            _draft?.id == expectedId) {
          _setPlaybackClock(
            _clampPreviewPosition(snapshot.position),
            snapshot.isPlaying,
          );
        }
      }
    } on Object {
      if (mounted) setState(() => _previewPlaying = false);
    } finally {
      _pollingPreview = false;
    }
  }

  void _setPlaybackClock(Duration value, bool playing) {
    if (!mounted || (value == _previewPosition && playing == _previewPlaying)) {
      return;
    }
    setState(() {
      _previewPosition = value;
      _previewPlaying = playing;
    });
  }

  Duration get _previewDuration => _draft?.duration ?? Duration.zero;

  Duration _clampPreviewPosition(Duration value) {
    if (value.isNegative) return Duration.zero;
    final duration = _previewDuration;
    return duration > Duration.zero && value > duration ? duration : value;
  }

  Duration _sourcePositionForPreview(Duration relativePosition) {
    final reference = _reference!;
    var target =
        reference.start +
        Duration(
          milliseconds: (relativePosition.inMilliseconds * reference.speed)
              .round(),
        );
    final end = reference.end;
    if (end != null && target > end) target = end;
    return target;
  }

  Future<void> _togglePreviewPlayback() async {
    if (_phase != _RecordingPhase.preview || _draft == null) return;
    try {
      if (_previewPlaying) {
        if (_previewTrack == _PreviewTrack.original) {
          await widget.pauseReference();
        } else {
          await _recorder.pausePlayback();
        }
        if (mounted) setState(() => _previewPlaying = false);
        return;
      }
      if (_previewPosition >= _previewDuration) {
        _previewPosition = Duration.zero;
      }
      if (_previewTrack == _PreviewTrack.original) {
        await _recorder.stopPlayback();
        await widget.seekReference(_sourcePositionForPreview(_previewPosition));
        await widget.playReference();
      } else {
        await widget.pauseReference();
        await _recorder.playRecording(
          _draft!.filePath,
          position: _previewPosition,
        );
      }
      if (mounted) setState(() => _previewPlaying = true);
    } on Object {
      if (mounted) setState(() => _message = '无法播放当前音轨，请重试。');
    }
  }

  Future<void> _selectPreviewTrack(_PreviewTrack track) async {
    if (track == _previewTrack || _phase != _RecordingPhase.preview) return;
    await _pollPreview();
    final shouldResume = _previewPlaying;
    try {
      if (_previewTrack == _PreviewTrack.original) {
        await widget.pauseReference();
      } else {
        await _recorder.pausePlayback();
      }
      if (!mounted) return;
      setState(() {
        _previewTrack = track;
        _previewPlaying = false;
      });
      if (shouldResume) await _togglePreviewPlayback();
    } on Object {
      if (mounted) setState(() => _message = '切换音轨失败，请重试。');
    }
  }

  Future<void> _seekPreview(Duration position) async {
    if (_phase != _RecordingPhase.preview) return;
    final value = _clampPreviewPosition(position);
    setState(() => _previewPosition = value);
    try {
      if (_previewTrack == _PreviewTrack.original) {
        await widget.seekReference(_sourcePositionForPreview(value));
      } else {
        final snapshot = await _recorder.playbackSnapshot();
        if (snapshot.isLoaded) await _recorder.seekPlayback(value);
      }
    } on Object {
      if (mounted) setState(() => _message = '无法跳转到这个位置。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final draftProvider = _standalone && widget.planId != null
        ? practiceRecordingDraftForPlanProvider((
            sourceId: widget.sourceId,
            planId: widget.planId!,
          ))
        : practiceRecordingDraftForSourceProvider(widget.sourceId);
    final draft = ref.watch(draftProvider);
    if (_standalone) {
      final pending = draft.asData?.value;
      // A timeline can be stale. Never open a replacement take by accident.
      if (widget.planId != null &&
          pending != null &&
          pending.id == widget.initialDraftId &&
          pending.id != _handledDraftId) {
        _handledDraftId = pending.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.initialDraftId != pending.id) return;
          final current = ref.read(draftProvider).asData?.value;
          if (current != null &&
              current.id == pending.id &&
              current.sourceId == widget.sourceId &&
              current.planId == widget.planId) {
            unawaited(_resumeDraft(current));
          }
        });
      }
      final idle = _phase == _RecordingPhase.idle;
      final recording = _phase == _RecordingPhase.recording;
      final review =
          _phase == _RecordingPhase.preview || _phase == _RecordingPhase.saving;
      return PopScope<Object?>(
        canPop: idle && !_starting && !_openingDraft,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (recording) {
            unawaited(_stopRecording());
          } else if (_phase == _RecordingPhase.countdown) {
            unawaited(_cancelWorkflow());
          } else {
            unawaited(_confirmDraftExit(result));
          }
        },
        child: PlanCaptureView(
          title: widget.outcomeTitle!,
          countdown: _phase == _RecordingPhase.countdown
              ? _recordingElapsed.inSeconds
              : null,
          isRecording: recording,
          paused: _recordingPaused,
          elapsed: _recordingElapsed,
          levels: List<double>.of(_levels),
          onTogglePause: !recording || _adjustingPause || _capture == null
              ? null
              : _togglePause,
          message: _message,
          onSettings: _permissionPermanentlyDenied
              ? _recorder.openAppSettings
              : null,
          onBegin: idle && !_starting && !_openingDraft && draft.hasValue
              ? _beginRecording
              : null,
          onStop: recording ? _stopRecording : null,
          onCancel: _phase == _RecordingPhase.countdown
              ? _cancelWorkflow
              : null,
          draft: review ? _draft : null,
          previous: idle && pending?.planId == widget.planId ? pending : null,
          onResume: pending == null || _openingDraft
              ? null
              : () => _resumeDraft(pending),
          onDiscardPrevious: pending == null || _openingDraft
              ? null
              : () => _confirmDiscard(pending),
          onRetry: draft.hasError && idle
              ? () => ref.invalidate(draftProvider)
              : null,
          isPlaying: _previewPlaying,
          playPosition: _previewPosition,
          onPlay: _togglePreviewPlayback,
          onSeek: _seekPreview,
          onTitle: (text) => _title = text,
          onNote: (text) => _note = text,
          onSave: _phase == _RecordingPhase.preview
              ? () => _saveRecording(asPlanOutcome: true)
              : null,
          onDiscard: _phase == _RecordingPhase.preview && _draft != null
              ? () => _confirmDiscard(_draft!)
              : null,
        ),
      );
    }
    final capture =
        widget.studio &&
        (_phase == _RecordingPhase.countdown ||
            _phase == _RecordingPhase.recording ||
            _phase == _RecordingPhase.stopping ||
            (_phase == _RecordingPhase.idle &&
                draft.hasValue &&
                draft.asData?.value == null &&
                !_permissionPermanentlyDenied));
    final fallback = Card.filled(
      key: const Key('practice_recording_panel'),
      margin: EdgeInsets.zero,
      color: widget.studio
          ? const Color(0xe019182e)
          : colors.secondaryContainer.withValues(alpha: .5),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: switch (_phase) {
            _RecordingPhase.idle => _buildIdle(context),
            _RecordingPhase.countdown => _buildCountdown(context),
            _RecordingPhase.recording ||
            _RecordingPhase.stopping => _buildRecording(context),
            _RecordingPhase.preview ||
            _RecordingPhase.saving => _buildPreview(context),
          },
        ),
      ),
    );
    return PopScope<Object?>(
      canPop:
          _phase != _RecordingPhase.preview &&
          _phase != _RecordingPhase.saving &&
          _phase != _RecordingPhase.stopping,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_confirmDraftExit(result));
      },
      child: capture
          ? _studio(context)
          : widget.studio
          ? SingleChildScrollView(
              key: const ValueKey('practice_recording_scroll'),
              primary: false,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: fallback,
            )
          : fallback,
    );
  }

  Widget _studio(BuildContext context) {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final idle = _phase == _RecordingPhase.idle;
    final waiting = _phase == _RecordingPhase.countdown;
    final stopping = _phase == _RecordingPhase.stopping;
    final data = idle ? widget.captureReference() : _reference!;
    final end = data.end;
    final range = end != null
        ? songRange(data.start, end)
        : '从 ${songPoint(data.start)} 开始';
    final accent = waiting ? PracticeColors.lime : const Color(0xffff8e98);
    final primary = idle
        ? '开始录音'
        : waiting
        ? '取消倒计时'
        : stopping
        ? '正在保留录音…'
        : '停止录音';
    final key = idle
        ? 'practice_recording_start'
        : waiting
        ? 'practice_recording_cancel'
        : 'practice_recording_stop';
    final action = FilledButton.icon(
      key: Key(key),
      style: FilledButton.styleFrom(
        minimumSize: Size.fromHeight(wide ? 48 : 54),
        backgroundColor: idle ? PracticeColors.violet : const Color(0xff2b2443),
        foregroundColor: PracticeColors.paper,
        side: const BorderSide(color: PracticeColors.outline),
      ),
      onPressed: stopping
          ? null
          : idle
          ? (widget.enabled && !widget.restoringPreviousMix && !_starting
                ? _beginRecording
                : null)
          : waiting
          ? _cancelWorkflow
          : _stopRecording,
      icon: Icon(
        idle
            ? Icons.radio_button_checked_rounded
            : waiting
            ? Icons.close_rounded
            : Icons.stop_rounded,
        color: idle ? PracticeColors.lime : accent,
      ),
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(primary, style: practiceText(17, weight: FontWeight.w700)),
      ),
    );
    Widget pair(String label, String value) => Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: practiceText(15, color: PracticeColors.subtle),
          ),
        ),
        Flexible(
          flex: 2,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: practiceText(16, weight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
    final settings = wide
        ? Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '录音区间',
                      style: practiceText(13, color: PracticeColors.subtle),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        range,
                        style: practiceText(18, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '倒计时',
                    style: practiceText(13, color: PracticeColors.subtle),
                  ),
                  const SizedBox(height: 4),
                  Text('3 秒', style: practiceText(18, weight: FontWeight.w700)),
                ],
              ),
            ],
          )
        : PracticeSurface(
            radius: 27,
            color: const Color(0xc714131f),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 19),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('录音设置', style: practiceText(19, weight: FontWeight.w700)),
                const SizedBox(height: 20),
                pair(end != null ? 'A–B 区间' : '起始位置', range),
                const Divider(height: 34),
                pair('倒计时', '3 秒'),
              ],
            ),
          );
    final contents = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (idle) ...[
          settings,
          if (widget.restoringPreviousMix ||
              widget.onRestorePreviousMix != null)
            OutlinedButton.icon(
              key: const Key('practice_recording_restore_mix'),
              onPressed: widget.restoringPreviousMix
                  ? null
                  : widget.onRestorePreviousMix,
              icon: const Icon(Icons.graphic_eq_rounded),
              label: Text(widget.restoringPreviousMix ? '正在恢复伴奏…' : '恢复刚才的伴奏'),
            ),
          if (wide)
            const Divider(height: 18)
          else ...[
            const SizedBox(height: 22),
            Text('历史录音', style: practiceText(19, weight: FontWeight.w700)),
            const SizedBox(height: 10),
          ],
          PracticeTakeHistory(
            key: _history,
            sourceId: widget.sourceId,
            pauseReference: widget.pauseReference,
            referenceIsPlaying: widget.referenceIsPlaying,
            wide: wide,
          ),
        ] else ...[
          Center(
            child: Text(
              waiting
                  ? '准备演奏'
                  : stopping
                  ? '正在保存草稿'
                  : '正在录音',
              style: practiceText(17, weight: FontWeight.w700),
            ),
          ),
          Center(
            child: Text(
              waiting
                  ? '${_recordingElapsed.inSeconds}'
                  : _formatDuration(_recordingElapsed),
              style: practiceText(
                wide ? 34 : 50,
                weight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          Center(
            child: Text(
              range,
              style: practiceText(15, color: PracticeColors.subtle),
            ),
          ),
          if (!stopping && !waiting)
            TextButton(onPressed: _cancelWorkflow, child: const Text('取消并删除')),
        ],
        if (widget.usesOriginalDuringRecording)
          Text(
            '录音时使用视频原声，请佩戴耳机。',
            style: practiceText(13, color: PracticeColors.subtle),
          ),
        if (_message case final m?)
          Text(m, style: practiceText(14, color: const Color(0xffffb5ba))),
      ],
    );
    return LayoutBuilder(
      key: const Key('practice_recording_panel'),
      builder: (context, bounds) {
        if (bounds.maxHeight < 122) {
          return SingleChildScrollView(
            primary: false,
            child: Column(children: [action, contents]),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey('practice_recording_scroll_${_phase.name}'),
                primary: false,
                padding: EdgeInsets.only(top: wide ? 3 : 9),
                child: contents,
              ),
            ),
            const SizedBox(height: 6),
            action,
          ],
        );
      },
    );
  }

  Widget _buildIdle(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final draft = ref.watch(
      practiceRecordingDraftForSourceProvider(widget.sourceId),
    );
    return Column(
      key: const ValueKey('recording_idle'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.mic_none_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '录下这次练习',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '录音会保存当前 A-B 区间、位置与倍速。建议佩戴耳机，减少原曲被麦克风再次录入。',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.onSurfaceVariant, height: 1.4),
        ),
        if (widget.usesOriginalDuringRecording) ...[
          const SizedBox(height: 8),
          const Text('开始录音后会切到视频原声。'),
        ],
        if (_message case final message?) ...[
          const SizedBox(height: 10),
          Text(message, style: TextStyle(color: colors.error)),
        ],
        const SizedBox(height: 12),
        if (widget.restoringPreviousMix || widget.onRestorePreviousMix != null)
          OutlinedButton.icon(
            key: const Key('practice_recording_restore_mix'),
            onPressed: widget.restoringPreviousMix
                ? null
                : widget.onRestorePreviousMix,
            icon: const Icon(Icons.graphic_eq_rounded),
            label: Text(widget.restoringPreviousMix ? '正在恢复伴奏…' : '恢复刚才的伴奏'),
          ),
        if (draft.isLoading && !draft.hasValue)
          const LinearProgressIndicator()
        else if (draft.hasError && !draft.hasValue)
          OutlinedButton.icon(
            onPressed: () => ref.invalidate(
              practiceRecordingDraftForSourceProvider(widget.sourceId),
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('暂时无法读取录音草稿，点击重试'),
          )
        else if (draft.value case final saved?) ...[
          Text(
            '草稿 · ${saved.title}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const Key('practice_recording_resume_draft'),
            onPressed:
                !widget.enabled || widget.restoringPreviousMix || _openingDraft
                ? null
                : () => _resumeDraft(saved),
            icon: const Icon(Icons.headphones_rounded),
            label: const Text('继续回听草稿'),
          ),
          TextButton(
            onPressed: _openingDraft ? null : () => _confirmDiscard(saved),
            child: const Text('丢弃草稿'),
          ),
        ] else if (_permissionPermanentlyDenied)
          OutlinedButton.icon(
            key: const Key('practice_recording_open_settings'),
            onPressed: _recorder.openAppSettings,
            icon: const Icon(Icons.settings_outlined),
            label: const Text('打开系统设置'),
          )
        else
          FilledButton.icon(
            key: const Key('practice_recording_start'),
            onPressed: widget.enabled && !widget.restoringPreviousMix
                ? _beginRecording
                : null,
            icon: const Icon(Icons.mic_rounded),
            label: const Text('3 秒倒计时后开始录音'),
          ),
      ],
    );
  }

  Widget _buildCountdown(BuildContext context) {
    return Column(
      key: const ValueKey('recording_countdown'),
      children: [
        Text('准备演奏', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          '${_recordingElapsed.inSeconds}',
          style: Theme.of(context).textTheme.displayMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (widget.usesOriginalDuringRecording) const Text('录音使用视频原声'),
        TextButton(onPressed: _cancelWorkflow, child: const Text('取消')),
      ],
    );
  }

  Widget _buildRecording(BuildContext context) {
    final stopping = _phase == _RecordingPhase.stopping;
    return Column(
      key: const ValueKey('recording_active'),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.fiber_manual_record,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 8),
            Text(
              stopping
                  ? '正在保留录音…'
                  : '正在录音  ${_formatDuration(_recordingElapsed)}',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (widget.usesOriginalDuringRecording && !stopping)
          const Text('录音使用视频原声'),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: stopping ? null : _cancelWorkflow,
                child: const Text('取消并删除'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                key: const Key('practice_recording_stop'),
                onPressed: stopping ? null : _stopRecording,
                icon: const Icon(Icons.stop_rounded),
                label: const Text('停止录音'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreview(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final durationMilliseconds = _previewDuration.inMilliseconds;
    return Column(
      key: const ValueKey('recording_preview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '对比并保存',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        SegmentedButton<_PreviewTrack>(
          segments: const [
            ButtonSegment(
              value: _PreviewTrack.original,
              icon: Icon(Icons.music_note_rounded),
              label: Text('原曲'),
            ),
            ButtonSegment(
              value: _PreviewTrack.take,
              icon: Icon(Icons.mic_rounded),
              label: Text('我的录音'),
            ),
          ],
          selected: {_previewTrack},
          onSelectionChanged: (value) =>
              unawaited(_selectPreviewTrack(value.first)),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            IconButton.filledTonal(
              key: const Key('practice_recording_preview_play_pause'),
              onPressed: _togglePreviewPlayback,
              icon: Icon(
                _previewPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
            ),
            Expanded(
              child: Slider(
                value: _previewPosition.inMilliseconds
                    .clamp(0, durationMilliseconds)
                    .toDouble(),
                min: 0,
                max: durationMilliseconds > 0
                    ? durationMilliseconds.toDouble()
                    : 1,
                onChanged: durationMilliseconds > 0
                    ? (value) => setState(
                        () => _previewPosition = Duration(
                          milliseconds: value.round(),
                        ),
                      )
                    : null,
                onChangeEnd: durationMilliseconds > 0
                    ? (value) => unawaited(
                        _seekPreview(Duration(milliseconds: value.round())),
                      )
                    : null,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 52),
          child: Text(
            '${_formatDuration(_previewPosition)} / '
            '${_formatDuration(_previewDuration)} · '
            '${_reference?.speed.toStringAsFixed(2) ?? '1.00'}x',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: _title,
          enabled: _phase != _RecordingPhase.saving,
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: '录音名称',
            counterText: '',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => _title = value,
        ),
        const SizedBox(height: 10),
        TextFormField(
          initialValue: _note,
          enabled: _phase != _RecordingPhase.saving,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: '练习感受（可选）',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => _note = value,
        ),
        if (_message case final message?) ...[
          const SizedBox(height: 8),
          Text(message, style: TextStyle(color: colors.error)),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: _phase == _RecordingPhase.saving
                    ? null
                    : _cancelWorkflow,
                child: const Text('删除重录'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                key: const Key('practice_recording_save'),
                onPressed: _phase == _RecordingPhase.saving
                    ? null
                    : () => _saveRecording(),
                icon: _phase == _RecordingPhase.saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: const Text('保存录音'),
              ),
            ),
          ],
        ),
        if (_draft?.planId != null) ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const Key('practice_recording_save_outcome'),
            onPressed: _phase == _RecordingPhase.saving
                ? null
                : () => _saveRecording(asPlanOutcome: true),
            icon: const Icon(Icons.emoji_events_outlined),
            label: Text(
              widget.planId == _draft?.planId ? '保存为本计划成果' : '保存为录制时的计划成果',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '成果会进入这个计划的时间线，便于和以后录制的版本对比。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _formatDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60);
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
