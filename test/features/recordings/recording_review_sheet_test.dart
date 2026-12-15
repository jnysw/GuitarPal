import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/app/practice_design/practice_sheet.dart';
import 'package:guitar_pal/core/platform/practice_audio_analyzer.dart';
import 'package:guitar_pal/domain/practice_recording/practice_recording.dart';
import 'package:guitar_pal/features/recordings/presentation/recording_review_sheet.dart';

import '../../support/performance_audio_fakes.dart';

final _take = PracticeRecording(
  id: 'test',
  sourceId: 'src',
  filePath: 'practice_recordings/test.m4a',
  referenceSpeed: .75,
  referenceStart: const Duration(seconds: 1),
  duration: const Duration(seconds: 12),
  title: '副歌 · 第二次',
  recordedAt: DateTime(2026, 12, 15),
  kind: PracticeRecordingKind.segmentTake,
);

class _DelayedMic extends FakePerformanceMic {
  final ready = Completer<void>();
  @override
  Future<void> playRecording(
    String path, {
    Duration position = Duration.zero,
  }) async {
    await ready.future;
    await super.playRecording(path, position: position);
  }
}

class _NoWaveform implements PracticeAudioAnalyzer {
  @override
  Future<PracticeAudioAnalysis> analyzeRecording(String relativePath) async =>
      throw const FormatException();
}

void main() {
  test('closing the review waits for an in-flight start before returning the shared player', () async {
    final audio = _DelayedMic()..files.add(_take.filePath);
    final player = RecordingReviewPlayer(
      take: _take,
      audio: audio,
      referenceIsPlaying: () => false,
    );
    final start = player.toggle();
    final stop = player.stop();
    audio.ready.complete();
    await Future.wait([start, stop]);
    expect(audio.playing, isFalse);
    expect(audio.playbackPath, isNull);
    expect(player.busy, isFalse);
    player.dispose();
  });

  testWidgets(
    'without a waveform the review can still play and seek, then releases audio when the reference starts',
    (tester) async {
      final audio = FakePerformanceMic()
        ..files.add(_take.filePath)
        ..duration = _take.duration;
      var reference = false;
      final player = RecordingReviewPlayer(
        take: _take,
        audio: audio,
        referenceIsPlaying: () => reference,
      );
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => showPracticeSheet<void>(
                  context: c,
                  title: '录音回听',
                  builder: (_) => RecordingReviewSheet(
                    player: player,
                    autoPlay: false,
                    analyzer: _NoWaveform(),
                  ),
                ),
                child: const Text('进入'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('进入'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_waveform')), findsNothing);
      Future<void> tap(String key) async {
        final button = find.byKey(Key(key));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tap('review_forward_5');
      expect(player.position, 5000);
      expect(audio.playing, isFalse);
      await tap('review_toggle');
      expect(audio.position, 5000);
      expect(audio.playing, isTrue);
      await tap('review_forward_5');
      expect(audio.position, 10000);
      final bar = tester.widget<Slider>(
        find.byKey(const Key('review_recording_position')),
      );
      bar.onChanged!(4000);
      expect(audio.position, 10000);
      bar.onChangeEnd!(4000);
      await tester.pump();
      expect(audio.position, 4000);
      reference = true;
      await tester.pump(const Duration(milliseconds: 300));
      expect(audio.playing, isFalse);
      expect(audio.playbackPath, isNull);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
      player.dispose();
    },
  );
}
