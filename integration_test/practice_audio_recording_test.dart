import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/core/platform/practice_audio_analyzer.dart';
import 'package:guitar_pal/core/platform/practice_audio_recorder.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('plan take can pause, resume and recover its encoded duration', (
    tester,
  ) async {
    if (!Platform.isAndroid) return;
    const recorder = MethodChannelPracticeAudioRecorder();
    final id = 'plan_${DateTime.now().microsecondsSinceEpoch}';
    String? savedPath;
    addTearDown(() async {
      if (await recorder.isRecording()) await recorder.cancel();
      if (savedPath != null) await recorder.deleteRecording(savedPath);
    });
    expect(
      await recorder.permissionStatus(),
      MicrophonePermissionStatus.granted,
    );
    await recorder.startOutcome(id);
    final clock = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 1050));
    expect(await recorder.inputLevel(), inInclusiveRange(0, 1));
    await recorder.setPaused(true);
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    await recorder.setPaused(false);
    await Future<void>.delayed(const Duration(milliseconds: 950));
    final result = await recorder.stop();
    savedPath = result.relativePath;
    // Do not bill a pause as practice time. Allow encoder priming and OS
    // scheduling overhead when comparing the file with the wall clock.
    expect(result.duration, greaterThan(const Duration(milliseconds: 1400)));
    expect(
      result.duration,
      lessThan(clock.elapsed - const Duration(milliseconds: 750)),
    );
    final recovered = await recorder.recoverOutcome(id);
    expect(recovered.relativePath, result.relativePath);
    expect(
      recovered.duration.inMilliseconds,
      closeTo(result.duration.inMilliseconds, 100),
    );
    expect(await recorder.inputLevel(), isNull);
  });

  testWidgets('records, commits, resolves, and deletes a private M4A file', (
    tester,
  ) async {
    if (!Platform.isAndroid) return;

    const recorder = MethodChannelPracticeAudioRecorder();
    const analyzer = MethodChannelPracticeAudioAnalyzer();
    String? committedRelativePath;
    addTearDown(() async {
      if (await recorder.isRecording()) await recorder.cancel();
      final path = committedRelativePath;
      if (path != null) {
        await recorder.deleteRecording(path);
      }
    });

    expect(
      await recorder.permissionStatus(),
      MicrophonePermissionStatus.granted,
      reason: 'Grant RECORD_AUDIO to the integration-test app before running.',
    );

    final recordingId = 'integration_${DateTime.now().microsecondsSinceEpoch}';
    await recorder.start(recordingId: recordingId);
    expect(await recorder.isRecording(), isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final result = await recorder.stop();
    committedRelativePath = result.relativePath;

    expect(result.relativePath, 'practice_recordings/$recordingId.m4a');
    expect(result.duration, greaterThan(const Duration(seconds: 1)));
    expect(File(result.absolutePath).lengthSync(), greaterThan(0));
    final resolvedPath = await recorder.resolveAbsolutePath(
      result.relativePath,
    );
    expect(File(resolvedPath).existsSync(), isTrue);
    expect(
      File(resolvedPath).resolveSymbolicLinksSync(),
      File(result.absolutePath).resolveSymbolicLinksSync(),
    );

    final analysis = await analyzer.analyzeRecording(result.relativePath);
    expect(analysis.duration, greaterThan(const Duration(seconds: 1)));
    expect(analysis.waveform, isNotEmpty);
    expect(
      analysis.waveform.every((value) => value >= 0 && value <= 1),
      isTrue,
    );
    expect(analysis.sampleRate, greaterThan(0));
    expect(analysis.channelCount, greaterThan(0));
    expect(analysis.averageLoudnessDbfs, inInclusiveRange(-120, 0));
    expect(analysis.peakLevelDbfs, inInclusiveRange(-120, 0));
    expect(analysis.silenceRatio, inInclusiveRange(0, 1));
    expect(analysis.algorithmVersion, 'energy-onset-v1');

    await recorder.playRecording(result.relativePath);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final playback = await recorder.playbackSnapshot();
    expect(playback.isLoaded, isTrue);
    expect(playback.duration, greaterThan(Duration.zero));
    await recorder.seekPlayback(const Duration(milliseconds: 500));
    await recorder.pausePlayback();
    await recorder.stopPlayback();

    await recorder.deleteRecording(result.relativePath);
    committedRelativePath = null;
    expect(File(result.absolutePath).existsSync(), isFalse);
  });
}
