import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Light Glass is the stage palette. Practice, its overlays, and the stage
/// share navigation and audio services, but use different surface treatments.
abstract final class StageGlass {
  static const ink = Color(0xff24282b);
  static const muted = Color(0xff605e65);
  static const paper = Color(0xfff4f1ea);
  static const panel = Color(0xc5fffdf9);
  static const selected = Color(0xb3e6e1f9);
  static const lime = Color(0xffb2fa8c);
  static const violet = Color(0xff8873d4);
  static const radius = BorderRadius.all(Radius.circular(21));

  static ThemeData theme(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: violet).copyWith(
      primary: ink,
      onPrimary: Colors.white,
      primaryContainer: selected,
      onPrimaryContainer: ink,
      secondary: const Color(0xff57489a),
      secondaryContainer: const Color(0xffe8e2fa),
      onSecondaryContainer: ink,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainer: const Color(0xfffcfaf6),
      surfaceContainerHigh: const Color(0xffefebe6),
      surfaceContainerHighest: const Color(0xffe6e2ed),
      outline: const Color(0xff97929b),
      outlineVariant: const Color(0x3374707d),
    );
    final base = ThemeData.from(useMaterial3: true, colorScheme: scheme);
    const shape = RoundedRectangleBorder(borderRadius: radius);
    const min = Size(48, 48);
    final secondary = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.disabled) ? const Color(0x4dfffcf5) : panel,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? Colors.black38 : ink,
      ),
      side: const WidgetStatePropertyAll(BorderSide.none),
      minimumSize: const WidgetStatePropertyAll(min),
      shape: const WidgetStatePropertyAll(shape),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
    return base.copyWith(
      platform: Theme.of(context).platform,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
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
          color: ink,
          fontWeight: FontWeight.w700,
        ),
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) =>
            const Icon(Icons.arrow_circle_left_outlined, size: 28),
      ),
      textTheme: base.textTheme.copyWith(
        titleLarge: const TextStyle(
          fontSize: 21,
          color: ink,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: const TextStyle(
          fontSize: 17,
          color: ink,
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
          backgroundColor: ink,
          foregroundColor: Colors.white,
          minimumSize: min,
          shape: shape,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(style: secondary),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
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
        thumbColor: ink,
        activeTrackColor: violet,
        inactiveTrackColor: const Color(0xffe6e2f1),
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
      value: SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: StageGlass.paper,
        child: Stack(
          children: [
            const Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _StageLight()),
              ),
            ),
            Scaffold(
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
          ],
        ),
      ),
    ),
  );
}

class _StageLight extends CustomPainter {
  const _StageLight();
  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width,
        height = math.min(444.0, math.max(size.height * .46, 290.0));
    if (size.isEmpty) return;
    void spot(Offset center, double x, double y, Color color) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(x, y);
      const bounds = Rect.fromLTWH(-1, -1, 2, 2);
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color,
              color.withValues(alpha: .77),
              color.withValues(alpha: .26),
              color.withValues(alpha: 0),
            ],
            stops: const [0, .31, .72, 1],
          ).createShader(bounds),
      );
      canvas.restore();
    }

    spot(
      Offset(width * .93, height * .33),
      width * .84,
      height * .72,
      const Color(0xffa08af5),
    );
    spot(
      Offset(width * .06, height * .09),
      width * .64,
      height * .60,
      const Color(0xffc5f39f),
    );
  }

  @override
  bool shouldRepaint(covariant _StageLight oldDelegate) => false;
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
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
            if (footer != null)
              Padding(padding: const EdgeInsets.only(top: 18), child: footer),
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
    borderRadius: StageGlass.radius,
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
                    color: StageGlass.ink,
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
          : (heading ? StageGlass.ink : StageGlass.muted),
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
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              18 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: builder(context),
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
