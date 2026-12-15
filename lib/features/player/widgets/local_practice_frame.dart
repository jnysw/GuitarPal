import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_segment/practice_segment.dart';
import '../../../media/playback/local_video_playback_controller.dart';
import 'chord_practice_sheet.dart';
import 'chord_track_provider.dart';
import 'practice_chord_board.dart';
import 'practice_workspace.dart';

typedef ChordBoardBuilder = Widget Function(
  ChordBoardLayout mode,
  VoidCallback? onPreview,
  ValueChanged<ChordTrack>? onFingering,
);

enum _Split {
  standard('默认分栏', .393),
  tools('工具优先', .30),
  teaching('教学优先', .656),
  closed('收起教学', 0);

  const _Split(this.label, this.fraction);
  final String label;
  final double fraction;
}

/// The native texture and tool stack each have one stable element. Resizing,
/// collapsing a pane or moving the transport must never create another player.
class LocalPracticeFrame extends StatefulWidget {
  const LocalPracticeFrame({
    super.key,
    required this.title,
    required this.video,
    required this.controller,
    required this.fullscreen,
    required this.workspace,
    required this.selectedSection,
    required this.actions,
    required this.tracks,
    required this.chordsExpanded,
    required this.onActivateSegment,
    required this.segments,
    required this.recording,
    required this.onRotate,
    required this.openToolsRevision,
    this.onScope,
    this.fullscreenOverlay,
    this.board,
  });
  final String title;
  final LocalVideoPlaybackController? controller;
  final Widget video;
  final Widget? fullscreenOverlay;
  final List<Widget> actions;
  final Widget Function(bool wide) workspace;
  final ChordBoardBuilder? board;
  final List<ChordTrack> tracks;
  final List<PracticeSegment> segments;
  final ValueChanged<PracticeSegment> onActivateSegment;
  final VoidCallback onRotate;
  final VoidCallback? onScope;
  final int selectedSection, openToolsRevision;
  final bool fullscreen, recording, chordsExpanded;
  @override
  State<LocalPracticeFrame> createState() => _LocalPracticeFrameState();
}

class _LocalPracticeFrameState extends State<LocalPracticeFrame> {
  double _split = _Split.standard.fraction;
  double? _dragWidth;
  bool _collapseOnRelease = false;
  bool? _preview, _follow, _showFilm;
  bool _peek = false;
  String? _fingering;
  bool get _closed => _split == 0;

  @override
  void didUpdateWidget(LocalPracticeFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedSection != oldWidget.selectedSection ||
        widget.openToolsRevision != oldWidget.openToolsRevision ||
        widget.recording && !oldWidget.recording) {
      _preview = null;
      _follow = false;
      _fingering = null;
      _peek = false;
    }
    if (widget.tracks.isEmpty) _fingering = null;
  }

  void _setSplit(_Split value) => setState(() {
    _split = value.fraction;
    _dragWidth = null;
    _collapseOnRelease = false;
    _peek = false;
  });

  Future<void> _layoutMenu() async {
    final next = await showDialog<_Split>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: const Color(0xff17142e),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(32),
          side: const BorderSide(color: PracticeColors.outline),
        ),
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 424),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 4; i += 2) ...[
                    if (i != 0) const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final item in _Split.values.skip(i).take(2)) ...[
                          if (item.index.isOdd) const SizedBox(width: 8),
                          Expanded(
                            child: PracticePill(
                              item.label,
                              () => Navigator.pop(context, item),
                              height: 44,
                              color: item.fraction == _split
                                  ? PracticeColors.violet
                                  : PracticeColors.glass,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && next != null) _setSplit(next);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height && size.width >= 540;
    final dual = widget.tracks.isNotEmpty;
    final follow =
        !widget.recording &&
        widget.board != null &&
        (_follow ?? (dual && widget.selectedSection == 0));
    final tools = widget.selectedSection != 0;
    final scene = wide
        ? (follow
              ? PracticeScene.landscapeFollow
              : PracticeScene.landscapeTools)
        : (tools ? PracticeScene.tools : PracticeScene.playing);
    final full = widget.fullscreen;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final film = _preview ?? (!tools || widget.board == null);
    final side = wide
        ? (size.width > 790 ? 40.0 : 14.0)
        : (size.width >= 370 ? 20.0 : 12.0);
    final finger = widget.tracks
        .where((t) => t.task.id == _fingering)
        .firstOrNull;
    final showingFingers =
        wide && !full && finger != null && widget.controller != null;
    final presenting = _closed && !_peek;
    const overlays = SystemUiOverlayStyle.light;
    final theme = PracticeColors.theme(context);
    // Keep transient messages off the playback controls even after rotation.
    final clearTransport = !keyboard && !full && size.height >= 310;
    return Theme(
      data: clearTransport
          ? theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(
                behavior: SnackBarBehavior.floating,
                insetPadding: EdgeInsets.fromLTRB(18, 4, 18, wide ? 120 : 112),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            )
          : theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlays,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: PracticeBackdrop(
            scene,
            child: SafeArea(
              left: !full,
              right: !full,
              top: !full,
              bottom: !full,
              minimum: full
                  ? EdgeInsets.zero
                  : EdgeInsets.fromLTRB(
                      side,
                      wide ? 10 : 6,
                      side,
                      wide ? 10 : 8,
                    ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final width = box.maxWidth, height = box.maxHeight;
                  final short = height < (wide ? 275 : 510);
                  final header = full ? 0.0 : (short ? 46.0 : 60.0);
                  final top = math.min(height, header);
                  final usable = math.max(0.0, height - top);
                  final bodyWidth = wide ? width : math.min(width, 660.0);
                  final x = (width - bodyWidth) / 2;
                  final gap = wide ? 12.0 : 8.0;
                  final small = math.min(248.0, (width - gap) * .475);
                  final split = _peek ? _Split.standard.fraction : _split;
                  final left = wide
                      ? ((width - gap) * split).clamp(
                          small,
                          width - gap - small,
                        )
                      : bodyWidth;
                  final right = wide ? (presenting ? 52.0 : left + gap) : x;
                  final preview = wide
                      ? !presenting && (!dual || (_showFilm ?? false))
                      : film;
                  final showBoard =
                      !full &&
                      widget.board != null &&
                      !keyboard &&
                      !wide &&
                      usable >= 304;
                  final expanded =
                      (!tools || _preview == true) &&
                      dual &&
                      widget.chordsExpanded;
                  final portraitExtra = math.max(
                    0.0,
                    usable - (usable > 540 ? 334 : 254),
                  );
                  final reserve = !showBoard
                      ? 0.0
                      : expanded
                      ? (usable > 530 ? 152.0 : 72.0)
                      : 62.0;
                  final filmHeight = math.min(
                    math.min(bodyWidth * 9 / 16, 300.0),
                    math.max(0.0, portraitExtra - reserve - 2 * gap),
                  );
                  final compact = usable < 276 || left < 282;
                  final controlHeight = wide && !keyboard && usable > 124
                      ? (presenting
                            ? 70.0
                            : compact
                            ? 86.0
                            : 114.0)
                      : 0.0;
                  final mediaHeight = math.max(
                    0.0,
                    usable - controlHeight - (wide ? 5 : 0),
                  );
                  final videoHeight = wide ? mediaHeight : filmHeight;
                  final visible = !keyboard && preview && videoHeight >= 64;
                  final afterVideo = visible ? videoHeight + gap : 0.0;
                  final boardHeight = !showBoard
                      ? 0.0
                      : math.min(
                          expanded ? (visible ? 192.0 : 320.0) : 64.0,
                          math.max(0.0, portraitExtra - afterVideo - gap),
                        );
                  final chordHeight = boardHeight >= 44 ? boardHeight : 0.0;
                  final workspaceTop = wide
                      ? top
                      : top +
                            afterVideo +
                            (chordHeight > 0 ? chordHeight + gap : 0);
                  final active = widget.controller;
                  final inline = presenting && width > 544;
                  final offset = wide ? 0.0 : x;
                  final hideWorkspace =
                      full || (wide && (follow || showingFingers));
                  final videoRect = full
                      ? Offset.zero & box.biggest
                      : Rect.fromLTWH(
                          offset,
                          top,
                          left,
                          visible
                              ? videoHeight
                              : math.max(80.0, math.min(usable, left * 9 / 16)),
                        );
                  final mode = !expanded
                      ? ChordBoardLayout.compact
                      : visible
                      ? ChordBoardLayout.video
                      : ChordBoardLayout.dual;
                  void openFingering(ChordTrack t) =>
                      setState(() => _fingering = t.task.id);
                  void toggle() => setState(() => _preview = !film);

                  return Stack(
                    children: [
                      Positioned.fromRect(
                        key: const ValueKey('practice_video_slot'),
                        rect: videoRect,
                        child: Offstage(
                          offstage: !visible && !full,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(full ? 0 : 26),
                            child: widget.video,
                          ),
                        ),
                      ),
                      Positioned(
                        key: const ValueKey('local_video_controls_region'),
                        top: full ? 0 : workspaceTop,
                        left: full ? 0 : right,
                        right: full ? 0 : x,
                        bottom: !full && wide && presenting && !keyboard
                            ? controlHeight + 6
                            : 0,
                        child: Offstage(
                          offstage: hideWorkspace,
                          child: PracticeSurface(
                            radius: wide ? 26 : 0,
                            color: wide
                                ? const Color(0x661b1f28)
                                : Colors.transparent,
                            borderColor: wide
                                ? PracticeColors.outline
                                : Colors.transparent,
                            padding: wide
                                ? const EdgeInsets.fromLTRB(12, 10, 12, 6)
                                : EdgeInsets.zero,
                            child: TickerMode(
                              enabled: !hideWorkspace,
                              child: widget.workspace(wide),
                            ),
                          ),
                        ),
                      ),
                      if (full && widget.fullscreenOverlay != null)
                        widget.fullscreenOverlay!,
                      if (!full) ...[
                        if (height >= 46)
                          Positioned(
                            left: x,
                            top: 0,
                            height: top - (short ? 2 : 7),
                            width: wide
                                ? (presenting ? (width - gap) * .39 : left)
                                : bodyWidth,
                            child: _header(
                              context,
                              wide: wide,
                              film: wide ? preview : film,
                              canSwitch: wide
                                  ? dual && !presenting
                                  : usable > 323,
                              onToggle: wide
                                  ? () => setState(() => _showFilm = !preview)
                                  : toggle,
                            ),
                          ),
                        if (chordHeight > 0)
                          Positioned(
                            left: x,
                            top: top + afterVideo,
                            width: bodyWidth,
                            height: chordHeight,
                            child: widget.board!(
                              mode,
                              tools && !visible
                                  ? () => setState(() => _preview = true)
                                  : null,
                              null,
                            ),
                          ),
                        if (wide) ...[
                          if (height >= 46)
                            Positioned(
                              top: 0,
                              right: 0,
                              height: top - (short ? 2 : 7),
                              left: presenting
                                  ? (width - gap) * .39 + gap
                                  : right,
                              child: Center(
                                child: PracticeTabs(
                                  keys: const [
                                    Key('practice_follow_tab'),
                                    Key('practice_tools_tab'),
                                  ],
                                  labels: const ['跟随和弦', '练习工具'],
                                  index: follow ? 0 : 1,
                                  disabled: {
                                    if (widget.recording ||
                                        widget.board == null)
                                      0,
                                  },
                                  onSelected: (v) => setState(() {
                                    _follow = v == 0;
                                    _fingering = null;
                                  }),
                                ),
                              ),
                            ),
                          if (!presenting && !visible && !keyboard && dual)
                            Positioned(
                              left: 0,
                              top: top,
                              width: left,
                              height: mediaHeight,
                              child: widget.board!(
                                follow
                                    ? ChordBoardLayout.current
                                    : ChordBoardLayout.teaching,
                                null,
                                openFingering,
                              ),
                            ),
                          if (presenting && !keyboard)
                            Positioned(
                              left: 0,
                              top: top,
                              width: 44,
                              height: mediaHeight,
                              child: Center(
                                child: Tooltip(
                                  message: '临时展开教学',
                                  child: PracticeSurface(
                                    key: const Key('practice_peek'),
                                    radius: 16,
                                    onTap: () => setState(() => _peek = true),
                                    child: const SizedBox(
                                      width: 42,
                                      height: 76,
                                      child: Icon(Icons.chevron_right_rounded),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if ((follow || showingFingers) && !keyboard)
                            Positioned(
                              left: right,
                              right: 0,
                              top: top,
                              bottom: presenting ? controlHeight + 6 : 0,
                              child: showingFingers
                                  ? ChordPracticeSheet(
                                      playback: finger.playback,
                                      controller: active!,
                                      onClose: () =>
                                          setState(() => _fingering = null),
                                    )
                                  : widget.board!(
                                      presenting || visible
                                          ? ChordBoardLayout.focus
                                          : ChordBoardLayout.next,
                                      null,
                                      openFingering,
                                    ),
                            ),
                          if (!presenting && !_peek && !keyboard)
                            Positioned(
                              left: left + gap / 2 - 12,
                              top: top,
                              bottom: 0,
                              width: 24,
                              child: Semantics(
                                label: '调整分栏宽度',
                                value: _collapseOnRelease
                                    ? '松开收起教学'
                                    : '教学区 ${(_split * 100).round()}%',
                                increasedValue: _Split.teaching.label,
                                decreasedValue: _Split.tools.label,
                                onIncrease: () => _setSplit(_Split.teaching),
                                onDecrease: () => _setSplit(_Split.tools),
                                child: GestureDetector(
                                  key: const Key('practice_layout_handle'),
                                  behavior: HitTestBehavior.opaque,
                                  onDoubleTap: () => _setSplit(_Split.standard),
                                  onHorizontalDragStart: (_) =>
                                      _dragWidth = left,
                                  onHorizontalDragUpdate: (event) => setState(
                                    () {
                                      // Accumulate the pointer motion beyond the minimum
                                      // panel width. The divider can then be dragged closed.
                                      final available = width - gap;
                                      final desired =
                                          (_dragWidth ?? left) + event.delta.dx;
                                      _dragWidth = desired.clamp(
                                        0.0,
                                        available,
                                      );
                                      _collapseOnRelease =
                                          desired < small * .54;
                                      _split =
                                          desired.clamp(
                                            small,
                                            available - small,
                                          ) /
                                          available;
                                    },
                                  ),
                                  onHorizontalDragEnd: (_) {
                                    if (_collapseOnRelease) {
                                      _setSplit(_Split.closed);
                                    } else {
                                      _dragWidth = null;
                                    }
                                  },
                                  onHorizontalDragCancel: () => setState(() {
                                    _dragWidth = null;
                                    _collapseOnRelease = false;
                                  }),
                                  child: Center(
                                    child: Container(
                                      width: _collapseOnRelease ? 10 : 6,
                                      height: _collapseOnRelease ? 64 : 44,
                                      decoration: BoxDecoration(
                                        color: _collapseOnRelease
                                            ? PracticeColors.paper
                                            : PracticeColors.lime,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (active != null && controlHeight > 0)
                            Positioned(
                              left: presenting ? right : 0,
                              width: presenting ? width - right : left,
                              bottom: 0,
                              height: controlHeight,
                              child: AnimatedBuilder(
                                animation: active,
                                builder: (context, _) => Align(
                                  alignment: Alignment.center,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: SizedBox(
                                      width: presenting ? width - right : left,
                                      child: PracticeTransport(
                                        controller: active,
                                        landscape: true,
                                        compact:
                                            compact || presenting && !inline,
                                        inline: inline,
                                        segments: widget.segments,
                                        onActivateSegment:
                                            widget.onActivateSegment,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context, {
    required bool wide,
    required bool film,
    required bool canSwitch,
    required VoidCallback onToggle,
  }) {
    return LayoutBuilder(
      builder: (context, box) {
        final tight = box.maxWidth < 318;
        final small = box.maxWidth < 268;
        final toggleLabel = wide
            ? (film ? '显示指法' : '显示视频')
            : (film ? '收起预览' : '展开预览');
        return Row(
          children: [
            RoundAction(
              Icons.chevron_left_rounded,
              '返回',
              () => Navigator.maybePop(context),
              size: small ? 36 : 44,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: practiceText(tight ? 18 : 22, weight: FontWeight.w700),
              ),
            ),
            if (wide)
              PracticePill(
                _peek ? '恢复分栏' : '布局',
                _peek ? () => _setSplit(_Split.standard) : _layoutMenu,
                key: const Key('practice_layout_menu'),
                padding: 12,
                height: 34,
              ),
            if (wide &&
                widget.onScope != null &&
                widget.selectedSection == 1 &&
                !_peek &&
                !small &&
                _follow != true)
              Padding(
                padding: const EdgeInsets.only(left: 5),
                child: tight
                    ? RoundAction(
                        Icons.tune_rounded,
                        '分析范围',
                        widget.onScope,
                        key: const Key('practice_analysis_scope'),
                        plain: true,
                        size: 36,
                        iconSize: 20,
                      )
                    : PracticePill(
                        '分析范围',
                        widget.onScope,
                        key: const Key('practice_analysis_scope'),
                        padding: 9,
                        height: 34,
                        fontSize: 13,
                      ),
              ),
            if (wide && _peek)
              RoundAction(
                Icons.close_rounded,
                '收起预览',
                () => setState(() => _peek = false),
                plain: true,
                size: 38,
              )
            else if (canSwitch &&
                (wide
                    ? !small ||
                          !(_follow == false && widget.selectedSection == 1)
                    : widget.selectedSection == 0 ||
                          film ||
                          widget.board == null))
              tight || wide
                  ? RoundAction(
                      film
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      toggleLabel,
                      onToggle,
                      key: const Key('practice_toggle_preview'),
                      plain: true,
                      size: 36,
                      iconSize: 20,
                    )
                  : PracticePill(
                      toggleLabel,
                      onToggle,
                      key: const Key('practice_toggle_preview'),
                      padding: 7,
                      height: 36,
                      border: Colors.transparent,
                      color: Colors.transparent,
                      fontSize: 13,
                    ),
            if (!wide) ...widget.actions,
            RoundAction(
              Icons.screen_rotation_alt_rounded,
              wide ? '切换竖屏' : '切换横屏',
              widget.onRotate,
              key: const Key('practice_orientation'),
              plain: true,
              size: tight ? 36 : 40,
              iconSize: 20,
            ),
          ],
        );
      },
    );
  }
}

/// A first-frame affordance over the actual texture. Never replace the native
/// view when playback starts, a frame is scrubbed, or the layout is changed.
class PracticeVideoCue extends StatelessWidget {
  const PracticeVideoCue({
    required this.controller,
    required this.initial,
    this.segmentTitle,
    super.key,
  });

  final LocalVideoPlaybackController? controller;
  final bool initial;
  final String? segmentTitle;

  @override
  Widget build(BuildContext context) {
    final player = controller;
    if (player == null || !player.isReady) {
      return IgnorePointer(
        child: Center(
          child: player?.playerError != null
              ? const Icon(
                  Icons.videocam_off_outlined,
                  color: PracticeColors.subtle,
                )
              : const CircularProgressIndicator.adaptive(),
        ),
      );
    }
    final playing = player.isPlaying;
    final prompt = initial && !playing && player.position == Duration.zero;
    return Semantics(
      label: playing ? '暂停视频' : '播放视频',
      button: true,
      child: GestureDetector(
        key: const Key('practice_video_tap'),
        behavior: HitTestBehavior.opaque,
        onTap: playing ? player.pause : player.play,
        child: prompt
            ? ExcludeSemantics(
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0x8228243f),
                        Color(0x261b192e),
                        Color(0x82151324),
                      ],
                    ),
                    borderRadius: BorderRadius.all(Radius.circular(26)),
                    border: Border.fromBorderSide(
                      BorderSide(color: PracticeColors.outline),
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final roomy = bounds.maxHeight >= 134;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 48,
                          vertical: 8,
                        ),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: DecoratedBox(
                              key: const Key('practice_start_video'),
                              decoration: BoxDecoration(
                                color: const Color(0xd8111016),
                                borderRadius: BorderRadius.circular(32),
                                border: Border.all(
                                  color: PracticeColors.outline,
                                ),
                              ),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  8,
                                  8,
                                  roomy ? 18 : 8,
                                  8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.play_circle_fill_rounded,
                                      size: 36,
                                      color: PracticeColors.lime,
                                    ),
                                    if (roomy) ...[
                                      const SizedBox(width: 8),
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text('轻点播放', style: practiceText(14)),
                                          if (segmentTitle != null)
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 180,
                                              ),
                                              child: Text(
                                                segmentTitle!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: practiceText(
                                                  13,
                                                  color: PracticeColors.lime,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              )
            : null,
      ),
    );
  }
}
