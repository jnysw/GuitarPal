import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/practice_design.dart';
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
      _resolve();
    } on PlatformException {
      if (mounted) setState(() => _validation = '无法读取剪贴板，请直接输入链接。');
    }
  }

  void _resolve() {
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
    context.pushReplacement(
      Uri(
        path: '/inbox',
        queryParameters: {
          'url': item.detectedUri.toString(),
          if (widget.returnToPlan) 'returnTo': 'plan',
        },
      ).toString(),
      extra: item,
    );
  }

  @override
  Widget build(BuildContext context) => PracticePage(
    scene: PracticeScene.linkImport,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        localImportLink(context, widget.returnToPlan),
        const SizedBox(height: 12),
        PracticePill(
          '识别链接',
          _continuing ? null : _resolve,
          key: const Key('create_continue_button'),
          height: 52,
          fontSize: 16,
          arrow: true,
          color: const Color(0xf224292b),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PracticeHeading('导入曲目'),
        const SizedBox(height: 32),
        Text('视频链接', style: practiceText(18, weight: FontWeight.w700)),
        const SizedBox(height: 10),
        TextField(
          key: const Key('create_share_text_field'),
          controller: _text,
          textInputAction: TextInputAction.go,
          keyboardType: TextInputType.url,
          onSubmitted: (_) => _resolve(),
          onChanged: (_) => setState(() => _validation = null),
          decoration: InputDecoration(
            hintText: '粘贴分享文字或视频链接',
            prefixIcon: const Icon(Icons.link_rounded),
            suffixIcon: _text.text.isEmpty
                ? TextButton(onPressed: _paste, child: const Text('粘贴'))
                : IconButton(
                    tooltip: '清空链接',
                    onPressed: () => setState(() {
                      _text.clear();
                      _validation = null;
                    }),
                    icon: const Icon(Icons.close_rounded),
                  ),
            errorText: _validation,
            errorMaxLines: 2,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: const BorderSide(color: PracticeColors.outline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: const BorderSide(color: PracticeColors.lime),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
          ),
        ),
        const SizedBox(height: 18),
        PracticeSurface(
          radius: 32,
          borderColor: Colors.transparent,
          color: const Color(0x941b1f28),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PracticeSurface(
                radius: 22,
                gradient: PracticeColors.cardGradient,
                borderColor: Color(0x33ffffff),
                child: SizedBox(
                  height: 124,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 40),
                      child: SongMotif(height: 42),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Bilibili · YouTube · Instagram',
                style: practiceText(17, weight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '支持的链接可在应用内练习。扒谱与分轨仅支持本地视频。',
                style: practiceText(13, color: PracticeColors.subtle),
              ),
              if (widget.returnToPlan) ...[
                const SizedBox(height: 8),
                Text(
                  '保存后会返回新建计划，并自动选中这项练习。',
                  style: practiceText(13, color: PracticeColors.lime),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

Widget localImportLink(BuildContext context, bool returnToPlan) => PracticePill(
  '从本地文件导入',
  () => context.push(
    returnToPlan ? '/create/local/pick?returnTo=plan' : '/create/local/pick',
  ),
  key: const Key('create_local_file'),
  height: 48,
  fontSize: 15,
  color: const Color(0x99fcfcfc),
  foreground: PracticeColors.ink,
  border: Colors.transparent,
  icon: Icons.file_upload_outlined,
);
