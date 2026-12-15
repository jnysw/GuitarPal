import 'package:flutter/material.dart';

import 'practice_design.dart';

/// Floating practice panel with its own safe margin and keyboard scroll area.
Future<T?> showPracticeSheet<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder builder,
  double maxWidth = 440,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  backgroundColor: Colors.transparent,
  elevation: 0,
  builder: (sheet) => Theme(
    data: PracticeColors.theme(sheet),
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SingleChildScrollView(
            child: PracticeSurface(
              radius: 30,
              borderColor: const Color(0x998d82c4),
              gradient: const RadialGradient(
                center: Alignment(1, -1),
                radius: 1.21,
                colors: [
                  Color(0xff33295d),
                  Color(0xff1e1a30),
                  Color(0xff111016),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: const Color(0xffe8e3ff),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: practiceText(20, weight: FontWeight.w700),
                        ),
                      ),
                      RoundAction(
                        Icons.close_rounded,
                        '关闭$title',
                        () => Navigator.pop(sheet),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Builder(builder: builder),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);
