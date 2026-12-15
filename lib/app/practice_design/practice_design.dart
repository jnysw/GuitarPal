import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'practice_backdrop.dart';
export 'practice_backdrop.dart';

abstract final class PracticeColors {
  static const ink = Color(0xff1b1f28);
  static const paper = Color(0xfffcfcfc);
  static const lime = Color(0xff93ff87);
  static const violet = Color(0xff523bcc);
  static const pale = Color(0xffddd9ff);
  static const mist = Color(0xfff0eef7);
  static const secondary = Color(0xff504b66);
  static const subtle = Color(0xffd9d5ed);
  static const outline = Color(0x61fcfcfc);
  static const lightOutline = Color(0x4d1b1f28);
  static const glass = Color(0x661b1f28);
  static const panel = Color(0xd411101a);
  static const cardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment(.24, 1),
    colors: [Color(0xff192a2b), ink, Color(0xff070707)],
    stops: [0, .33, .8],
  );

  static ThemeData theme(BuildContext context, {bool dark = true}) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: violet,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: dark ? lime : violet,
          onPrimary: dark ? ink : paper,
          primaryContainer: dark ? const Color(0xff392979) : pale,
          onPrimaryContainer: dark ? paper : ink,
          surface: dark ? const Color(0xff181625) : paper,
          onSurface: dark ? paper : ink,
          onSurfaceVariant: dark ? subtle : secondary,
          surfaceContainer: dark ? const Color(0xff242134) : mist,
          surfaceContainerHighest: dark ? const Color(0xff36304d) : mist,
          outlineVariant: dark ? outline : const Color(0xffd1cce0),
          secondary: dark ? pale : violet,
          tertiary: dark ? const Color(0xa8978aec) : const Color(0xff7660d2),
        );
    final base = ThemeData.from(colorScheme: scheme, useMaterial3: true);
    return base.copyWith(
      platform: Theme.of(context).platform,
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 4,
        thumbColor: dark ? paper : violet,
        activeTrackColor: dark ? lime : violet,
        inactiveTrackColor: dark
            ? const Color(0x80ddd9eb)
            : const Color(0xffd8d2e9),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? (dark ? lime : violet)
              : null,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0x331b1f28) : mist,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        showDragHandle: true,
        modalBackgroundColor: scheme.surface,
      ),
    );
  }
}

/// Navigator overlays are built above a page's theme. Keep practice prompts
/// on the same palette even when the global theme is set to light.
Future<T?> showPracticeDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  builder: (context) => Theme(
    data: PracticeColors.theme(context),
    child: Builder(builder: builder),
  ),
);

TextStyle practiceText(
  double size, {
  Color color = PracticeColors.paper,
  FontWeight weight = FontWeight.w500,
  double height = 1.3,
}) =>
    TextStyle(color: color, fontSize: size, fontWeight: weight, height: height);

String songTime(Duration? duration) {
  if (duration == null || duration.isNegative) return '—';
  String two(int v) => v.toString().padLeft(2, '0');
  return [
    if (duration.inHours > 0) two(duration.inHours),
    two(duration.inMinutes.remainder(60)),
    two(duration.inSeconds.remainder(60)),
  ].join(':');
}

/// A fixed boundary keeps sub-second precision. Running clocks stay compact.
String songPoint(Duration? value) {
  final time = songTime(value);
  if (value == null || value.isNegative) return time;
  final ms = value.inMilliseconds % 1000;
  if (ms == 0) return time;
  final digits = ms.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
  return '$time.$digits';
}

String songRange(Duration? start, Duration? end) =>
    '${songPoint(start)} – ${songPoint(end)}';

/// Opaque hit testing and ripple feedback, including on transparent controls.
class PracticeSurface extends StatelessWidget {
  const PracticeSurface({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.color = PracticeColors.glass,
    this.borderColor = PracticeColors.outline,
    this.radius = 24,
    this.corners,
    this.padding = EdgeInsets.zero,
    this.gradient,
    this.selected,
    super.key,
  });
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final Color color, borderColor;
  final double radius;
  final BorderRadius? corners;
  final EdgeInsetsGeometry padding;
  final Gradient? gradient;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final shape = corners ?? BorderRadius.circular(radius);
    final content = Padding(padding: padding, child: child);
    final interactive = onTap != null || onLongPress != null;
    return Semantics(
      selected: selected,
      button: interactive ? true : null,
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: borderColor == Colors.transparent
              ? BorderSide.none
              : BorderSide(color: borderColor, width: 1),
        ),
        child: Ink(
          decoration: BoxDecoration(
            // Flutter applies the paint's alpha to its gradient shader.
            color: gradient == null ? color : null,
            gradient: gradient,
            borderRadius: shape,
          ),
          child: interactive
              ? InkWell(onTap: onTap, onLongPress: onLongPress, child: content)
              : content,
        ),
      ),
    );
  }
}

class RoundAction extends StatelessWidget {
  const RoundAction(
    this.icon,
    this.label,
    this.onPressed, {
    this.dark = true,
    this.size = 44,
    this.iconSize = 23,
    this.solid = false,
    this.plain = false,
    super.key,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool dark, solid, plain;
  final double size, iconSize;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    icon: Icon(icon),
    style: IconButton.styleFrom(
      fixedSize: Size.square(size),
      minimumSize: Size.square(size),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      iconSize: iconSize,
      foregroundColor: dark ? PracticeColors.paper : PracticeColors.ink,
      backgroundColor: plain
          ? Colors.transparent
          : dark
          ? PracticeColors.glass
          : PracticeColors.paper.withValues(alpha: solid ? .83 : .36),
      side: plain || solid
          ? BorderSide.none
          : BorderSide(
              color: dark
                  ? PracticeColors.outline
                  : PracticeColors.lightOutline,
            ),
    ),
  );
}

class PracticeHeading extends StatelessWidget {
  const PracticeHeading(
    this.title, {
    this.dark = true,
    this.trailing = const [],
    this.onBack,
    this.leading = true,
    this.titleAction,
    super.key,
  });
  final String title;
  final bool dark, leading;
  final List<Widget> trailing;
  final VoidCallback? onBack, titleAction;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: practiceText(
        24,
        color: dark ? PracticeColors.paper : PracticeColors.ink,
        weight: FontWeight.w800,
      ),
    );
    return Row(
      children: [
        if (leading) ...[
          RoundAction(
            Icons.chevron_left_rounded,
            '返回',
            onBack ?? () => Navigator.of(context).maybePop(),
            dark: dark,
            iconSize: 26,
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: titleAction == null
              ? text
              : Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(onTap: titleAction, child: text),
                ),
        ),
        ...trailing.map(
          (child) =>
              Padding(padding: const EdgeInsets.only(left: 8), child: child),
        ),
      ],
    );
  }
}

/// A scrollable form with bottom-aligned actions when space permits. When
/// the keyboard opens the actions remain reachable by scrolling.
class PracticePage extends StatelessWidget {
  const PracticePage({
    required this.scene,
    required this.child,
    this.footer,
    this.dark = true,
    this.darkHeader = true,
    this.maxWidth = 548,
    this.floating,
    this.controller,
    super.key,
  });
  final PracticeScene scene;
  final Widget child;
  final Widget? footer, floating;
  final bool dark, darkHeader;
  final double maxWidth;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final system = darkHeader
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    final pad = MediaQuery.paddingOf(context);
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final top = math.max(pad.top + 12, wide ? 16.0 : 52.0);
    final bottom = math.max(pad.bottom + 12, wide ? 16.0 : 30.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: system.copyWith(statusBarColor: Colors.transparent),
      child: Theme(
        data: PracticeColors.theme(context, dark: dark),
        child: Scaffold(
          backgroundColor: dark
              ? const Color(0xff0c091b)
              : PracticeColors.paper,
          body: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Positioned.fill(
                  child: SingleChildScrollView(
                    controller: controller,
                    child: PracticeBackdrop(
                      scene,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            20 + pad.left,
                            top,
                            20 + pad.right,
                            bottom,
                          ),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: maxWidth,
                                minHeight: math.max(
                                  0,
                                  box.maxHeight - top - bottom,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  child,
                                  if (footer != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 24),
                                      child: footer,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (pad.top > 0 &&
                    (scene == PracticeScene.creation ||
                        scene == PracticeScene.plans ||
                        scene == PracticeScene.profile))
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: pad.top,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: darkHeader
                            ? const Color(0xff0e0e16)
                            : const Color(0xfffbfbfd),
                      ),
                    ),
                  ),
                ?floating,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PracticeTabs extends StatelessWidget {
  const PracticeTabs({
    required this.labels,
    required this.index,
    required this.onSelected,
    this.keys,
    this.accent = false,
    this.disabled = const {},
    this.height = 40,
    this.background = const Color(0x800c091b),
    super.key,
  });
  final List<String> labels;
  final List<Key?>? keys;
  final int index;
  final ValueChanged<int> onSelected;
  final Set<int> disabled;
  final bool accent;
  final double height;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(32),
      border: Border.all(color: PracticeColors.outline),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, label) in labels.indexed)
          Expanded(
            child: PracticeSurface(
              key: keys?[i],
              selected: i == index,
              color: i != index
                  ? Colors.transparent
                  : accent
                  ? PracticeColors.violet
                  : PracticeColors.paper,
              borderColor: Colors.transparent,
              radius: 32,
              onTap: disabled.contains(i) ? null : () => onSelected(i),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: practiceText(
                      14,
                      weight: i == index ? FontWeight.w700 : FontWeight.w500,
                      color: disabled.contains(i)
                          ? Colors.white38
                          : i == index && !accent
                          ? PracticeColors.ink
                          : PracticeColors.paper,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class PracticePill extends StatelessWidget {
  const PracticePill(
    this.label,
    this.onPressed, {
    this.color = PracticeColors.glass,
    this.foreground = PracticeColors.paper,
    this.border = PracticeColors.outline,
    this.icon,
    this.height = 40,
    this.fontSize = 14,
    this.arrow = false,
    this.padding = 12,
    this.onLongPress,
    super.key,
  });
  final String label;
  final VoidCallback? onPressed, onLongPress;
  final Color color, foreground, border;
  final IconData? icon;
  final double height, fontSize, padding;
  final bool arrow;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onPressed == null ? .52 : 1,
    child: SizedBox(
      height: height,
      child: PracticeSurface(
        color: color,
        borderColor: border,
        radius: height / 2,
        onTap: onPressed,
        onLongPress: onLongPress,
        padding: EdgeInsets.symmetric(horizontal: padding),
        child: Center(
          widthFactor: 1,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: fontSize + 4, color: foreground),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: practiceText(
                    fontSize,
                    color: foreground,
                    weight: FontWeight.w600,
                  ),
                ),
                if (arrow) ...[
                  const SizedBox(width: 6),
                  const CircleAvatar(
                    radius: 12,
                    backgroundColor: PracticeColors.lime,
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      color: PracticeColors.ink,
                      size: 18,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Decorative motif for the song file card. Actual playback/seeking uses the
/// media position and the decoded waveform in the practice player.
class SongMotif extends StatelessWidget {
  const SongMotif({
    super.key,
    this.color = PracticeColors.lime,
    this.height = 72,
  });
  final Color color;
  final double height;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      child: Row(
        children: [
          for (final value in const [
            12,
            19,
            38,
            25,
            50,
            72,
            27,
            43,
            19,
            17,
            31,
            59,
            42,
            21,
            65,
            51,
            36,
            21,
            26,
            38,
            72,
            43,
            19,
            18,
            36,
            62,
            54,
            27,
          ])
            Expanded(
              child: Center(
                child: Container(
                  height: height * value / 72,
                  width: height > 48 ? 4 : 2.6,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
