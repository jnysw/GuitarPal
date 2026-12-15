import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../navigation/practice_dock.dart';
import 'practice_design.dart';

export 'practice_design.dart';

/// Shared components for the dark plan and stage boards and the white profile.
abstract final class Studio {
  static const panel = Color(0xdc191923);
  static const edge = Color(0x43ffffff);
  static const quiet = Color(0xffd2cfe0);
  static const primary = Color(0xff252530);
  static const accent = Color(0xff7255ed);
  static const danger = Color(0xffffaaa9);
  static const lime = Color(0xffacff84);
  static const light = Color(0xdcffffff);
  static const muted = Color(0xff68657b);
  static const lightEdge = Color(0x18292745);
}

class StudioCard extends StatelessWidget {
  const StudioCard({
    required this.child,
    this.light = false,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.onTap,
    this.radius,
    super.key,
  });
  final Widget child;
  final bool light;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double? radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius ?? (light ? 16 : 20)),
      boxShadow: [
        BoxShadow(
          color: light ? const Color(0x0f413667) : const Color(0x20130d31),
          blurRadius: 17,
          offset: const Offset(0, 5),
        ),
      ],
    ),
    child: PracticeSurface(
      padding: padding,
      onTap: onTap,
      radius: radius ?? (light ? 16 : 20),
      borderColor: light ? Studio.lightEdge : Studio.edge,
      color: color ?? (light ? Studio.light : Studio.panel),
      child: child,
    ),
  );
}

class StudioAction extends StatelessWidget {
  const StudioAction(
    this.title,
    this.onPressed, {
    this.arrow = true,
    this.secondary = false,
    this.danger = false,
    this.icon,
    this.height = 50,
    super.key,
  });
  final String title;
  final VoidCallback? onPressed;
  final bool arrow, secondary, danger;
  final double height;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => PracticePill(
    title,
    onPressed,
    color: danger
        ? const Color(0xff96383e)
        : secondary
        ? PracticeColors.paper
        : Studio.primary,
    border: secondary ? Studio.lightEdge : Studio.edge,
    foreground: secondary ? PracticeColors.ink : PracticeColors.paper,
    height: height,
    fontSize: 16,
    icon: icon,
    arrow: arrow && !secondary && !danger,
  );
}

class StudioTitle extends StatelessWidget {
  const StudioTitle(this.title, {this.subtitle, this.light = false, super.key});
  final String title;
  final String? subtitle;
  final bool light;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: practiceText(
          17,
          weight: FontWeight.w700,
          color: light ? PracticeColors.ink : PracticeColors.paper,
        ),
      ),
      if (subtitle != null)
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            subtitle!,
            style: practiceText(
              13,
              color: light ? Studio.muted : Studio.quiet,
              height: 1.45,
            ),
          ),
        ),
    ],
  );
}

class StudioField extends StatelessWidget {
  const StudioField({
    required this.controller,
    required this.hint,
    this.light = false,
    this.enabled = true,
    this.onChanged,
    this.error,
    this.maxLength,
    this.lines = 1,
    this.autofocus = false,
    this.type,
    this.fieldKey,
    this.onSubmitted,
    super.key,
  });
  final TextEditingController controller;
  final String hint;
  final String? error;
  final bool light, enabled, autofocus;
  final ValueChanged<String>? onChanged, onSubmitted;
  final int? maxLength;
  final int lines;
  final TextInputType? type;
  final Key? fieldKey;
  @override
  Widget build(BuildContext context) {
    final color = light ? PracticeColors.ink : PracticeColors.paper;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: light ? Studio.lightEdge : Studio.edge),
    );
    return TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      autofocus: autofocus,
      onChanged: onChanged,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 2,
      maxLength: maxLength,
      keyboardType: type,
      onSubmitted: onSubmitted,
      style: practiceText(15, color: color, height: 1.45),
      cursorColor: light ? PracticeColors.violet : Studio.lime,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: practiceText(
          14,
          color: light ? Studio.muted : const Color(0xffaaa8bd),
        ),
        fillColor: light ? const Color(0xfff6f5fb) : const Color(0x62080711),
        counterStyle: practiceText(
          12,
          color: light ? Studio.muted : Studio.quiet,
        ),
        errorText: error,
        errorMaxLines: 4,
        errorStyle: practiceText(
          13,
          color: light ? const Color(0xffb42032) : Studio.danger,
        ),
        filled: true,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(
            color: light ? Studio.accent : PracticeColors.pale,
            width: 1.5,
          ),
        ),
        errorBorder: border.copyWith(
          borderSide: const BorderSide(color: Studio.danger),
        ),
        focusedErrorBorder: border.copyWith(
          borderSide: const BorderSide(color: Studio.danger),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 14,
        ),
      ),
    );
  }
}

/// Primary pages scroll independently underneath the dock. Keep the status
/// bar and last item clear, also when a keyboard or a display cutout is present.
class StudioRoot extends StatelessWidget {
  const StudioRoot({
    required this.path,
    required this.header,
    this.light = false,
    this.itemCount = 0,
    this.itemBuilder,
    this.controller,
    this.onRefresh,
    super.key,
  });
  final String path;
  final Widget header;
  final bool light;
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;
  final ScrollController? controller;
  final RefreshCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final top = math.max(pad.top + 12, size.height > 550 ? 48.0 : 12.0);
    final bottom = math.max(30.0, pad.bottom + 8);
    final width = math.max(0.0, size.width - pad.horizontal);
    final side = math.max(20.0, (width - 560) / 2);
    final dock = MediaQuery.viewInsetsOf(context).bottom == 0;
    final insets = EdgeInsets.only(
      left: pad.left + side,
      right: pad.right + side,
    );
    final content = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: insets.copyWith(top: top - pad.top),
          sliver: SliverToBoxAdapter(child: header),
        ),
        if (itemBuilder != null)
          SliverPadding(
            padding: insets,
            sliver: SliverList.separated(
              itemCount: itemCount,
              itemBuilder: itemBuilder!,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: dock ? bottom + 86 : 20)),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Theme(
        data: PracticeColors.theme(context, dark: !light),
        child: Scaffold(
          backgroundColor: const Color(0xff0c0d13),
          body: PracticeBackdrop(
            light ? PracticeScene.profile : PracticeScene.plans,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: pad.top),
                  child: onRefresh == null
                      ? content
                      : RefreshIndicator(onRefresh: onRefresh!, child: content),
                ),
                if (dock)
                  Positioned(
                    left: side + pad.left,
                    right: side + pad.right,
                    bottom: bottom,
                    child: PracticeDock(current: path),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<T?> studioSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  bool light = false,
  bool root = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: root,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: light ? const Color(0xfff9f8fc) : const Color(0xff211f30),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheet) => Theme(
      data: PracticeColors.theme(context, dark: !light),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            20 + MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  height: 4,
                  width: 36,
                  decoration: BoxDecoration(
                    color: light ? Studio.lightEdge : Studio.edge,
                    borderRadius: BorderRadius.circular(50),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: practiceText(
                  20,
                  weight: FontWeight.w700,
                  color: light ? PracticeColors.ink : PracticeColors.paper,
                ),
              ),
              const SizedBox(height: 16),
              Builder(builder: builder),
            ],
          ),
        ),
      ),
    ),
  );
}
