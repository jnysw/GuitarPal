import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/practice_design/practice_design.dart';

/// Keep the native web view at the same element path through rotation and
/// fullscreen. YouTube's fullscreen transport sits outside the player.
class OnlinePracticeFrame extends StatelessWidget {
  const OnlinePracticeFrame({
    super.key,
    required this.title,
    required this.actions,
    required this.video,
    required this.fullscreen,
    required this.tools,
    required this.transport,
    this.fullscreenFooter,
  });
  final String title;
  final List<Widget> actions;
  final Widget video, tools, transport;
  final Widget? fullscreenFooter;
  final bool fullscreen;

  @override
  Widget build(BuildContext context) => Theme(
    data: PracticeColors.theme(context, dark: true),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(
          builder: (context, box) {
            final pad = MediaQuery.paddingOf(context);
            final side = box.maxWidth > box.maxHeight && box.maxWidth >= 500;
            final margin = fullscreen
                ? 0.0
                : side
                ? 12.0
                : box.maxWidth >= 370
                ? 20.0
                : 12.0;
            final left = pad.left + margin;
            final width = math.max(
              0.0,
              box.maxWidth - left - pad.right - margin,
            );
            final top = pad.top + (fullscreen ? 0 : 4);
            final height = math.max(
              0.0,
              box.maxHeight - top - pad.bottom - (fullscreen ? 0 : 8),
            );
            final header = fullscreen ? 0.0 : 52.0;
            final content = math.max(0.0, height - header);
            final footer = fullscreenFooter == null
                ? 0.0
                : math.min(
                    height,
                    (height - 200).clamp(48.0, width < 490 ? 156.0 : 104.0),
                  );
            final split = !fullscreen && side;
            final mediaWidth = split ? (width - 12) * .51 : width;
            final short = content < (fullscreenFooter == null ? 230 : 286);
            final besideHeader = split && mediaWidth >= 328;
            final underVideo = split && !short;
            final bar = content < 98 ? 0.0 : 86.0;
            final mediaHeight = fullscreen
                ? math.max(0.0, height - footer)
                : split
                ? content - (underVideo ? bar : 0)
                : math.min(
                    (mediaWidth * 9 / 16).clamp(200.0, 420.0),
                    math.max(0.0, content - bar - 110),
                  );
            final right = split ? left + mediaWidth + 12 : left;
            final panelWidth = math.max(0.0, left + width - right);
            final panelOffset = split
                ? (besideHeader ? -header : 0.0)
                : mediaHeight + 10;
            final panelHeight = math.max(
              0.0,
              content - panelOffset - (underVideo ? 0 : bar),
            );
            return Stack(
              children: [
                Positioned.fill(
                  child: PracticeBackdrop(
                    side ? PracticeScene.landscapeTools : PracticeScene.playing,
                    child: fullscreen
                        ? const ColoredBox(color: Colors.black)
                        : const SizedBox.expand(),
                  ),
                ),
                Positioned(
                  left: left,
                  top: top + header,
                  width: mediaWidth,
                  height: mediaHeight,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(fullscreen ? 0 : 22),
                    child: ColoredBox(color: Colors.black, child: video),
                  ),
                ),
                if (fullscreen && fullscreenFooter != null)
                  Positioned(
                    left: left,
                    top: top + mediaHeight,
                    width: width,
                    height: footer,
                    child: fullscreenFooter!,
                  ),
                if (!fullscreen) ...[
                  Positioned(
                    left: left,
                    top: top,
                    width: besideHeader ? mediaWidth : width,
                    height: header - 4,
                    child: PracticeHeading(title, trailing: actions),
                  ),
                  Positioned(
                    left: right,
                    top: top + header + panelOffset,
                    width: panelWidth,
                    height: panelHeight,
                    child: tools,
                  ),
                  if (bar > 0)
                    Positioned(
                      left: underVideo ? left : right,
                      top: top + height - bar,
                      width: underVideo ? mediaWidth : panelWidth,
                      height: bar,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: transport,
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

enum OnlineTool { loop, recording, segments }

class OnlinePracticeTools extends StatelessWidget {
  const OnlinePracticeTools({
    super.key,
    required this.active,
    required this.onSelect,
    required this.loop,
    required this.segments,
    this.recording,
    this.recordingActive = false,
    this.notice,
    this.original,
  });
  final OnlineTool active;
  final ValueChanged<OnlineTool> onSelect;
  final Widget loop, segments;
  final Widget? notice, original, recording;
  final bool recordingActive;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      OnlineTool.loop,
      if (recording != null) OnlineTool.recording,
      OnlineTool.segments,
    ];
    final selected = math.max(0, tabs.indexOf(active));
    Widget scroll(String name, Widget panel) => SingleChildScrollView(
      key: PageStorageKey('web_tools_$name'),
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notice != null) ...[notice!, const SizedBox(height: 8)],
          panel,
          if (original != null) ...[const SizedBox(height: 12), original!],
          const SizedBox(height: 8),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (box.maxHeight >= 60) ...[
            PracticeTabs(
              labels: ['循环', if (recording != null) '录音', '片段'],
              keys: [for (final t in tabs) Key('online_section_${t.name}')],
              index: selected,
              onSelected: (index) => onSelect(tabs[index]),
              disabled: {
                if (recordingActive)
                  for (final (i, t) in tabs.indexed)
                    if (t != OnlineTool.recording) i,
              },
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: IndexedStack(
              index: selected,
              sizing: StackFit.expand,
              children: [
                scroll('loop', loop),
                if (recording != null)
                  TickerMode(
                    enabled: active == OnlineTool.recording,
                    child: recording!,
                  ),
                scroll('segments', segments),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
