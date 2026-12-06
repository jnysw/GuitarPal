import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
      ref.invalidate(practiceSourcesProvider);
      ref.invalidate(practiceSourceByIdProvider(source.id));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.created ? '已保存：${source.title}' : '已在练习库：${source.title}',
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
    return Scaffold(
      appBar: AppBar(title: const Text('添加到 GuitarPal')),
      body: SafeArea(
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
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (source.thumbnailUri != null)
                AspectRatio(
                  key: const Key('shared_source_artwork'),
                  aspectRatio: 16 / 9,
                  child: SourceArtwork(
                    platform: source.platform,
                    thumbnailUri: source.thumbnailUri,
                    borderRadius: 18,
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox.square(
                    dimension: 72,
                    child: SourceArtwork(
                      platform: source.platform,
                      borderRadius: 22,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                _platformLabel(source.platform, source.canonicalUri),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('shared_source_title'),
                initialValue: source.title,
                onChanged: onTitleChanged,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: '练习名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(
                source.canonicalUri.toString(),
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              Text('当前能力', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              _CapabilityRow(
                available: source.capabilities.canOpen,
                label: '可打开原内容',
              ),
              _CapabilityRow(
                available: source.capabilities.canPlayInline,
                label: source.capabilities.canLoop ? 'App 内播放' : 'App 内预览',
              ),
              _CapabilityRow(
                available: source.capabilities.canLoop,
                label: 'A-B Loop',
              ),
              if (source.externalId case final externalId?) ...[
                const SizedBox(height: 12),
                Text(
                  '内容 ID：$externalId',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (saveError case final error?) ...[
                const SizedBox(height: 16),
                Text(error, style: TextStyle(color: colors.error)),
              ],
              const SizedBox(height: 28),
              if (returnToPlan)
                FilledButton.icon(
                  key: const Key('save_shared_source'),
                  onPressed: isSaving ? null : onSave,
                  icon: isSaving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_task_rounded),
                  label: Text(isCopy ? '另存并加入计划' : '保存并加入计划'),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('save_shared_source'),
                        onPressed: isSaving ? null : onSave,
                        child: isSaving
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(isCopy ? '另存到练习库' : '保存到练习库'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const Key('start_shared_source'),
                        onPressed:
                            isSaving ||
                                !source.capabilities.canPlayInline ||
                                source.externalId == null
                            ? null
                            : onStart,
                        child: Text(
                          '${isCopy ? '另存' : '保存'}并${source.capabilities.canLoop ? '开始' : '预览'}',
                        ),
                      ),
                    ),
                  ],
                ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: isSaving ? null : onEdit,
                    child: const Text('更换链接'),
                  ),
                  TextButton(
                    onPressed: isSaving ? null : onCancel,
                    child: Text(isCopy ? '返回已有练习' : '取消'),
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

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({required this.available, required this.label});

  final bool available;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            available
                ? Icons.check_circle_rounded
                : Icons.remove_circle_outline,
            size: 20,
            color: available
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(width: 10),
          Text(available ? label : '$label（当前不可用）'),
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
