import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/studio.dart';
import 'import_design.dart';
import '../inbox/inbox_providers.dart';

class CreatePracticeScreen extends ConsumerStatefulWidget {
  const CreatePracticeScreen({this.returnToPlan = false, super.key});
  final bool returnToPlan;
  @override
  ConsumerState<CreatePracticeScreen> createState() =>
      _CreatePracticeScreenState();
}

class _CreatePracticeScreenState extends ConsumerState<CreatePracticeScreen> {
  final _text = TextEditingController();
  String? _validation;
  bool _continuing = false;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    try {
      final value = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      final text = value?.text?.trim();
      if (text == null || text.isEmpty) {
        setState(() => _validation = '剪贴板中没有可用的文字或链接');
        return;
      }
      _text.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      setState(() => _validation = null);
      FocusManager.instance.primaryFocus?.unfocus();
    } on PlatformException {
      if (mounted) setState(() => _validation = '无法读取剪贴板，请直接输入链接。');
    }
  }

  Future<void> _resolve() async {
    if (_continuing) return;
    final text = _text.text.trim();
    final item = ref.read(sharedItemParserProvider).parse(text);
    if (item.detectedUri == null) {
      setState(
        () => _validation = text.isEmpty
            ? '请粘贴分享文字或输入视频链接'
            : '没有识别到有效的 http/https 链接',
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _continuing = true);
    await context.push(
      Uri(
        path: '/inbox',
        queryParameters: {
          'url': item.detectedUri.toString(),
          if (widget.returnToPlan) 'returnTo': 'plan',
        },
      ).toString(),
      extra: item,
    );
    if (mounted) setState(() => _continuing = false);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_continuing && _text.text.trim().isNotEmpty;
    return PracticePage(
      scene: PracticeScene.creation,
      darkHeader: false,
      footer: StudioAction(
        _validation != null ? '重新识别' : '识别并继续',
        enabled ? _resolve : null,
        key: const Key('create_continue_button'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '新建练习',
            dark: false,
            onBack: () => closeImport(context),
            trailing: [
              RoundAction(
                Icons.close_rounded,
                '关闭',
                () => closeImport(context),
                dark: false,
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '音乐从这里练起',
                      style: practiceText(
                        24,
                        color: PracticeColors.ink,
                        weight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '把喜欢的片段，练成自己的声音。',
                      style: practiceText(
                        14,
                        color: PracticeColors.ink,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const ImportRecord(),
            ],
          ),
          const SizedBox(height: 20),
          StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.link_rounded, color: Studio.lime),
                    SizedBox(width: 8),
                    Expanded(child: StudioTitle('从链接添加')),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '支持 Bilibili、YouTube 和 Instagram',
                  style: practiceText(13, color: Studio.quiet),
                ),
                const SizedBox(height: 12),
                StudioField(
                  fieldKey: const Key('create_share_text_field'),
                  controller: _text,
                  lines: 3,
                  hint: '粘贴分享文字或视频链接',
                  error: _validation,
                  onChanged: (_) => setState(() => _validation = null),
                  type: TextInputType.multiline,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Flexible(
                      child: PracticePill(
                        '从剪贴板粘贴',
                        _continuing ? null : _paste,
                        key: const Key('create_paste'),
                        icon: Icons.content_paste_rounded,
                        height: 42,
                      ),
                    ),
                    if (_text.text.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      RoundAction(
                        Icons.close_rounded,
                        '清空链接',
                        () => setState(() {
                          _text.clear();
                          _validation = null;
                        }),
                        plain: true,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const StudioTitle('其他导入方式', subtitle: '本地视频可使用和弦分析与音轨分离。'),
          const SizedBox(height: 12),
          ImportOption(
            '从相册选择视频',
            Icons.photo_library_outlined,
            () => _openPicker(context, widget.returnToPlan, 'gallery'),
            key: const Key('create_local_gallery'),
          ),
          const SizedBox(height: 10),
          localImportLink(context, widget.returnToPlan),
          if (widget.returnToPlan)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '保存后会返回新建计划，并自动选中这项练习。',
                style: practiceText(13, color: Studio.lime),
              ),
            ),
        ],
      ),
    );
  }
}

void _openPicker(BuildContext context, bool returnToPlan, String origin) {
  FocusManager.instance.primaryFocus?.unfocus();
  context.push(
    Uri(
      path: '/create/local/pick',
      queryParameters: {'origin': origin, if (returnToPlan) 'returnTo': 'plan'},
    ).toString(),
  );
}

Widget localImportLink(BuildContext context, bool returnToPlan) => ImportOption(
  '从文件导入视频',
  Icons.folder_open_rounded,
  () => _openPicker(context, returnToPlan, 'files'),
  key: const Key('create_local_file'),
);
