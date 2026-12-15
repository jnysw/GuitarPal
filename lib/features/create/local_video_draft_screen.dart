import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/practice_design/practice_design.dart';
import '../library/data/song_collections.dart';
import '../library/presentation/song_collection_picker.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/local_video_gateway.dart';
import '../library/practice_source_providers.dart';
import 'application/local_video_draft_store.dart';
import 'application/local_video_import_service.dart';
import 'domain/local_video_draft.dart';
import 'local_video_providers.dart';

class LocalVideoDraftScreen extends ConsumerStatefulWidget {
  const LocalVideoDraftScreen({
    required this.draftId,
    this.returnToPlan = false,
    super.key,
  });

  final String draftId;
  final bool returnToPlan;

  @override
  ConsumerState<LocalVideoDraftScreen> createState() =>
      _LocalVideoDraftScreenState();
}

class _LocalVideoDraftScreenState extends ConsumerState<LocalVideoDraftScreen> {
  LocalVideoDraft? _draft;
  late final LocalVideoImportService _importService;
  late final LocalVideoDraftStore _draftStore;
  TextEditingController? _titleController;
  bool _isSaving = false;
  bool _picking = false;
  SongFolder? _folder;
  bool _wasCommitted = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _importService = ref.read(localVideoImportServiceProvider);
    _draftStore = ref.read(localVideoDraftStoreProvider);
    _draft = _draftStore.getById(widget.draftId);
    final draft = _draft;
    if (draft != null) {
      _titleController = TextEditingController(text: draft.suggestedTitle);
    }
  }

  @override
  void dispose() {
    _titleController?.dispose();
    final draft = _draft;
    if (!_wasCommitted && draft != null) {
      _draftStore.remove(draft.id);
      unawaited(_discardSilently(draft));
    }
    super.dispose();
  }

  Future<void> _discardSilently(LocalVideoDraft draft) async {
    try {
      await _importService.discard(draft);
    } on Object {
      // The operating system will eventually clear an orphaned cache draft.
    }
  }

  Future<void> _save({required bool startNow}) async {
    final draft = _draft;
    final controller = _titleController;
    if (draft == null || controller == null || _isSaving) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final source = await _importService.save(
        draft: draft,
        requestedTitle: controller.text,
      );
      _wasCommitted = true;
      _draftStore.remove(draft.id);
      if (!mounted) return;
      final folder = _folder;
      if (folder != null) {
        try {
          await ref.read(songCollectionStoreProvider).add(folder.id, [
            source.id,
          ]);
        } on Object {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('视频已保存，加入曲集失败，可在曲目详情中重试。')),
            );
          }
        }
        if (!mounted) return;
      }
      ref.invalidate(practiceSourcesProvider);
      ref.invalidate(practiceSourceByIdProvider(source.id));

      final detailLocation =
          '/library/source/${Uri.encodeComponent(source.id)}';
      if (!startNow && widget.returnToPlan) {
        context.go(
          '/plans/new?sourceId=${Uri.encodeQueryComponent(source.id)}',
        );
      } else {
        context.go(startNow ? '$detailLocation/practice' : detailLocation);
      }
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.message;
      });
    } on Object catch (error) {
      if (!mounted) return;
      debugPrint('Failed to import local video: $error');
      setState(() {
        _isSaving = false;
        _errorMessage = '视频导入失败，请确认文件仍然可读并重试。';
      });
    }
  }

  Future<void> _pick(LocalVideoPickOrigin origin) async {
    if (_picking || _isSaving) return;
    setState(() {
      _picking = true;
      _errorMessage = null;
    });
    final gateway = ref.read(localVideoGatewayProvider);
    try {
      final file = await gateway.pickVideo(origin);
      if (file == null) return;
      if (!mounted) {
        await gateway.discardDraft(file.path);
        return;
      }
      final next = _draftStore.create(origin: origin, file: file);
      final old = _draft;
      _titleController ??= TextEditingController();
      _titleController!.text = next.suggestedTitle;
      setState(() => _draft = next);
      if (old != null) {
        _draftStore.remove(old.id);
        if (old.file.path != file.path) unawaited(_discardSilently(old));
      }
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage =
              error is PlatformException && error.message != null
              ? error.message!
              : '无法读取这个视频，请选择其他文件',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    if (draft == null && widget.draftId != 'pick') {
      return _MissingDraftView(returnToPlan: widget.returnToPlan);
    }
    final busy = _picking || _isSaving;
    final file = draft?.file;
    final extension = (file?.displayName.split('.').last ?? '').toUpperCase();
    Widget originCard(
      IconData icon,
      String label,
      LocalVideoPickOrigin origin,
      Key key,
    ) => Expanded(
      child: PracticeSurface(
        key: key,
        onTap: busy ? null : () => _pick(origin),
        radius: 18,
        color: const Color(0xe6f4f2fa),
        borderColor: Colors.transparent,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: PracticeColors.violet, size: 25),
            const SizedBox(height: 32),
            Text(label, style: practiceText(15, color: PracticeColors.ink)),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: !_isSaving,
      child: PracticePage(
        scene: PracticeScene.localImport,
        dark: false,
        footer: Column(
          children: [
            if (!widget.returnToPlan && file != null)
              TextButton(
                key: const Key('start_local_video'),
                onPressed: busy ? null : () => _save(startNow: true),
                child: const Text('保存并开始练习'),
              ),
            SizedBox(
              width: 240,
              child: PracticePill(
                _isSaving
                    ? '保存中…'
                    : widget.returnToPlan
                    ? '保存并加入计划'
                    : '添加到练习库',
                busy || file == null ? null : () => _save(startNow: false),
                key: const Key('save_local_video'),
                height: 52,
                fontSize: 16,
                color: PracticeColors.ink,
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PracticeHeading('本地视频'),
            const SizedBox(height: 36),
            Text('选择来源', style: practiceText(18, weight: FontWeight.w700)),
            const SizedBox(height: 14),
            Row(
              children: [
                originCard(
                  Icons.file_upload_outlined,
                  '从相册选择',
                  LocalVideoPickOrigin.gallery,
                  const Key('pick_gallery_video'),
                ),
                const SizedBox(width: 8),
                originCard(
                  Icons.folder_outlined,
                  '浏览文件',
                  LocalVideoPickOrigin.files,
                  const Key('pick_file_video'),
                ),
              ],
            ),
            const SizedBox(height: 34),
            Text(
              '已选视频',
              style: practiceText(
                18,
                color: PracticeColors.ink,
                weight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 18),
            PracticeSurface(
              radius: 28,
              color: const Color(0xdcf1eff8),
              borderColor: Colors.transparent,
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const PracticeSurface(
                    gradient: PracticeColors.cardGradient,
                    radius: 14,
                    borderColor: Colors.transparent,
                    child: SizedBox(
                      width: 86,
                      height: 98,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: PracticeColors.paper,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _picking
                        ? const Center(child: CircularProgressIndicator())
                        : file == null
                        ? Text(
                            '请先选择本地视频',
                            style: practiceText(
                              14,
                              color: PracticeColors.secondary,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                key: const Key('local_video_title_field'),
                                controller: _titleController,
                                enabled: !busy,
                                maxLength: 300,
                                style: practiceText(
                                  18,
                                  color: PracticeColors.ink,
                                  weight: FontWeight.bold,
                                ),
                                textInputAction: TextInputAction.done,
                                decoration: const InputDecoration(
                                  hintText: '练习名称',
                                  counterText: '',
                                  isDense: true,
                                  suffixIcon: Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                  ),
                                  filled: false,
                                  border: InputBorder.none,
                                  suffixIconConstraints: BoxConstraints(
                                    minWidth: 24,
                                  ),
                                  contentPadding: EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                              Text(
                                [
                                  if (extension.isNotEmpty &&
                                      extension.length < 9)
                                    extension,
                                  songTime(file.duration),
                                  _formatFileSize(file.sizeBytes),
                                ].join(' / '),
                                style: practiceText(
                                  12,
                                  color: PracticeColors.secondary,
                                ),
                              ),
                              if (file.width != null && file.height != null)
                                Text(
                                  '${file.width} × ${file.height}',
                                  style: practiceText(
                                    12,
                                    color: PracticeColors.secondary,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 30),
            Text(
              '保存到',
              style: practiceText(
                18,
                color: PracticeColors.ink,
                weight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 14),
            SongDestinationField(
              value: _folder,
              dark: false,
              onChanged: busy ? null : (f) => setState(() => _folder = f),
            ),
            if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _errorMessage!,
                  style: practiceText(14, color: const Color(0xffa52935)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MissingDraftView extends StatelessWidget {
  const _MissingDraftView({required this.returnToPlan});

  final bool returnToPlan;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('确认本地视频')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.video_file_outlined, size: 52),
              const SizedBox(height: 16),
              Text('这个导入草稿已经失效', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('系统回收应用后，尚未保存的临时视频需要重新选择。'),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => context.go(
                  returnToPlan ? '/create?returnTo=plan' : '/create',
                ),
                child: const Text('重新选择视频'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kilobytes = bytes / 1024;
  if (kilobytes < 1024) return '${kilobytes.toStringAsFixed(1)} KB';
  final megabytes = kilobytes / 1024;
  if (megabytes < 1024) return '${megabytes.toStringAsFixed(1)} MB';
  return '${(megabytes / 1024).toStringAsFixed(2)} GB';
}
