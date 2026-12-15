import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/studio.dart';
import '../../domain/practice_source/practice_source.dart';
import '../library/data/song_collections.dart';
import '../library/presentation/song_collection_picker.dart';

/// Remove the committed draft from the back stack. Cancelling the plan
/// leaves the newly imported song accessible, without importing a second time.
void showImportedPractice(
  BuildContext context,
  PracticeSource source, {
  required bool plan,
  bool start = false,
}) {
  final detail = '/library/source/${Uri.encodeComponent(source.id)}';
  final router = GoRouter.of(context);
  if (plan) {
    final destination = Uri(
      path: '/plans/new',
      queryParameters: {'sourceId': source.id, 'from': 'import'},
    ).toString();
    router.go(detail);
    router.push(destination);
    return;
  }
  router.go(start ? '$detail/practice' : detail);
}

void closeImport(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/library');
  }
}

class ImportRecord extends StatelessWidget {
  const ImportRecord({this.size = 84, super.key});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x55322561),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
        gradient: SweepGradient(
          colors: [
            Color(0xff181922),
            Color(0xff575966),
            Color(0xff070716),
            Color(0xff22212f),
            Color(0xff565666),
            Color(0xff101015),
            Color(0xff181922),
          ],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final scale in [.94, .83, .77, .69, .58])
            Container(
              width: size * scale,
              height: size * scale,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white12, width: .8),
              ),
            ),
          Icon(Icons.music_note_rounded, color: Colors.white, size: size * .5),
          for (final i in [0, 1])
            Positioned(
              right: size * (.08 + .04 * i),
              top: size * (.16 + .08 * i),
              child: Transform.rotate(
                angle: -.78,
                child: Container(
                  width: size * (.32 - .06 * i),
                  height: 2.8,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class ImportOption extends StatelessWidget {
  const ImportOption(this.label, this.icon, this.tap, {super.key});
  final String label;
  final IconData icon;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => PracticeSurface(
    radius: 18,
    color: const Color(0xb81e1d29),
    borderColor: Studio.edge,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    onTap: tap,
    child: Row(
      children: [
        Icon(icon, size: 23, color: PracticeColors.paper),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: practiceText(15, weight: FontWeight.w600)),
        ),
        const Icon(Icons.chevron_right_rounded, color: Studio.quiet, size: 22),
      ],
    ),
  );
}

class ImportConfirmation extends StatelessWidget {
  const ImportConfirmation({
    required this.cancel,
    required this.onSave,
    required this.onPlan,
    required this.onFolder,
    required this.artwork,
    required this.name,
    required this.subtitle,
    required this.info,
    required this.folder,
    required this.busy,
    required this.returnToPlan,
    required this.primaryKey,
    required this.secondaryKey,
    required this.startKey,
    this.message,
    this.onStart,
    this.error,
    this.copy = false,
    this.action,
    this.startLabel = '保存并开始练习',
    super.key,
  });
  final VoidCallback cancel, onSave, onPlan;
  final VoidCallback? onStart;
  final Widget artwork, name, info;
  final Widget? action;
  final String subtitle, startLabel;
  final String? error, message;
  final SongFolder? folder;
  final ValueChanged<SongFolder?> onFolder;
  final bool busy, returnToPlan, copy;
  final Key primaryKey, secondaryKey, startKey;

  @override
  Widget build(BuildContext context) {
    final planKey = returnToPlan ? secondaryKey : primaryKey;
    return PracticePage(
      scene: PracticeScene.creation,
      darkHeader: false,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 2,
                child: StudioAction(
                  '取消',
                  busy ? null : cancel,
                  secondary: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: StudioAction(
                  busy
                      ? '保存中…'
                      : copy
                      ? '另存并加入计划'
                      : '保存并加入计划',
                  busy ? null : onPlan,
                  key: planKey,
                ),
              ),
            ],
          ),
          if (!returnToPlan) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: PracticePill(
                    copy ? '另存到练习库' : '仅保存到练习库',
                    busy ? null : onSave,
                    height: 44,
                    key: secondaryKey,
                  ),
                ),
                if (onStart != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: PracticePill(
                      startLabel,
                      busy ? null : onStart,
                      height: 44,
                      key: startKey,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '确认练习',
            dark: false,
            onBack: busy ? () {} : cancel,
            trailing: [
              RoundAction(
                Icons.close_rounded,
                '关闭',
                busy ? null : cancel,
                dark: false,
              ),
            ],
          ),
          const SizedBox(height: 20),
          StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: SizedBox.square(dimension: 84, child: artwork),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subtitle,
                            style: practiceText(
                              15,
                              weight: FontWeight.w700,
                              height: 1.5,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          ?action,
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const StudioTitle('练习名称'),
                const SizedBox(height: 10),
                name,
                const SizedBox(height: 12),
                info,
              ],
            ),
          ),
          const SizedBox(height: 12),
          StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const StudioTitle('保存到'),
                const SizedBox(height: 10),
                SongDestinationField(
                  value: folder,
                  onChanged: busy ? null : onFolder,
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      message!,
                      style: practiceText(
                        13,
                        color: Studio.quiet,
                        height: 1.45,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: StudioCard(
                child: Text(
                  error!,
                  style: practiceText(14, color: Studio.danger),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
