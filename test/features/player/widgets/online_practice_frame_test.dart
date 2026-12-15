import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/app/practice_design/practice_design.dart';
import 'package:guitar_pal/features/player/widgets/online_practice_frame.dart';
import 'package:guitar_pal/features/player/widgets/practice_transport_bar.dart';
import 'package:guitar_pal/features/player/widgets/practice_volume_button.dart';
import 'package:guitar_pal/media/playback/loop_controller.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'online controls survive small screens, rotation and fullscreen at ${scale}x text',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final volume = ValueNotifier(1.0);
        addTearDown(volume.dispose);
        var fullscreen = false;
        var selected = OnlineTool.loop;
        var busy = false;
        var played = false;
        late StateSetter change;
        final loop = LoopController()
          ..setRange(
            LoopRange(start: Duration.zero, end: const Duration(seconds: 5)),
          );
        await tester.pumpWidget(
          MaterialApp(
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(scale),
                padding: const EdgeInsets.only(top: 30, bottom: 16),
              ),
              child: child!,
            ),
            home: StatefulBuilder(
              builder: (context, setState) {
                change = setState;
                return OnlinePracticeFrame(
                  title: '很长的练习名称，不应该挤掉全屏与录音入口',
                  actions: [
                    for (final i in [1, 2, 3])
                      RoundAction(Icons.music_note, '操作 $i', () {}),
                  ],
                  video: const ColoredBox(
                    key: Key('surface'),
                    color: Colors.black,
                  ),
                  fullscreen: fullscreen,
                  fullscreenFooter: const Text('全屏控制'),
                  tools: OnlinePracticeTools(
                    active: selected,
                    recordingActive: busy,
                    onSelect: (v) => setState(() => selected = v),
                    loop: PracticeLoopPanel(
                      id: 'online',
                      loop: loop,
                      ready: true,
                      onSetA: () {},
                      onSetB: () => true,
                      onToggle: loop.setEnabled,
                      onClear: loop.clear,
                      onSave: () {},
                    ),
                    recording: const Text('录音中'),
                    segments: const Text('选择一个片段'),
                  ),
                  transport: PracticeTransportBar(
                    id: 'online',
                    ready: true,
                    compact: true,
                    loopController: loop,
                    position: Duration.zero,
                    duration: const Duration(hours: 2),
                    segments: const [],
                    isPlaying: played,
                    onPlayPause: () => setState(() => played = !played),
                    onActivateSegment: (_) {},
                    speed: .75,
                    previewPosition: (_) {},
                    seek: (_) {},
                    onSpeed: () {},
                    extraAction: PracticeVolumeButton(
                      player: volume,
                      enabled: () => true,
                      volume: () => volume.value,
                      onChanged: (v) => volume.value = v,
                      onChangeEnd: (v) => volume.value = v,
                    ),
                  ),
                );
              },
            ),
          ),
        );
        Finder key(String name) => find.byKey(Key(name));
        final initial = tester.element(key('surface'));
        for (final size in const [
          Size(320, 568),
          Size(568, 320),
          Size(874, 402),
          Size(402, 874),
        ]) {
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size');
          expect(tester.element(key('surface')), same(initial));
          expect(key('online_play_pause').hitTestable(), findsOneWidget);
          expect(key('practice_speed_settings').hitTestable(), findsOneWidget);
          await tester.tap(key('practice_volume_settings'));
          await tester.pumpAndSettle();
          final slider = key('playback_volume_slider');
          final rect = tester.getRect(slider);
          expect(rect.height, greaterThan(rect.width));
          expect(rect.top, greaterThanOrEqualTo(30));
          expect(rect.bottom, lessThanOrEqualTo(size.height - 16));
          await tester.tapAt(rect.center);
          await tester.pumpAndSettle();
          expect(volume.value, closeTo(.5, .02));
          await tester.dragFrom(rect.center, const Offset(0, 30));
          await tester.pumpAndSettle();
          expect(volume.value, lessThan(.5));
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(slider, findsNothing);
          expect(tester.takeException(), isNull, reason: 'volume: $size');
          expect(tester.element(key('surface')), same(initial));
          expect(key('online_section_loop').hitTestable(), findsOneWidget);
          expect(key('online_section_recording').hitTestable(), findsOneWidget);
          await tester.tap(key('online_section_recording'));
          await tester.pumpAndSettle();
          change(() => busy = true);
          await tester.pump();
          await tester.tap(key('online_section_loop'));
          await tester.pumpAndSettle();
          expect(selected, OnlineTool.recording);
          change(() => busy = false);
          await tester.pump();
          await tester.tap(key('online_section_loop'));
          await tester.pumpAndSettle();
          expect(selected, OnlineTool.loop);
          await tester.tap(key('online_play_pause'));
          await tester.pump();
          expect(find.byTooltip(played ? '暂停' : '播放'), findsOneWidget);
        }
        change(() => fullscreen = true);
        await tester.pumpAndSettle();
        expect(tester.element(key('surface')), same(initial));
        expect(find.text('全屏控制'), findsOneWidget);
        expect(find.byType(PracticeTransportBar), findsNothing);
        change(() => fullscreen = false);
        await tester.pump();
        expect(tester.element(key('surface')), same(initial));
        expect(loop.enabled, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
