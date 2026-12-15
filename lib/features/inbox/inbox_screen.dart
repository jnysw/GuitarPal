import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/practice_design.dart';
import '../library/data/song_collections.dart';
import '../library/presentation/song_collection_picker.dart';
import '../create/create_practice_screen.dart';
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

  Future<void> _save(ResolvedSource resolved, {bool startNow = false}) async {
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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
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
      _navigateToSource(source, startNow: startNow);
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

  void _navigateToSource(PracticeSource source, {bool startNow = false}) {
    final encodedSourceId = Uri.encodeComponent(source.id);
    final detailLocation = '/library/source/$encodedSourceId';
    if (widget.returnToPlan) {
      context.go('/plans/new?sourceId=$encodedSourceId');
    } else {
      context.go(startNow ? '$detailLocation/practice' : detailLocation);
    }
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
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final inline =
        source.capabilities.canPlayInline && source.externalId != null;
    return PracticePage(
      scene: PracticeScene.linkImport,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isSaving) localImportLink(context, returnToPlan),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PracticePill(
                  isSaving
                      ? '保存中…'
                      : returnToPlan
                      ? (isCopy ? '另存并加入计划' : '保存并加入计划')
                      : (isCopy ? '另存到练习库' : '确认导入'),
                  isSaving ? null : onSave,
                  key: const Key('save_shared_source'),
                  height: 52,
                  fontSize: 16,
                  arrow: true,
                  color: const Color(0xf224292b),
                ),
              ),
              if (inline && !returnToPlan) ...[
                const SizedBox(width: 8),
                PracticePill(
                  source.capabilities.canLoop ? '导入并练习' : '导入并预览',
                  isSaving ? null : onStart,
                  key: const Key('start_shared_source'),
                  height: 52,
                  color: PracticeColors.violet,
                ),
              ],
            ],
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading('导入曲目', onBack: isSaving ? () {} : onCancel),
          const SizedBox(height: 28),
          Text('视频链接', style: practiceText(18, weight: FontWeight.bold)),
          const SizedBox(height: 10),
          PracticeSurface(
            onTap: isSaving ? null : onEdit,
            radius: 26,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: 46,
              child: Row(
                children: [
                  const Icon(Icons.link_rounded, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      source.canonicalUri.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.edit_outlined, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          PracticeSurface(
            radius: 32,
            color: const Color(0x801b1f28),
            borderColor: Colors.transparent,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 140,
                  child: source.thumbnailUri == null
                      ? const PracticeSurface(
                          gradient: PracticeColors.cardGradient,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 28),
                            child: Center(child: SongMotif(height: 42)),
                          ),
                        )
                      : SourceArtwork(
                          key: const Key('shared_source_artwork'),
                          platform: source.platform,
                          thumbnailUri: source.thumbnailUri,
                          borderRadius: 24,
                        ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  key: const Key('shared_source_title'),
                  initialValue: source.title,
                  enabled: !isSaving,
                  onChanged: onTitleChanged,
                  maxLength: 300,
                  style: practiceText(20, weight: FontWeight.w700),
                  decoration: const InputDecoration(
                    hintText: '练习名称',
                    counterText: '',
                    filled: false,
                    border: InputBorder.none,
                    suffixIcon: Icon(Icons.edit_outlined, size: 18),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 12,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '${_platformLabel(source.platform, source.canonicalUri)} · 扒谱与分轨仅支持本地视频',
                    style: practiceText(12, color: PracticeColors.subtle),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('保存到', style: practiceText(18, weight: FontWeight.bold)),
          const SizedBox(height: 12),
          SongDestinationField(
            value: folder,
            onChanged: isSaving ? null : onFolder,
          ),
          const SizedBox(height: 10),
          PracticeSurface(
            radius: 18,
            color: const Color(0x991b1f28),
            borderColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  source.capabilities.canLoop
                      ? 'App 内播放 · A-B Loop'
                      : source.capabilities.canPlayInline
                      ? 'App 内预览'
                      : '打开原内容',
                  style: practiceText(12),
                ),
                if (source.externalId case final id?)
                  Text(
                    '内容 ID：$id',
                    style: practiceText(12, color: PracticeColors.subtle),
                  ),
              ],
            ),
          ),
          if (saveError != null)
            Text(
              saveError!,
              style: practiceText(14, color: const Color(0xffffdada)),
            ),
          if (isCopy)
            TextButton(
              onPressed: isSaving ? null : onCancel,
              child: const Text('返回已有练习'),
            ),
        ],
      ),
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link_off_rounded, size: 48),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            if (onRetry != null) ...[
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(retryLabel),
              ),
              TextButton(onPressed: onEdit, child: const Text('更换链接')),
            ] else
              FilledButton(onPressed: onEdit, child: const Text('更换链接')),
            TextButton(onPressed: onCancel, child: const Text('取消')),
          ],
        ),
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
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('已在练习库', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 12),
              Card.filled(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: SizedBox.square(
                    dimension: 44,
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
              ),
              if (error case final message?) ...[
                const SizedBox(height: 12),
                Text(message, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const Key('open_existing_shared_source'),
                onPressed: busy ? null : onOpen,
                icon: Icon(
                  returnToPlan
                      ? Icons.add_task_rounded
                      : Icons.library_music_outlined,
                ),
                label: Text(returnToPlan ? '用已有练习加入计划' : '打开已有练习'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('copy_existing_shared_source'),
                onPressed: busy ? null : onCopy,
                icon: const Icon(Icons.copy_rounded),
                label: const Text('另存一份'),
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
