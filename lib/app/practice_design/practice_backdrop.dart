import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Colour fields from the practice handoff. All coordinates are relative to
/// the painted area, so the artwork adapts without stretching any controls.
enum PracticeScene {
  plans,
  profile,
  creation,
  library,
  detail,
  shelves,
  search,
  localImport,
  linkImport,
  quickPlan,
  playing,
  tools,
  landscape,
  landscapeFollow,
  landscapeTools,
  focus,
}

class PracticeBackdrop extends StatelessWidget {
  const PracticeBackdrop(this.scene, {required this.child, super.key});

  final PracticeScene scene;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: RepaintBoundary(child: CustomPaint(painter: _Fog(scene))),
      ),
      // Landscape splits light content on the left and dark content on the
      // right. Both halves share one system icon colour.
      if (scene == PracticeScene.landscape &&
          MediaQuery.paddingOf(context).top > 0)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: MediaQuery.paddingOf(context).top,
          child: const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0x97191532),
                    Color(0x92191532),
                    Color(0x00191532),
                  ],
                  stops: [0, .31, .65],
                ),
              ),
            ),
          ),
        ),
      child,
    ],
  );
}

class _Fog extends CustomPainter {
  const _Fog(this.scene);
  final PracticeScene scene;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final area = Offset.zero & size;
    void wash(List<int> hex, List<double> stops, {Offset? start, Offset? end}) {
      canvas.drawRect(
        area,
        Paint()
          ..shader = ui.Gradient.linear(
            start ?? area.topCenter,
            end ?? area.bottomCenter,
            hex.map((v) => Color(0xff000000 | v)).toList(),
            stops,
          ),
      );
    }

    // Gradient handles in Figma describe an ellipse, not a circular glow.
    void glow(
      double x,
      double y,
      double rx,
      double ry,
      int tint,
      double alpha,
    ) {
      final c = Color(0xff000000 | tint);
      canvas.save();
      canvas.translate(x * w, y * h);
      canvas.scale(rx * w, ry * h);
      const box = Rect.fromLTWH(-1, -1, 2, 2);
      canvas.drawRect(
        box,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1,
            [
              for (final a in const [1.0, .96, .8, .5, .2, .04, .0])
                c.withValues(alpha: alpha * a),
            ],
            const [0, .14, .29, .5, .71, .875, 1],
          ),
      );
      canvas.restore();
    }

    switch (scene) {
      case PracticeScene.plans:
        wash(
          const [
            0x0c0d13,
            0x161620,
            0x282053,
            0x5a41cd,
            0x8b79ec,
            0xd6ceff,
            0xf4f1ff,
          ],
          const [0, .22, .43, .6, .73, .9, 1],
        );
        glow(.14, .61, .84, .26, 0x6941ff, .46);
        glow(.92, .86, .85, .22, 0xf1ecff, .40);
      case PracticeScene.profile:
        final height = h.clamp(650.0, 920.0);
        wash(
          const [
            0x101018,
            0x211840,
            0x5237c7,
            0x8975ec,
            0xded7ff,
            0xf6f5fc,
            0xfdfdfd,
          ],
          const [0, .12, .23, .31, .41, .55, .86],
          end: Offset(w / 2, height),
        );
        glow(.04, .36 * height / h, .75, .18 * height / h, 0xfafaff, .72);
      case PracticeScene.creation:
        final height = h.clamp(700.0, 920.0);
        wash(
          const [
            0xfcfcfc,
            0xf5f3fe,
            0xdcd5ff,
            0x806aec,
            0x533bcb,
            0x26155d,
            0x141121,
            0x08080b,
          ],
          const [0, .12, .19, .29, .37, .51, .61, .82],
          end: Offset(w / 2, height),
        );
        glow(.9, .76 * height / h, .9, .29 * height / h, 0xca814a, .19);
      case PracticeScene.library:
      case PracticeScene.detail:
      case PracticeScene.shelves:
        // Anchor the bright area to the header even for a very long library.
        final height = h.clamp(650.0, 900.0);
        wash(
          const [
            0xfcfcfc,
            0xfafafc,
            0xf1eff8,
            0xc7bff3,
            0x8c7cea,
            0x6350d5,
            0x523bcc,
            0x523bcc,
            0x422dad,
            0x26147c,
            0x170f38,
            0x0c091b,
            0x08070a,
            0x060606,
          ],
          const [
            0,
            .03,
            .18,
            .25,
            .31,
            .37,
            .4,
            .5,
            .535,
            .57,
            .61,
            .68,
            .8,
            1,
          ],
          end: Offset(w / 2, height),
        );
        final arc = Rect.fromLTWH(0, .40 * height, w, .415 * height);
        canvas.save();
        canvas.clipRect(arc);
        canvas.translate(w * 1.097, -.721 * height);
        canvas.scale(w * 3.085, height * 1.488);
        canvas.drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1,
              const [
                Color(0xff523bcc),
                Color(0xff523bcc),
                Color(0xff513ac9),
                Color(0xff4b34bc),
                Color(0xff3b26a2),
                Color(0xff26147c),
                Color(0xff211452),
                Color(0xff170f38),
                Color(0xff100d20),
                Color(0xff0a0811),
                Color(0xff08070a),
              ],
              const [0, .745, .77, .797, .82, .846, .869, .892, .917, .944, 1],
            ),
        );
        canvas.restore();
        if (scene == PracticeScene.library) {
          glow(.68, .76, .48, .21, 0x93ff87, .06);
          glow(.16, .756, .5, .23, 0xffb394, .12);
          glow(.35, .82, .42, .22, 0xac81ff, .11);
        }
      case PracticeScene.search:
      case PracticeScene.localImport:
      case PracticeScene.quickPlan:
        final local = scene == PracticeScene.localImport;
        final plan = scene == PracticeScene.quickPlan;
        final end = (local ? 390.0 : (plan ? 310.0 : 330.0)).clamp(
          240.0,
          h.clamp(240.0, 500.0),
        );
        wash(
          const [
            0x101117,
            0x15151d,
            0x211d38,
            0x332875,
            0x4934aa,
            0x523bcc,
            0x6651d3,
            0x8c7cea,
            0xb6adef,
            0xdcd8f7,
            0xf1eff8,
            0xfafafc,
            0xfcfcfc,
          ],
          const [0, .09, .17, .26, .35, .43, .50, .57, .65, .73, .84, .96, 1],
          end: Offset(w * .535, end),
        );
        glow(.9, end / h * .52, .7, end / h * .59, 0x523bcc, .78);
        glow(.08, .03, .81, end / h * .45, 0x101117, .68);
        glow(.12, end / h * .88, .75, end / h * .43, 0xfcfcfc, .93);
      case PracticeScene.linkImport:
        wash(
          const [
            0x101117,
            0x171720,
            0x241e46,
            0x4934aa,
            0x523bcc,
            0xaaa0e0,
            0xe4e1ee,
            0xf7f7f8,
          ],
          const [0, .2, .4, .55, .67, .8, .92, 1],
          start: Offset(.554 * w, 0),
          end: Offset(.446 * w, h),
        );
        glow(.08, .77, 1.16, .32, 0x8d7de8, .66);
      case PracticeScene.playing:
        wash(
          const [0x40309d, 0x523bcc, 0x422dad, 0x26147c, 0x170f38, 0x08070a],
          const [0, .2, .38, .58, .75, 1],
        );
        glow(.93, -.12, 1.03, .68, 0x8c7cea, .37);
      case PracticeScene.tools:
        wash(
          const [
            0x121116,
            0x151219,
            0x24154a,
            0x382591,
            0x523bcc,
            0x9d8ee2,
            0xf1eff8,
          ],
          const [0, .27, .42, .59, .72, .84, 1],
        );
        glow(-.02, .42, .8, .365, 0x523bcc, .72);
        glow(.65, .34, .8, .39, 0x111017, .84);
        glow(.32, .64, .62, .35, 0x11101a, .55);
        glow(.88, 1, .63, .38, 0xfafafc, .92);
      case PracticeScene.landscape:
        wash(
          const [
            0x181823,
            0x221e43,
            0x382d83,
            0x4937ad,
            0x5742c7,
            0x7764d6,
            0xaaa1e9,
            0xd5d1f4,
            0xefedf9,
            0xfafafc,
            0xfcfcfc,
          ],
          const [0, .05, .12, .17, .23, .29, .36, .44, .53, .66, 1],
          start: Offset(.702 * w, .103 * h),
          end: Offset(.298 * w, .897 * h),
        );
        glow(.95, .5, .55, .55, 0x7561dc, .63);
        glow(1.03, .05, .61, .55, 0x101117, .77);
        glow(.94, 1, .41, .76, 0x5039c7, .88);
        glow(.16, .26, .41, .76, 0xfcfcfc, .99);
        glow(.14, .5, .59, .57, 0xfcfcfc, .92);
        glow(.6, .5, .39, .43, 0xfcfcfc, .82);
      case PracticeScene.landscapeFollow:
        wash(const [0x422dad, 0x170f38, 0x0c091b], const [0, .46, 1]);
      case PracticeScene.landscapeTools:
        wash(const [0x1b1f28, 0x170f38, 0x0c091b], const [0, .63, 1]);
      case PracticeScene.focus:
        wash(
          const [0x523bcc, 0x422dad, 0x170f38, 0x0c091b],
          const [0, .32, .65, 1],
        );
    }
  }

  @override
  bool shouldRepaint(_Fog oldDelegate) => oldDelegate.scene != scene;
}
