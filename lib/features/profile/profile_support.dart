import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/practice_design/companion.dart';
import '../../app/practice_design/studio.dart';
import '../../core/platform/text_share_gateway.dart';
import '../plans/practice_reminder_providers.dart';
import '../recordings/practice_recording_providers.dart';

Uri? _configured(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

final ratingUrl = _configured(
  const String.fromEnvironment('MELPAL_RATING_URL'),
);
final _shareUrl = _configured(const String.fromEnvironment('MELPAL_SHARE_URL'));

void _message(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> openRating(BuildContext context) async {
  try {
    if (ratingUrl != null &&
        await launchUrl(ratingUrl!, mode: LaunchMode.externalApplication)) {
      return;
    }
  } on Object {
    /* Give a useful message if the store app is missing. */
  }
  if (context.mounted) _message(context, '暂时无法打开评分页面');
}

Future<void> shareApp(BuildContext context, WidgetRef ref) {
  final link = _shareUrl;
  return _share(
    context,
    ref,
    title: '分享给好友',
    text: [
      '我在用 MelPal 练琴。把喜欢的歌拆成小段，慢放、循环、录下来听听自己的进步。',
      if (link != null) link.toString(),
    ].join('\n'),
  );
}

Future<void> _share(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String text,
}) async {
  final choice = await studioSheet<String>(
    context,
    title: title,
    builder: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioCard(
          child: SelectableText(text, style: practiceText(15, height: 1.55)),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: PracticePill(
                '复制',
                () => Navigator.pop(sheet, 'copy'),
                key: const Key('profile_copy'),
                icon: Icons.copy_rounded,
                height: 48,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PracticePill(
                '更多',
                () => Navigator.pop(sheet, 'share'),
                key: const Key('profile_share'),
                icon: Icons.ios_share_rounded,
                height: 48,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        StudioAction('取消', () => Navigator.pop(sheet), secondary: true),
      ],
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'copy') {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) _message(context, '已复制到剪贴板');
    } on Object {
      if (context.mounted) _message(context, '未能复制，请长按内容手动复制');
    }
    return;
  }
  try {
    if (await ref
            .read(textShareGatewayProvider)
            .share(subject: title, text: text) ==
        TextShareResult.opened) {
      return;
    }
  } on Object {
    /* A missing share target must not discard the form. */
  }
  if (context.mounted) _message(context, '暂时无法分享，可以选择复制内容');
}

class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});
  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  static const types = ['功能问题', '使用建议', '其他'];
  final _messageText = TextEditingController();
  final _contact = TextEditingController();
  int _type = 0;
  bool _empty = true;
  @override
  void dispose() {
    _messageText.dispose();
    _contact.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final text = [
      'MelPal · ${types[_type]}',
      _messageText.text.trim(),
      if (_contact.text.trim().isNotEmpty) '联系方式  ${_contact.text.trim()}',
    ].join('\n\n');
    await _share(context, ref, title: '分享反馈', text: text);
  }

  @override
  Widget build(BuildContext context) => PracticePage(
    scene: PracticeScene.profile,
    dark: false,
    footer: StudioAction(
      '预览并分享反馈',
      _empty ? null : _preview,
      key: const Key('preview_feedback'),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PracticeHeading('问题反馈'),
        const SizedBox(height: 24),
        StudioCard(
          light: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StudioTitle('反馈类型', light: true),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final (i, label) in types.indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: PracticePill(
                        label,
                        () => setState(() => _type = i),
                        color: i == _type
                            ? PracticeColors.violet
                            : PracticeColors.mist,
                        foreground: i == _type
                            ? Colors.white
                            : PracticeColors.ink,
                        border: Colors.transparent,
                        padding: 5,
                        height: 42,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 22),
              const StudioTitle('反馈内容', light: true),
              const SizedBox(height: 10),
              StudioField(
                controller: _messageText,
                hint: '在哪一步遇到了什么问题？你希望怎样改进？',
                light: true,
                lines: 5,
                maxLength: 1000,
                fieldKey: const Key('feedback_body'),
                onChanged: (v) => setState(() => _empty = v.trim().isEmpty),
              ),
              const SizedBox(height: 16),
              const StudioTitle('联系方式（选填）', light: true),
              const SizedBox(height: 10),
              StudioField(
                controller: _contact,
                hint: '邮箱或其他联系方式',
                light: true,
                maxLength: 120,
                fieldKey: const Key('feedback_contact'),
              ),
              const SizedBox(height: 12),
              Text(
                '确认内容后，请复制或通过系统分享发给测试团队。只会包含你填写的内容，请勿填写密码或令牌。',
                style: practiceText(13, color: Studio.muted, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

enum ProfileArticle { guide, changes, privacy }

class ProfileArticleScreen extends ConsumerWidget {
  const ProfileArticleScreen(this.article, {super.key});
  final ProfileArticle article;

  Future<void> _openSettings(
    BuildContext context,
    WidgetRef ref,
    bool notifications,
  ) async {
    try {
      if (notifications) {
        if (await ref
            .read(practiceReminderGatewayProvider)
            .openNotificationSettings()) {
          return;
        }
      } else {
        await ref.read(practiceAudioRecorderProvider).openAppSettings();
        return;
      }
    } on Object {
      /* Fall back to system instructions. */
    }
    if (context.mounted) _message(context, '请在手机的应用设置中找到 MelPal，管理通知或麦克风权限');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = switch (article) {
      ProfileArticle.guide => '认识 MelPal',
      ProfileArticle.changes => '更新日志',
      ProfileArticle.privacy => '本地数据与隐私',
    };
    final sections = switch (article) {
      ProfileArticle.guide => [
        (
          '导入你想练的曲目',
          '从相册或文件选择视频，也可以粘贴 B 站、YouTube 或 Instagram 分享链接。部分链接只能预览或在原平台打开。',
        ),
        ('把难点拆成小段', '在播放器中标记 A 和 B，放慢速度，保存片段。开始练习后，播放器会记录有效练习时长。'),
        (
          '看见每天的进步',
          '设置练习计划，查看足迹和成果录音。陪伴天数按实际练习日期去重。累计 100 分钟升到 Lv.2，此后每级的累计目标翻倍。',
        ),
      ],
      ProfileArticle.changes => [
        ('导入与计划', '从新建练习直接加入计划。按月浏览练习足迹或热力视图，补记前可预览进度。'),
        ('个人中心', '新增本机昵称和头像，集中管理提醒与练习偏好。'),
        ('演奏空间', '更新伴奏准备、舞台、录音回听与导出的界面。'),
      ],
      ProfileArticle.privacy => [
        ('本机数据', '导入的视频、练习片段、计划、录音和本机资料保存在此设备。卸载或清除应用数据可能导致丢失，请先导出重要录音。'),
        ('网络与账号', '在线练习会访问原平台。登录和账号资料需要网络。本机头像与账号头像分开保存，登录不代表所有练习已备份。'),
        ('音频分析', '主动发起和弦识别或分轨时，需要将所选范围的音频上传至算法服务。仅处理你有权使用的内容。'),
        ('通知与麦克风', '练习提醒需要通知权限。录音或试音需要麦克风权限，你可以在系统设置中管理。'),
      ],
    };
    return PracticePage(
      scene: PracticeScene.profile,
      dark: false,
      footer: article == ProfileArticle.guide
          ? StudioAction('去新建练习', () => context.push('/create'))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(title),
          const SizedBox(height: 18),
          if (article != ProfileArticle.privacy)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      article == ProfileArticle.guide ? '音乐从这里练起' : '近期更新',
                      style: practiceText(22, weight: FontWeight.w800),
                    ),
                  ),
                  const Companion(size: 88),
                ],
              ),
            ),
          for (final (i, pair) in sections.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: StudioCard(
                light: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (article == ProfileArticle.guide) ...[
                      Text(
                        '0${i + 1}',
                        style: practiceText(
                          20,
                          color: PracticeColors.violet,
                          weight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: StudioTitle(
                        pair.$1,
                        subtitle: pair.$2,
                        light: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (article == ProfileArticle.privacy) ...[
            StudioAction(
              '管理通知权限',
              () => _openSettings(context, ref, true),
              secondary: true,
            ),
            const SizedBox(height: 10),
            StudioAction(
              '管理麦克风权限',
              () => _openSettings(context, ref, false),
              secondary: true,
            ),
          ],
        ],
      ),
    );
  }
}
