import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/practice_design/studio.dart';

/// K04 shares the plan's violet backdrop, controls and focus colours.
/// Opaque surfaces keep player controls legible over the floor lights.
abstract final class StageGlass {
  static const ink = PracticeColors.ink;
  static const foreground = PracticeColors.paper;
  static const muted = Studio.quiet;
  static const paper = Color(0xff171622);
  static const panel = Studio.panel;
  static const selected = PracticeColors.violet;
  static const lime = Studio.lime;
  static const violet = Color(0xffa595ff);
  static const radius = BorderRadius.all(Radius.circular(20));

  static ThemeData theme(BuildContext context) {
    final base = PracticeColors.theme(context);
    const edge = BorderSide(color: Studio.edge);
    const shape = RoundedRectangleBorder(borderRadius: radius, side: edge);
    const min = Size(48, 48);
    final secondary = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.disabled) ? const Color(0x9c34303d) : panel,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? Colors.white54 : foreground,
      ),
      side: const WidgetStatePropertyAll(edge),
      minimumSize: const WidgetStatePropertyAll(min),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
    return base.copyWith(
      platform: Theme.of(context).platform,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: foreground,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 6,
        toolbarHeight: 62,
        titleTextStyle: TextStyle(
          fontSize: 22,
          height: 1.2,
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) =>
            const Icon(Icons.arrow_circle_left_outlined, size: 28),
      ),
      textTheme: base.textTheme.copyWith(
        titleLarge: const TextStyle(
          fontSize: 21,
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: const TextStyle(
          fontSize: 17,
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
        bodySmall: const TextStyle(fontSize: 13, color: muted, height: 1.4),
      ),
      cardTheme: const CardThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: Studio.primary,
          disabledBackgroundColor: const Color(0xd8454254),
          foregroundColor: foreground,
          disabledForegroundColor: const Color(0xffb4afc1),
          iconColor: lime,
          side: edge,
          minimumSize: min,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(style: secondary),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: foreground,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: panel,
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 4,
        thumbColor: foreground,
        activeTrackColor: lime,
        inactiveTrackColor: const Color(0x52d7cfff),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) &&
                  !s.contains(WidgetState.disabled)
              ? lime
              : null,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : null,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: paper,
        modalBackgroundColor: paper,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: paper, shape: shape),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: shape,
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: Colors.white),
      ),
    );
  }
}

class GlassPage extends StatelessWidget {
  const GlassPage({required this.body, this.appBar, super.key});
  final PreferredSizeWidget? appBar;
  final Widget body;

  @override
  Widget build(BuildContext context) => Theme(
    data: StageGlass.theme(context),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PracticeBackdrop(
        PracticeScene.plans,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: appBar,
          body: SafeArea(
            top: appBar == null,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SizedBox.expand(child: body),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Keeps the primary action near the bottom on taller devices without
/// covering fields when the keyboard is open or text size is increased.
class GlassScroll extends StatelessWidget {
  const GlassScroll({
    required this.children,
    this.footer,
    this.controller,
    super.key,
  });
  final List<Widget> children;
  final Widget? footer;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      controller: controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 26)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: TextButtonTheme(
                  data: TextButtonThemeData(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 46),
                      backgroundColor: const Color(0xe8f9f8ff),
                      foregroundColor: StageGlass.ink,
                      disabledForegroundColor: Studio.muted,
                      shape: const StadiumBorder(),
                    ),
                  ),
                  child: footer!,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    required this.child,
    this.selected = false,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    super.key,
  });
  final Widget child;
  final bool selected;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: selected ? StageGlass.selected : StageGlass.panel,
    shape: RoundedRectangleBorder(
      borderRadius: StageGlass.radius,
      side: BorderSide(color: selected ? StageGlass.violet : Studio.edge),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class GlassRow extends StatelessWidget {
  const GlassRow(
    this.title, {
    this.detail,
    this.onTap,
    this.trailing,
    this.selected = false,
    this.large = false,
    super.key,
  });
  final String title;
  final String? detail;
  final bool selected, large;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected ? true : null,
    button: onTap != null ? true : null,
    child: GlassPanel(
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: large ? 20 : 16,
                    color: StageGlass.foreground,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (detail != null) ...[
                  const SizedBox(height: 5),
                  Text(detail!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (trailing != null || onTap != null) ...[
            const SizedBox(width: 12),
            trailing ??
                Icon(
                  selected
                      ? Icons.check_rounded
                      : Icons.arrow_circle_right_outlined,
                  size: 23,
                ),
          ],
        ],
      ),
    ),
  );
}

/// Also legible on the lavender end of the backdrop as a long list scrolls.
class GlassHint extends StatelessWidget {
  const GlassHint(
    this.text, {
    this.center = false,
    this.error = false,
    super.key,
  });
  final String text;
  final bool center, error;

  @override
  Widget build(BuildContext context) => GlassPanel(
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
    child: GlassCopy(text, center: center, error: error),
  );
}

class GlassCopy extends StatelessWidget {
  const GlassCopy(
    this.text, {
    super.key,
    this.heading = false,
    this.error = false,
    this.center = false,
  });
  final String text;
  final bool heading, error, center;
  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: center ? TextAlign.center : null,
    style: TextStyle(
      fontSize: heading ? 17 : 13,
      height: 1.42,
      fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
      color: error
          ? Theme.of(context).colorScheme.error
          : (heading ? StageGlass.foreground : StageGlass.muted),
    ),
  );
}

Future<T?> showGlassSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: StageGlass.paper,
      builder: (context) => Theme(
        data: StageGlass.theme(context),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                18 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    );

class GlassLevel extends StatelessWidget {
  const GlassLevel(
    this.name, {
    super.key,
    required this.sliderKey,
    required this.value,
    required this.onChanged,
  });
  final String name;
  final Key sliderKey;
  final double value;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: GlassCopy(name, heading: true)),
          GlassCopy('${(value * 100).round()}%'),
        ],
      ),
      const SizedBox(height: 12),
      Semantics(
        label: name,
        child: Slider(key: sliderKey, value: value, onChanged: onChanged),
      ),
      const SizedBox(height: 6),
    ],
  );
}
