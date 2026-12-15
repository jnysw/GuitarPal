import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/practice_design/studio.dart';
import 'import_design.dart';
import '../library/data/song_collections.dart';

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
    this.origin,
    this.returnToPlan = false,
    super.key,
  });

  final String draftId;
  final String? origin;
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
    } else if (widget.draftId == 'pick' && widget.origin != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _pick(
            widget.origin == 'gallery'
                ? LocalVideoPickOrigin.gallery
                : LocalVideoPickOrigin.files,
            initial: true,
          );
        }
      });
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

  Future<void> _save({bool startNow = false, bool plan = false}) async {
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

      showImportedPractice(
        context,
        source,
        plan: plan || widget.returnToPlan,
        start: startNow,
      );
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

  Future<void> _pick(
    LocalVideoPickOrigin origin, {
    bool initial = false,
  }) async {
    if (_picking || _isSaving) return;
    setState(() {
      _picking = true;
      _errorMessage = null;
    });
    final gateway = ref.read(localVideoGatewayProvider);
    try {
      final file = await gateway.pickVideo(origin);
      if (file == null) {
        if (initial && mounted && context.canPop()) context.pop();
        return;
      }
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
    if (file == null) {
      return PopScope(
        canPop: !busy,
        child: PracticePage(
          scene: PracticeScene.creation,
          darkHeader: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PracticeHeading(
                '本地视频',
                dark: false,
                onBack: () => closeImport(context),
              ),
              const SizedBox(height: 48),
              StudioCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_picking) ...[
                      const Center(child: CircularProgressIndicator()),
                      const SizedBox(height: 18),
                      const Center(child: Text('正在读取视频…')),
                    ] else ...[
                      const StudioTitle('选择来源'),
                      const SizedBox(height: 14),
                      ImportOption(
                        '从相册选择视频',
                        Icons.photo_library_outlined,
                        () => _pick(LocalVideoPickOrigin.gallery),
                        key: const Key('pick_gallery_video'),
                      ),
                      const SizedBox(height: 10),
                      ImportOption(
                        '从文件导入视频',
                        Icons.folder_open_rounded,
                        () => _pick(LocalVideoPickOrigin.files),
                        key: const Key('pick_file_video'),
                      ),
                    ],
                    if (_errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          _errorMessage!,
                          style: practiceText(14, color: Studio.danger),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final extension = file.displayName.split('.').last.toUpperCase();
    final poster = file.previewJpeg;
    return PopScope(
      canPop: !busy,
      child: ImportConfirmation(
        busy: busy,
        returnToPlan: widget.returnToPlan,
        cancel: () => closeImport(context),
        onSave: () => _save(),
        onPlan: () => _save(plan: true),
        onStart: () => _save(startNow: true),
        primaryKey: const Key('plan_local_video'),
        secondaryKey: const Key('save_local_video'),
        startKey: const Key('start_local_video'),
        artwork: poster == null
            ? const ImportRecord()
            : Image.memory(
                poster,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ImportRecord(),
              ),
        subtitle: '本地视频 · ${songTime(file.duration)}',
        action: TextButton(
          onPressed: busy ? null : () => _pick(draft!.origin),
          child: Text(_picking ? '正在读取…' : '重新选择视频'),
        ),
        name: StudioField(
          controller: _titleController!,
          enabled: !busy,
          fieldKey: const Key('local_video_title_field'),
          hint: '给练习起个名字',
        ),
        info: Text(
          [
            if (extension.isNotEmpty && extension.length < 9) extension,
            _formatFileSize(file.sizeBytes),
            if (file.width != null && file.height != null)
              '${file.width} × ${file.height}',
          ].join(' · '),
          style: practiceText(13, color: Studio.quiet),
        ),
        folder: _folder,
        onFolder: (f) => setState(() => _folder = f),
        message: '保存后可设置 A-B 循环与练习片段，也可以分析和弦或分离音轨。',
        error: _errorMessage,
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
