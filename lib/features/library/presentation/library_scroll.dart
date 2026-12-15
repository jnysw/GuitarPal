import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/practice_design/practice_design.dart';

/// The bright header and the violet band scroll away with their content.
/// Rows farther down the library always have a dark backdrop.
class LibraryScroll extends StatefulWidget {
  const LibraryScroll({
    required this.header,
    required this.count,
    required this.row,
    this.footer,
    this.scene = PracticeScene.library,
    this.listKey,
    this.bottomInset = 110,
    super.key,
  });
  final Widget header;
  final Widget? footer;
  final int count;
  final IndexedWidgetBuilder row;
  final PracticeScene scene;
  final Key? listKey;
  final double bottomInset;
  @override
  State<LibraryScroll> createState() => _LibraryScrollState();
}

class _LibraryScrollState extends State<LibraryScroll> {
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final side = math.max(20.0, (width - 550) / 2);
    final top = math.max(44.0, pad.top + 14);
    final artHeight = top + 814;
    return Theme(
      data: PracticeColors.theme(context),
      child: Scaffold(
        backgroundColor: const Color(0xff060606),
        body: Stack(
          children: [
            AnimatedBuilder(
              animation: _scroll,
              child: PracticeBackdrop(
                widget.scene,
                child: const SizedBox.expand(),
              ),
              builder: (context, child) => Positioned(
                top: -(_scroll.hasClients ? _scroll.offset : 0.0),
                left: 0,
                right: 0,
                height: artHeight,
                child: child!,
              ),
            ),
            CustomScrollView(
              key: widget.listKey,
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    side + pad.left,
                    top,
                    side + pad.right,
                    8,
                  ),
                  sliver: SliverToBoxAdapter(child: widget.header),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    side + pad.left,
                    0,
                    side + pad.right,
                    widget.bottomInset + pad.bottom,
                  ),
                  sliver: SliverList.separated(
                    itemCount: widget.count,
                    itemBuilder: widget.row,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                  ),
                ),
              ],
            ),
            if (widget.footer != null)
              Positioned(
                left: side + pad.left,
                right: side + pad.right,
                bottom: math.max(pad.bottom + 10, 24.0),
                child: widget.footer!,
              ),
            AnimatedBuilder(
              animation: _scroll,
              builder: (context, child) {
                final offset = _scroll.hasClients ? _scroll.offset : 0;
                return IgnorePointer(
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value:
                        (offset > 175
                                ? SystemUiOverlayStyle.light
                                : SystemUiOverlayStyle.dark)
                            .copyWith(statusBarColor: Colors.transparent),
                    child: Container(
                      height: pad.top + 1,
                      color: offset > 175
                          ? const Color(0xcc0c091b)
                          : const Color(0xdefafafc),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
