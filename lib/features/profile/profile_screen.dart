import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation/practice_dock.dart';
import '../../app/practice_design/studio.dart';
import 'account_profile_editor.dart';
import 'account_providers.dart';
import 'data/device_profile.dart';
import 'domain/account_session.dart';
import 'practice_insights_providers.dart';
import 'profile_support.dart';
import 'widgets/account_avatar.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const showAlgorithmService = kDebugMode;
    final session = ref.watch(accountSessionProvider).asData?.value;
    final authAvailable = ref
        .watch(authRepositoryProvider)
        .availableMethods
        .isNotEmpty;
    final online = session?.isSignedIn == true;
    final id = online && ref.watch(accountProfileRepositoryProvider) != null
        ? session!.userId
        : null;
    final account = id == null
        ? null
        : ref.watch(accountProfileProvider(id)).asData?.value;
    final local = online
        ? null
        : ref.watch(deviceProfileProvider).asData?.value;
    final insights = ref.watch(practiceInsightsProvider);
    final stats = insights.asData?.value;
    final name = online
        ? session!.displayName ?? account?.handle ?? '我的账号'
        : local?.nickname ?? const DeviceProfile().nickname;
    final status = session?.status == AccountSessionStatus.authenticating
        ? '正在登录'
        : online
        ? account?.handle == null
              ? '已登录'
              : '@${account!.handle}'
        : authAvailable
        ? '登录或注册'
        : '本地练习空间';

    void accountPage() => context.push('/profile/account');
    void edit() {
      if (id != null) {
        openAccountProfileEditor(context, ref, id);
      } else if (online) {
        accountPage();
      } else {
        context.push('/profile/edit');
      }
    }

    final minutes = stats?.totalActiveDuration.inMinutes ?? 0;
    // Local encouragement, derived from real practice time. No artificial
    // points or account data are sent to the server.
    int level = 1, goal = 100;
    while (minutes >= goal) {
      level++;
      goal *= 2;
    }
    return StudioRoot(
      path: '/profile',
      light: true,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '个人中心',
            leading: false,
            titleAction: () => showMainDestinations(context, '/profile'),
            trailing: [
              RoundAction(
                Icons.person_outline_rounded,
                '账号与同步',
                accountPage,
                key: const Key('profile_account_header_button'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              GestureDetector(
                onTap: edit,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    shape: BoxShape.circle,
                    border: Border.all(color: Studio.edge),
                  ),
                  child: AccountAvatar(
                    radius: 32,
                    path: account?.avatarPath,
                    preview: local?.avatar,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: practiceText(20, weight: FontWeight.w800),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      stats == null
                          ? '我的练习空间'
                          : '已陪伴 ${stats.activeDayCount} 天',
                      style: practiceText(13, color: const Color(0xffeeebff)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PracticePill(
                '编辑',
                edit,
                icon: Icons.edit_outlined,
                key: const Key('profile_edit'),
                color: PracticeColors.paper,
                foreground: PracticeColors.ink,
                padding: 12,
                height: 40,
              ),
            ],
          ),
          const SizedBox(height: 14),
          StudioCard(
            color: const Color(0x63201853),
            radius: 17,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            onTap: () => context.push('/profile/insights'),
            key: const Key('profile_insights_entry'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 6,
                  spacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Lv.$level',
                          style: practiceText(
                            16,
                            color: Studio.lime,
                            weight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(child: Text('训练反馈', style: practiceText(13))),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            stats == null ? '—' : '$minutes / $goal 分钟',
                            style: practiceText(13),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white,
                          size: 17,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                LinearProgressIndicator(
                  value: minutes / goal,
                  minHeight: 6,
                  backgroundColor: Colors.white24,
                  color: Studio.lime,
                  borderRadius: BorderRadius.circular(9),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Group('练习偏好', [
            _Destination(
              Icons.notifications_none_rounded,
              '提醒设置',
              () => context.push('/plans/reminders'),
              key: const Key('profile_reminders_entry'),
            ),
            _Destination(
              Icons.tune_rounded,
              '应用设置',
              () => context.push('/profile/settings'),
            ),
          ]),
          _Group('认识 MelPal', [
            _Destination(
              Icons.auto_awesome_outlined,
              '功能介绍',
              () => context.push('/profile/guide'),
            ),
            _Destination(
              Icons.history_rounded,
              '更新日志',
              () => context.push('/profile/changes'),
            ),
          ]),
          _Group('帮助与支持', [
            _Destination(
              Icons.feedback_outlined,
              '问题反馈',
              () => context.push('/profile/feedback'),
            ),
            _Destination(
              Icons.ios_share_rounded,
              '分享给好友',
              () => shareApp(context, ref),
            ),
            if (ratingUrl != null)
              _Destination(
                Icons.star_outline_rounded,
                '为 MelPal 评分',
                () => openRating(context),
              ),
          ]),
          _Group('数据与隐私', [
            _Destination(
              Icons.manage_accounts_outlined,
              '账号与同步',
              accountPage,
              summary: status,
              key: const Key('profile_account_entry'),
            ),
            _Destination(
              Icons.shield_outlined,
              '本地数据与隐私',
              () => context.push('/profile/privacy'),
            ),
            if (showAlgorithmService)
              _Destination(
                Icons.graphic_eq_rounded,
                '算法服务',
                () => context.push('/profile/algorithm'),
                summary: '内测',
                key: const Key('profile_algorithm_access'),
              ),
          ]),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.label, this.items);
  final String label;
  final List<Widget> items;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: StudioCard(
      light: true,
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
            child: Text(
              label,
              style: practiceText(
                14,
                color: Studio.muted,
                weight: FontWeight.w600,
              ),
            ),
          ),
          for (final (i, item) in items.indexed) ...[
            if (i > 0)
              const Divider(
                height: 1,
                indent: 46,
                endIndent: 12,
                color: Studio.lightEdge,
              ),
            item,
          ],
        ],
      ),
    ),
  );
}

class _Destination extends StatelessWidget {
  const _Destination(
    this.icon,
    this.title,
    this.tap, {
    this.summary,
    super.key,
  });
  final IconData icon;
  final String title;
  final String? summary;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(13),
    onTap: tap,
    splashColor: const Color(0x1c7054ca),
    highlightColor: const Color(0x18aa91ff),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: PracticeColors.ink, size: 21),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: practiceText(
                16,
                color: PracticeColors.ink,
                weight: FontWeight.w600,
              ),
            ),
          ),
          if (summary != null)
            Flexible(
              child: Text(
                summary!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: practiceText(13, color: Studio.muted),
              ),
            ),
          const SizedBox(width: 5),
          const Icon(
            Icons.chevron_right_rounded,
            color: Studio.muted,
            size: 21,
          ),
        ],
      ),
    ),
  );
}
