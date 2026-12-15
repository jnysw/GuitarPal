import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/studio.dart';
import '../library/data/song_collections.dart';
import '../create/import_design.dart';
import '../../domain/practice_source/practice_source.dart';
import '../library/presentation/source_artwork.dart';
import '../library/practice_source_providers.dart';
import '../../media/adapters/bilibili_player_uri_builder.dart';
import '../../media/adapters/practice_source_adapter.dart';
import 'domain/shared_item.dart';
import 'inbox_providers.dart';

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({required this.item, this.returnToPlan = false, super.key});

  final SharedItem item;
  final bool returnToPlan;

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  late SharedItem _item = widget.item;
  SongFolder? _folder;
  String? _editedTitle;
  bool _isSaving = false;
  bool _saveCopy = false;
  String? _saveError;

  @override
  void didUpdateWidget(covariant InboxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item.id != oldWidget.item.id) _updateItem(widget.item);
  }

  void _updateItem(SharedItem item) {
    _item = item;
    _editedTitle = null;
    _isSaving = false;
    _saveCopy = false;
    _saveError = null;
  }

  Future<void> _save(
    ResolvedSource resolved, {
    bool startNow = false,
    bool plan = false,
  }) async {
    if (_isSaving) return;
    final item = _item;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    try {
      final result = await ref
          .read(sourceImportServiceProvider)
          .save(
            item: item,
            resolved: resolved,
            title: _editedTitle ?? resolved.title,
            saveCopy: _saveCopy,
          );
      if (!mounted || !identical(_item, item)) return;
      final source = result.source;
      final folder = _folder;
      var organized = true;
      if (folder != null) {
        try {
          await ref.read(songCollectionStoreProvider).add(folder.id, [
            source.id,
          ]);
        } on Object {
          organized = false;
        }
        if (!mounted || !identical(_item, item)) return;
      }
      ref.invalidate(practiceSourcesProvider);
      ref.invalidate(practiceSourceByIdProvider(source.id));
      // A toast from the import screen would cover the plan editor's
      // save button (or the player's transport) during the route change.
      final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
      if (!organized || (!plan && !widget.returnToPlan && !startNow)) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              !organized
                  ? '曲目已保存，加入曲集失败，可在曲目详情中重试。'
                  : result.created
                  ? '已保存：${source.title}'
                  : '已在练习库：${source.title}',
            ),
          ),
        );
      }
      _navigateToSource(source, startNow: startNow, plan: plan);
    } on Object catch (error) {
      if (!mounted || !identical(_item, item)) return;
      setState(() {
        _isSaving = false;
        _saveError = '保存失败，请稍后重试。';
      });
      debugPrint('Failed to save shared source: $error');
    }
  }

  Future<void> _openExisting(PracticeSource existing) async {
    if (_isSaving) return;
    final item = _item;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      final current = await ref
          .read(practiceSourceRepositoryProvider)
          .getById(existing.id);
      if (!mounted || !identical(_item, item)) return;
      if (current != null) {
        _navigateToSource(current);
        return;
      }
      ref.invalidate(practiceSourcesProvider);
      setState(() {
        _isSaving = false;
        _saveError = '已有练习已移除，可以保存这条链接。';
      });
    } on Object {
      if (!mounted || !identical(_item, item)) return;
      setState(() {
        _isSaving = false;
        _saveError = '暂时无法打开已有练习，请重试。';
      });
    }
  }

  void _navigateToSource(
    PracticeSource source, {
    bool startNow = false,
    bool plan = false,
  }) {
    showImportedPractice(
      context,
      source,
      plan: plan || widget.returnToPlan,
      start: startNow,
    );
  }

  void _cancel() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(widget.returnToPlan ? '/create?returnTo=plan' : '/create');
    }
  }

  Future<void> _editLink() async {
    final item = _item;
    final parser = ref.read(sharedItemParserProvider);
    final replacement = await showDialog<SharedItem>(
      context: context,
      builder: (_) => _EditLinkDialog(
        initialValue: item.detectedUri?.toString() ?? item.rawText,
        parser: parser,
      ),
    );
    if (replacement == null || !mounted || !identical(_item, item)) return;
    ref.invalidate(resolvedSourceProvider(replacement.detectedUri!));
    setState(() => _updateItem(replacement));
  }

  @override
  Widget build(BuildContext context) {
    final uri = _item.detectedUri;
    return PopScope(
      canPop: !_isSaving,
      child: Theme(
        data: PracticeColors.theme(context),
        child: Scaffold(
          body: PracticeBackdrop(
            PracticeScene.linkImport,
            child: SizedBox.expand(
              child: uri == null
                  ? _ResolveErrorView(
                      message: '分享内容中没有可识别的 URL',
                      onEdit: _editLink,
                      onCancel: _cancel,
                    )
                  : ref
                        .watch(resolvedSourceProvider(uri))
                        .when(
                          skipLoadingOnRefresh: false,
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (error, _) => _ResolveErrorView(
                            message: error is FormatException
                                ? error.message
                                : '暂时无法识别该来源，你可以稍后重试。',
                            onRetry: () =>
                                ref.invalidate(resolvedSourceProvider(uri)),
                            onEdit: _editLink,
                            onCancel: _cancel,
                          ),
                          data: _reviewSource,
                        ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _reviewSource(ResolvedSource resolved) {
    return ref
        .watch(practiceSourcesProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _ResolveErrorView(
            message: '暂时无法检查练习库，请重试。',
            onRetry: () => ref.invalidate(practiceSourcesProvider),
            retryLabel: '重试读取练习库',
            onEdit: _editLink,
            onCancel: _cancel,
          ),
          data: (sources) {
            final existing = ref
                .watch(sourceImportServiceProvider)
                .findExisting(resolved, sources);
            if (existing != null && !_saveCopy) {
              return _ExistingPracticeView(
                source: existing,
                returnToPlan: widget.returnToPlan,
                busy: _isSaving,
                error: _saveError,
                onOpen: () => _openExisting(existing),
                onCopy: () => setState(() {
                  _saveCopy = true;
                  _saveError = null;
                }),
                onEdit: _editLink,
                onCancel: _cancel,
              );
            }
            return _ConfirmationView(
              key: ValueKey(_item.id),
              source: resolved,
              folder: _folder,
              onFolder: (newFolder) => setState(() => _folder = newFolder),
              isSaving: _isSaving,
              returnToPlan: widget.returnToPlan,
              isCopy: _saveCopy && existing != null,
              saveError: _saveError,
              onTitleChanged: (value) => _editedTitle = value,
              onCancel: _saveCopy && existing != null
                  ? () => setState(() {
                      _saveCopy = false;
                      _editedTitle = null;
                      _saveError = null;
                    })
                  : _cancel,
              onEdit: _editLink,
              onSave: () => _save(resolved),
              onStart: () => _save(resolved, startNow: true),
              onPlan: () => _save(resolved, plan: true),
            );
          },
        );
  }
}

class _ConfirmationView extends StatelessWidget {
  const _ConfirmationView({
    required this.source,
    required this.folder,
    required this.onFolder,
    required this.isSaving,
    required this.returnToPlan,
    required this.isCopy,
    required this.onTitleChanged,
    required this.onCancel,
    required this.onEdit,
    required this.onSave,
    required this.onStart,
    required this.onPlan,
    this.saveError,
    super.key,
  });

  final ResolvedSource source;
  final SongFolder? folder;
  final ValueChanged<SongFolder?> onFolder;
  final bool isSaving;
  final bool returnToPlan;
  final bool isCopy;
  final String? saveError;
  final ValueChanged<String> onTitleChanged;
  final VoidCallback onCancel;
  final VoidCallback onEdit;
  final VoidCallback onSave;
  final VoidCallback onStart, onPlan;

  @override
  Widget build(BuildContext context) {
    final inline =
        source.capabilities.canPlayInline && source.externalId != null;
    final platform = _platformLabel(source.platform, source.canonicalUri);
    return ImportConfirmation(
      busy: isSaving,
      returnToPlan: returnToPlan,
      copy: isCopy,
      cancel: onCancel,
      onPlan: onPlan,
      onSave: onSave,
      primaryKey: const Key('plan_shared_source'),
      secondaryKey: const Key('save_shared_source'),
      startKey: const Key('start_shared_source'),
      onStart: inline ? onStart : null,
      startLabel: source.capabilities.canLoop ? '导入并练习' : '导入并预览',
      artwork: source.thumbnailUri == null
          ? const ImportRecord()
          : SourceArtwork(
              key: const Key('shared_source_artwork'),
              platform: source.platform,
              thumbnailUri: source.thumbnailUri,
              borderRadius: 16,
            ),
      subtitle:
          '$platform · ${source.capabilities.canLoop
              ? 'App 内播放'
              : inline
              ? 'App 内预览'
              : '打开原内容'}',
      action: TextButton(
        onPressed: isSaving ? null : onEdit,
        child: const Text('更换链接'),
      ),
      name: TextFormField(
        key: const Key('shared_source_title'),
        initialValue: source.title,
        enabled: !isSaving,
        onChanged: onTitleChanged,
        maxLength: 300,
        style: practiceText(16, weight: FontWeight.w600),
        decoration: const InputDecoration(
          hintText: '练习名称',
          counterText: '',
          fillColor: Color(0x62080711),
          suffixIcon: Icon(Icons.edit_outlined, size: 18),
        ),
      ),
      info: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('视频链接', style: practiceText(13, color: Studio.quiet)),
          const SizedBox(height: 5),
          Text(
            source.canonicalUri.toString(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: practiceText(14),
          ),
          if (source.externalId case final id?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '内容 ID  $id',
                style: practiceText(13, color: Studio.quiet),
              ),
            ),
          if (isCopy)
            TextButton(
              onPressed: isSaving ? null : onCancel,
              child: const Text('返回已有练习'),
            ),
        ],
      ),
      folder: folder,
      onFolder: onFolder,
      message: source.capabilities.canLoop
          ? '保存后可设置 A-B 循环与练习片段。和弦分析与分轨仅支持本地视频。'
          : inline
          ? '当前来源支持预览，播放控制取决于原平台。'
          : '练习时将打开原内容。',
      error: saveError,
    );
  }
}

class _ResolveErrorView extends StatelessWidget {
  const _ResolveErrorView({
    required this.message,
    required this.onEdit,
    required this.onCancel,
    this.onRetry,
    this.retryLabel = '重试识别',
  });

  final String message;
  final VoidCallback onEdit;
  final VoidCallback onCancel;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return PracticePage(
      scene: PracticeScene.creation,
      darkHeader: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading('确认练习', dark: false, onBack: onCancel),
          const SizedBox(height: 54),
          StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.link_off_rounded,
                  size: 44,
                  color: Studio.danger,
                ),
                const SizedBox(height: 14),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: practiceText(15, height: 1.45),
                ),
                const SizedBox(height: 20),
                if (onRetry != null) ...[
                  StudioAction(retryLabel, onRetry),
                  const SizedBox(height: 10),
                ],
                StudioAction('更换链接', onEdit, secondary: true),
                TextButton(onPressed: onCancel, child: const Text('取消')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExistingPracticeView extends StatelessWidget {
  const _ExistingPracticeView({
    required this.source,
    required this.returnToPlan,
    required this.busy,
    required this.onOpen,
    required this.onCopy,
    required this.onEdit,
    required this.onCancel,
    this.error,
  });

  final PracticeSource source;
  final bool returnToPlan;
  final bool busy;
  final String? error;
  final VoidCallback onOpen;
  final VoidCallback onCopy;
  final VoidCallback onEdit;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return PracticePage(
      scene: PracticeScene.creation,
      darkHeader: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '已在练习库',
            dark: false,
            onBack: busy ? () {} : onCancel,
          ),
          const SizedBox(height: 30),
          StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox.square(
                    dimension: 54,
                    child: SourceArtwork(
                      platform: source.platform,
                      thumbnailUri: source.thumbnailUri,
                      borderRadius: 12,
                    ),
                  ),
                  title: Text(source.title),
                  subtitle: Text(
                    _platformLabel(
                      source.platform,
                      source.canonicalUri ?? source.originalUri,
                    ),
                  ),
                ),
                if (error != null)
                  Text(error!, style: practiceText(14, color: Studio.danger)),
                const SizedBox(height: 18),
                StudioAction(
                  returnToPlan ? '用已有练习加入计划' : '打开已有练习',
                  busy ? null : onOpen,
                  key: const Key('open_existing_shared_source'),
                ),
                const SizedBox(height: 10),
                StudioAction(
                  '另存一份',
                  busy ? null : onCopy,
                  secondary: true,
                  key: const Key('copy_existing_shared_source'),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton(
                      onPressed: busy ? null : onEdit,
                      child: const Text('更换链接'),
                    ),
                    TextButton(
                      onPressed: busy ? null : onCancel,
                      child: const Text('取消'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditLinkDialog extends StatefulWidget {
  const _EditLinkDialog({required this.initialValue, required this.parser});

  final String initialValue;
  final SharedItemParser parser;

  @override
  State<_EditLinkDialog> createState() => _EditLinkDialogState();
}

class _EditLinkDialogState extends State<_EditLinkDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final item = widget.parser.parse(_controller.text.trim());
    if (item.detectedUri == null) {
      setState(() => _error = '请输入有效的 http/https 链接或分享文字');
      return;
    }
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('更换链接'),
      content: TextField(
        key: const Key('replace_shared_source_link'),
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          labelText: '分享文字或链接',
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('识别新链接')),
      ],
    );
  }
}

String _platformLabel(SourcePlatform platform, Uri? uri) {
  return switch (platform) {
    SourcePlatform.local => '本地文件',
    SourcePlatform.youtube => 'YouTube',
    SourcePlatform.bilibili => switch (bilibiliVideoPart(uri)) {
      final part? => 'Bilibili · 第 $part P',
      null => 'Bilibili',
    },
    SourcePlatform.douyin => '抖音',
    SourcePlatform.instagram => 'Instagram',
    SourcePlatform.xiaohongshu => '小红书',
    SourcePlatform.genericWeb => '网页链接',
  };
}
