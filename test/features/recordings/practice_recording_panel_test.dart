import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/core/platform/practice_audio_recorder.dart';
import 'package:guitar_pal/domain/practice_recording/practice_recording.dart';
import 'package:guitar_pal/domain/practice_recording/practice_recording_repository.dart';
import 'package:guitar_pal/features/recordings/practice_recording_providers.dart';
import 'package:guitar_pal/features/recordings/presentation/practice_recording_panel.dart';

void main() {
  for (final requestedId in ['draft', 'outdated']) {
    testWidgets(
      'only the selected outcome draft enters silent review ($requestedId)',
      (tester) async {
        final repository = _MemoryRecordingRepository();
        final recorder = _OutcomeAudioRecorder();
        repository.drafts.add(
          PracticeRecording(
            id: 'draft',
            sourceId: 'song',
            planId: 'plan-a',
            kind: PracticeRecordingKind.segmentTake,
            filePath: 'practice_recordings/draft.m4a',
            duration: const Duration(seconds: 10),
            referenceStart: Duration.zero,
            referenceSpeed: 1,
            title: '练习 A',
            note: '第六小节',
            recordedAt: DateTime.utc(2026, 12, 16),
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              practiceAudioRecorderProvider.overrideWithValue(recorder),
              practiceRecordingRepositoryProvider.overrideWithValue(repository),
              practiceRecordingDraftRepositoryProvider.overrideWithValue(
                repository,
              ),
            ],
            child: MaterialApp(
              home: PracticeRecordingPanel(
                sourceId: 'song',
                planId: 'plan-a',
                outcomeTitle: '主歌',
                initialDraftId: requestedId,
                captureReference: () => const PracticeRecordingReference(
                  start: Duration.zero,
                  speed: 1,
                ),
                referencePosition: () => Duration.zero,
                referenceIsPlaying: () => false,
                seekReference: (_) async {},
                playReference: () async {},
                pauseReference: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (requestedId == 'draft') {
          expect(find.text('第六小节'), findsOneWidget);
          expect(find.text('保存成果录音'), findsOneWidget);
        } else {
          expect(find.text('还有一份草稿'), findsOneWidget);
          expect(find.text('第六小节'), findsNothing);
        }
        expect(recorder.playedPosition, isNull);
        expect(recorder.recording, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets(
    'standalone outcome supports pause, draft recovery and a pre-play seek',
    (tester) async {
      final recorder = _OutcomeAudioRecorder();
      final repository = _MemoryRecordingRepository();
      final completed = <bool?>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            practiceAudioRecorderProvider.overrideWithValue(recorder),
            practiceRecordingRepositoryProvider.overrideWithValue(repository),
            practiceRecordingDraftRepositoryProvider.overrideWithValue(
              repository,
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    completed.add(
                      await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => PracticeRecordingPanel(
                            sourceId: 'song',
                            planId: 'plan-a',
                            outcomeTitle: '前奏 · 指弹',
                            captureReference: () =>
                                const PracticeRecordingReference(
                                  start: Duration(seconds: 5),
                                  end: Duration(seconds: 11),
                                  speed: 1,
                                  segmentId: 'intro',
                                ),
                            referencePosition: () => Duration.zero,
                            referenceIsPlaying: () => false,
                            seekReference: (_) async {},
                            playReference: () async {},
                            pauseReference: () async {},
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('录制'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> press(String name) async {
        final button = find.byKey(Key('outcome_$name'));
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await tester.pump();
      }

      await tester.tap(find.text('录制'));
      await tester.pumpAndSettle();
      await press('start');
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump(const Duration(milliseconds: 120));
      expect(recorder.recording, isTrue);
      expect(recorder.meterReads, greaterThan(0));
      await press('pause');
      final count = recorder.meterReads;
      await tester.pump(const Duration(milliseconds: 300));
      expect(recorder.meterReads, count);
      expect(find.text('已暂停'), findsOneWidget);
      await press('pause');
      expect(recorder.pauses, [true, false]);
      await press('stop');
      await tester.pumpAndSettle();
      expect(repository.drafts.single.planId, 'plan-a');
      expect(repository.items, isEmpty);
      await tester.enterText(find.byKey(const Key('outcome_name')), '周三的前奏');
      await tester.enterText(find.byKey(const Key('outcome_note')), '慢慢来');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('保留草稿'));
      await tester.pumpAndSettle();
      expect(repository.drafts.single.title, '周三的前奏');
      expect(completed, [null]);
      await tester.tap(find.text('录制'));
      await tester.pumpAndSettle();
      await press('resume');
      await tester.pumpAndSettle();
      expect(find.text('慢慢来'), findsOneWidget);
      final seek = tester.widget<Slider>(find.byType(Slider));
      seek.onChanged!(seek.max / 2);
      await tester.pump(const Duration(milliseconds: 500));
      await press('play');
      expect(recorder.playedPosition, const Duration(seconds: 2));
      await press('save');
      await tester.pumpAndSettle();
      expect(completed, [null, true]);
      expect(repository.drafts, isEmpty);
      expect(repository.items.single.kind, PracticeRecordingKind.planOutcome);
      expect(repository.items.single.segmentId, 'intro');
      expect(repository.items.single.planId, 'plan-a');
      expect(repository.items.single.note, '慢慢来');
      expect(recorder.deletedPaths, isEmpty);
    },
  );

  testWidgets('records, compares, and saves a segment take', (tester) async {
    final recorder = _FakeAudioRecorder();
    final repository = _MemoryRecordingRepository();
    var referencePosition = const Duration(seconds: 12);
    var referencePlaying = false;
    final workflowStates = <bool>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          practiceAudioRecorderProvider.overrideWithValue(recorder),
          practiceRecordingRepositoryProvider.overrideWithValue(repository),
          practiceRecordingDraftRepositoryProvider.overrideWithValue(
            repository,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PracticeRecordingPanel(
                sourceId: 'source-1',
                planId: 'plan-1',
                captureReference: () => const PracticeRecordingReference(
                  start: Duration(seconds: 10),
                  end: Duration(seconds: 20),
                  speed: 0.75,
                  segmentId: 'segment-1',
                  segmentTitle: '副歌',
                ),
                referencePosition: () => referencePosition,
                referenceIsPlaying: () => referencePlaying,
                seekReference: (position) async {
                  referencePosition = position;
                },
                playReference: () async {
                  referencePlaying = true;
                },
                pauseReference: () async {
                  referencePlaying = false;
                },
                onWorkflowActiveChanged: workflowStates.add,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('录下这次练习'), findsOneWidget);
    await tester.tap(find.byKey(const Key('practice_recording_start')));
    await tester.pump();
    expect(find.text('准备演奏'), findsOneWidget);
    expect(referencePosition, const Duration(seconds: 10));

    for (var index = 0; index < 3; index += 1) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
    expect(recorder.startedRecordingId, isNotNull);
    expect(find.byKey(const Key('practice_recording_stop')), findsOneWidget);
    expect(referencePlaying, isTrue);

    await tester.tap(find.byKey(const Key('practice_recording_stop')));
    await tester.pump();
    expect(find.text('对比并保存'), findsOneWidget);
    expect(referencePlaying, isFalse);

    await tester.tap(find.text('我的录音'));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('practice_recording_preview_play_pause')),
    );
    await tester.pump();
    expect(recorder.playedPath, 'practice_recordings/take.m4a');
    expect(recorder.playedPosition, Duration.zero);

    await tester.tap(find.byKey(const Key('practice_recording_save')));
    await tester.pump();
    expect(repository.items, hasLength(1));
    final saved = repository.items.single;
    expect(saved.sourceId, 'source-1');
    expect(saved.planId, 'plan-1');
    expect(saved.segmentId, 'segment-1');
    expect(saved.kind, PracticeRecordingKind.segmentTake);
    expect(saved.referenceStart, const Duration(seconds: 10));
    expect(saved.referenceEnd, const Duration(seconds: 20));
    expect(saved.referenceSpeed, 0.75);
    expect(saved.filePath, 'practice_recordings/take.m4a');
    expect(workflowStates, [true, false]);
  });

  testWidgets('offers settings after microphone permission is blocked', (
    tester,
  ) async {
    final recorder = _FakeAudioRecorder(
      permission: MicrophonePermissionStatus.permanentlyDenied,
    );
    final repository = _MemoryRecordingRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          practiceAudioRecorderProvider.overrideWithValue(recorder),
          practiceRecordingRepositoryProvider.overrideWithValue(repository),
          practiceRecordingDraftRepositoryProvider.overrideWithValue(
            repository,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: PracticeRecordingPanel(
              sourceId: 'source-1',
              captureReference: () => const PracticeRecordingReference(
                start: Duration.zero,
                speed: 1,
              ),
              referencePosition: () => Duration.zero,
              referenceIsPlaying: () => false,
              seekReference: (_) async {},
              playReference: () async {},
              pauseReference: () async {},
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('practice_recording_start')));
    await tester.pump();
    expect(
      find.byKey(const Key('practice_recording_open_settings')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('practice_recording_open_settings')));
    await tester.pump();
    expect(recorder.didOpenSettings, isTrue);
  });

  testWidgets('explicitly saves a take as a plan outcome', (tester) async {
    final recorder = _FakeAudioRecorder();
    final repository = _MemoryRecordingRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          practiceAudioRecorderProvider.overrideWithValue(recorder),
          practiceRecordingRepositoryProvider.overrideWithValue(repository),
          practiceRecordingDraftRepositoryProvider.overrideWithValue(
            repository,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PracticeRecordingPanel(
                sourceId: 'source-1',
                planId: 'plan-1',
                captureReference: () => const PracticeRecordingReference(
                  start: Duration(seconds: 10),
                  end: Duration(seconds: 20),
                  speed: 0.8,
                  segmentId: 'segment-1',
                ),
                referencePosition: () => const Duration(seconds: 10),
                referenceIsPlaying: () => false,
                seekReference: (_) async {},
                playReference: () async {},
                pauseReference: () async {},
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('practice_recording_start')));
    await tester.pump();
    for (var index = 0; index < 3; index += 1) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
    await tester.tap(find.byKey(const Key('practice_recording_stop')));
    await tester.pump();
    expect(
      find.byKey(const Key('practice_recording_save_outcome')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('practice_recording_save_outcome')));
    await tester.pump();

    expect(repository.items, hasLength(1));
    expect(repository.items.single.kind, PracticeRecordingKind.planOutcome);
    expect(repository.items.single.planId, 'plan-1');
  });

  testWidgets('guards leaving a take and reopens only the same source draft', (
    tester,
  ) async {
    final recorder = _FakeAudioRecorder();
    final repository = _MemoryRecordingRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          practiceAudioRecorderProvider.overrideWithValue(recorder),
          practiceRecordingRepositoryProvider.overrideWithValue(repository),
          practiceRecordingDraftRepositoryProvider.overrideWithValue(
            repository,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  for (final sourceId in ['source-1', 'source-2'])
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(
                            appBar: AppBar(),
                            body: SingleChildScrollView(
                              child: PracticeRecordingPanel(
                                sourceId: sourceId,
                                captureReference: () =>
                                    const PracticeRecordingReference(
                                      start: Duration(seconds: 10),
                                      end: Duration(seconds: 20),
                                      speed: 0.75,
                                      segmentId: 'segment-1',
                                    ),
                                referencePosition: () =>
                                    const Duration(seconds: 10),
                                referenceIsPlaying: () => false,
                                seekReference: (_) async {},
                                playReference: () async {},
                                pauseReference: () async {},
                              ),
                            ),
                          ),
                        ),
                      ),
                      child: Text(sourceId),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('source-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('practice_recording_start')));
    await tester.pump();
    for (var index = 0; index < 3; index += 1) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.tap(find.byKey(const Key('practice_recording_stop')));
    await tester.pumpAndSettle();
    expect(repository.drafts.single.referenceSpeed, 0.75);
    expect(repository.items, isEmpty);
    await tester.enterText(find.byType(TextFormField).first, '想再听的副歌');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('要保留这次录音吗？'), findsOneWidget);
    await tester.tap(find.text('继续回听'));
    await tester.pumpAndSettle();
    expect(find.text('对比并保存'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留草稿'));
    await tester.pumpAndSettle();
    expect(find.text('source-1'), findsOneWidget);
    expect(repository.drafts.single.title, '想再听的副歌');
    expect(recorder.deletedPaths, isEmpty);

    await tester.tap(find.text('source-2'));
    await tester.pumpAndSettle();
    expect(find.text('继续回听草稿'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('source-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续回听草稿'));
    await tester.pumpAndSettle();
    expect(find.text('想再听的副歌'), findsOneWidget);
    expect(recorder.playedPath, isNull);
    await tester.tap(
      find.byKey(const Key('practice_recording_preview_play_pause')),
    );
    await tester.pump();
    expect(recorder.playedPath, 'practice_recordings/take.m4a');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('丢弃'));
    await tester.pumpAndSettle();
    expect(repository.drafts, isEmpty);
    expect(recorder.deletedPaths, ['practice_recordings/take.m4a']);
  });
}

class _OutcomeAudioRecorder extends _FakeAudioRecorder
    implements PlanCaptureControls {
  final pauses = <bool>[];
  int meterReads = 0;

  @override
  Future<void> startOutcome(String id) => start(recordingId: id);

  @override
  Future<void> setPaused(bool paused) async => pauses.add(paused);

  @override
  Future<double?> inputLevel() async {
    meterReads++;
    return 0.4;
  }

  @override
  Future<PracticeAudioRecordingResult> recoverOutcome(String id) => stop();
}

class _FakeAudioRecorder implements PracticeAudioRecorder {
  _FakeAudioRecorder({this.permission = MicrophonePermissionStatus.granted});

  MicrophonePermissionStatus permission;
  String? startedRecordingId;
  String? playedPath;
  Duration? playedPosition;
  bool didOpenSettings = false;
  bool recording = false;
  bool playbackLoaded = false;
  bool playbackPlaying = false;
  Duration playbackPosition = Duration.zero;
  final List<String> deletedPaths = [];

  @override
  Future<void> cancel() async {
    recording = false;
  }

  @override
  Future<void> deleteRecording(String relativePath) async {
    deletedPaths.add(relativePath);
  }

  @override
  Future<bool> isRecording() async => recording;

  @override
  Future<void> openAppSettings() async {
    didOpenSettings = true;
  }

  @override
  Future<void> pausePlayback() async {
    playbackPlaying = false;
  }

  @override
  Future<MicrophonePermissionStatus> permissionStatus() async => permission;

  @override
  Future<void> playRecording(
    String relativePath, {
    Duration position = Duration.zero,
  }) async {
    playedPath = relativePath;
    playedPosition = position;
    playbackLoaded = true;
    playbackPlaying = true;
    playbackPosition = position;
  }

  @override
  Future<PracticeAudioPlaybackSnapshot> playbackSnapshot() async {
    return PracticeAudioPlaybackSnapshot(
      isLoaded: playbackLoaded,
      isPlaying: playbackPlaying,
      position: playbackPosition,
      duration: const Duration(seconds: 4),
    );
  }

  @override
  Future<MicrophonePermissionStatus> requestPermission() async => permission;

  @override
  Future<String> resolveAbsolutePath(String relativePath) async {
    return '/app/files/$relativePath';
  }

  @override
  Future<void> seekPlayback(Duration position) async {
    playbackPosition = position;
  }

  @override
  Future<void> start({required String recordingId}) async {
    startedRecordingId = recordingId;
    recording = true;
  }

  @override
  Future<PracticeAudioRecordingResult> stop() async {
    recording = false;
    return const PracticeAudioRecordingResult(
      relativePath: 'practice_recordings/take.m4a',
      absolutePath: '/app/files/practice_recordings/take.m4a',
      duration: Duration(seconds: 4),
    );
  }

  @override
  Future<void> stopPlayback() async {
    playbackLoaded = false;
    playbackPlaying = false;
    playbackPosition = Duration.zero;
  }
}

class _MemoryRecordingRepository
    implements PracticeRecordingRepository, PracticeRecordingDraftRepository {
  final List<PracticeRecording> items = [];
  final List<PracticeRecording> drafts = [];

  @override
  Stream<PracticeRecording?> watchLatestDraft(
    String sourceId, {
    String? planId,
  }) => Stream.value(
    drafts
        .where(
          (item) =>
              item.sourceId == sourceId &&
              (planId == null || planId == item.planId),
        )
        .lastOrNull,
  );

  @override
  Future<void> saveDraft(PracticeRecording recording) async {
    await deleteDraft(recording);
    drafts.add(recording);
  }

  @override
  Future<bool> deleteDraft(PracticeRecording recording) async {
    final oldLength = drafts.length;
    drafts.removeWhere((item) => item.id == recording.id);
    return oldLength != drafts.length;
  }

  @override
  Future<void> delete(String id) async {
    items.removeWhere((item) => item.id == id);
  }

  @override
  Future<PracticeRecording?> getById(String id) async {
    return items.where((item) => item.id == id).firstOrNull;
  }

  @override
  Future<void> save(PracticeRecording recording) async {
    await deleteDraft(recording);
    items.removeWhere((item) => item.id == recording.id);
    items.add(recording);
  }

  @override
  Stream<List<PracticeRecording>> watchAll() => Stream.value(items);

  @override
  Stream<List<PracticeRecording>> watchByPlan(String planId) {
    return Stream.value(items.where((item) => item.planId == planId).toList());
  }

  @override
  Stream<List<PracticeRecording>> watchBySource(String sourceId) {
    return Stream.value(
      items.where((item) => item.sourceId == sourceId).toList(),
    );
  }
}
