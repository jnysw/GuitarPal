import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../practice_design/practice_design.dart';

void showMainDestinations(BuildContext context, String current) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: const Color(0xff211f30),
    builder: (sheet) => Theme(
      data: PracticeColors.theme(context),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          children: [
            for (final (path, title, icon, key) in [
              ('/library', '练习库', Icons.queue_music_rounded, 'library'),
              ('/today', '今日练习', Icons.today_outlined, 'today'),
              ('/plans', '练习计划', Icons.event_note_outlined, 'plans'),
              ('/profile', '个人中心', Icons.person_outline_rounded, 'profile'),
            ])
              if (path != current)
                ListTile(
                  key: ValueKey('menu_$key'),
                  leading: Icon(icon),
                  title: Text(title),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(sheet);
                    context.go(path);
                  },
                ),
          ],
        ),
      ),
    ),
  );
}

class PracticeDock extends StatelessWidget {
  const PracticeDock({required this.current, super.key});
  final String current;

  @override
  Widget build(BuildContext context) {
    Widget destination(String label, String path, IconData icon) {
      final selected = current == path;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            key: ValueKey('navigation_${path.substring(1)}'),
            onTap: () => selected
                ? showMainDestinations(context, current)
                : context.go(path),
            borderRadius: BorderRadius.circular(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 32,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (selected)
                        DecoratedBox(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x92724bff),
                                blurRadius: 12,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: const SizedBox.square(dimension: 24),
                        ),
                      Transform.translate(
                        offset: const Offset(-2, 2),
                        child: Icon(
                          icon,
                          size: 29,
                          color: selected
                              ? const Color(0xff6045c6)
                              : const Color(0xff6a687a),
                        ),
                      ),
                      ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (area) => LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white,
                            selected
                                ? const Color(0xffb39aff)
                                : const Color(0xffcccbd8),
                          ],
                        ).createShader(area),
                        child: Icon(icon, size: 29),
                      ),
                    ],
                  ),
                ),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.35,
                  child: Text(
                    label,
                    style: practiceText(
                      12,
                      weight: FontWeight.w700,
                      color: selected ? PracticeColors.lime : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: Container(
        key: const Key('primary_navigation_bar'),
        constraints: const BoxConstraints(maxWidth: 324),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(34),
          boxShadow: const [
            BoxShadow(
              color: Color(0x3a171326),
              blurRadius: 22,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: PracticeSurface(
              radius: 34,
              borderColor: const Color(0x71ffffff),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xe04a495b),
                  Color(0xd62b2a39),
                  Color(0xe222212d),
                ],
                stops: [0, .22, 1],
              ),
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    destination(
                      '计划',
                      '/plans',
                      Icons.library_add_check_rounded,
                    ),
                    SizedBox.square(
                      dimension: 56,
                      child: IconButton(
                        key: const Key('navigation_create'),
                        tooltip: '新建练习',
                        style: ButtonStyle(
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.pressed)
                                ? PracticeColors.violet
                                : PracticeColors.paper,
                          ),
                          foregroundColor: const WidgetStatePropertyAll(
                            Color(0xff76e963),
                          ),
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.zero,
                          ),
                          side: const WidgetStatePropertyAll(
                            BorderSide(color: Color(0xaaffffff), width: 2),
                          ),
                        ),
                        onPressed: () => context.push('/create'),
                        icon: const Icon(
                          Icons.add_rounded,
                          size: 39,
                          shadows: [
                            Shadow(
                              color: Color(0x40000000),
                              blurRadius: 1,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                    destination('练习', '/library', Icons.queue_music_rounded),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
