import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/text_share_gateway.dart';
import '../../app/practice_design/practice_design.dart';
import '../../domain/practice_plan/calendar_date.dart';
import '../../domain/practice_plan/practice_plan.dart';
import '../audio_tools/algorithm_providers.dart';
import '../audio_tools/domain/algorithm_task.dart';
import '../audio_tools/domain/legacy_algorithm_models.dart';
import '../plans/practice_plan_providers.dart';
import '../player/practice_resume_providers.dart';
import '../recordings/practice_recording_providers.dart';
import 'presentation/song_collection_picker.dart';
import 'presentation/song_metrics.dart';
import 'domain/song_progress.dart';
import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../../media/adapters/online_video_links.dart';
import '../recordings/presentation/practice_recording_list.dart';
import '../segments/practice_segment_providers.dart';
import '../segments/presentation/practice_segment_card.dart';
import '../segments/presentation/practice_segment_editor_sheet.dart';
import '../segments/presentation/practice_segment_note.dart';
import 'presentation/source_artwork.dart';
import 'practice_source_providers.dart';

class PracticeSourceDetailScreen extends ConsumerWidget {
  const PracticeSourceDetailScreen({required this.sourceId, super.key});

  final String sourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(practiceSourceByIdProvider(sourceId));
    return source.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => const _SourceUnavailableView(
        title: '无法读取练习内容',
        message: '请返回练习库后重试。',
      ),
      data: (source) {
        if (source == null) {
          return const _SourceUnavailableView(
            title: '练习内容不存在',
            message: '它可能已经从练习库中删除。',
          );
        }
        return _SourceDetailView(source: source);
      },
    );
  }
}

class _SourceDetailView extends ConsumerWidget {
  const _SourceDetailView({required this.source});

  final PracticeSource source;

  bool get _canPracticeInline => source.canPracticeInApp;
  bool get _canAnalyse =>
      source.platform == SourcePlatform.local &&
      _canPracticeInline &&
      (kDebugMode && Platform.isAndroid);

  Future<void> _openOriginal(BuildContext context, WidgetRef ref) async {
    try {
      final opened = await ref.read(sourceLauncherProvider).open(source);
      if (!context.mounted) return;
      if (!opened) _showMessage(context, '暂时无法打开原内容');
    } on Object {
      if (context.mounted) _showMessage(context, '打开失败，请检查系统中的可用应用');
    }
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final requestedTitle = await showDialog<String>(
      context: context,
      builder: (context) => _RenameSourceDialog(initialTitle: source.title),
    );
    if (requestedTitle == null || !context.mounted) return;

    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .rename(source, requestedTitle);
      ref.invalidate(practiceSourceByIdProvider(source.id));
      if (context.mounted) _showMessage(context, '已更新练习名称');
    } on FormatException catch (error) {
      if (context.mounted) _showMessage(context, error.message);
    } on Object {
      if (context.mounted) _showMessage(context, '重命名失败，请稍后重试');
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除练习内容？'),
        content: Text(
          source.platform == SourcePlatform.local
              ? '「${source.title}」、其练习片段和 MelPal 保存的视频副本将从本机移除。'
              : '「${source.title}」及其练习片段将从本机移除。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('source_detail_confirm_delete'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(practiceLibraryServiceProvider).delete(source);
      if (context.mounted) context.go('/library');
    } on Object {
      if (context.mounted) _showMessage(context, '删除失败，请稍后重试');
    }
  }

  Future<void> _setCompleted(
    BuildContext context,
    WidgetRef ref,
    bool completed,
  ) async {
    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .setCompleted(source, completed);
      ref.invalidate(practiceSourceByIdProvider(source.id));
      ref.invalidate(practiceSourcesProvider);
      if (context.mounted) {
        _showMessage(context, completed ? '已标记为完成' : '已移回待练');
      }
    } on Object {
      if (context.mounted) _showMessage(context, '更新完成状态失败，请稍后重试');
    }
  }

  Future<void> _refreshMetadata(BuildContext context, WidgetRef ref) async {
    try {
      final changed = await ref
          .read(practiceLibraryServiceProvider)
          .refreshMetadata(source);
      ref.invalidate(practiceSourceByIdProvider(source.id));
      ref.invalidate(practiceSourcesProvider);
      if (context.mounted) {
        _showMessage(context, changed ? '已更新来源标题和封面' : '来源信息已是最新，或平台暂未提供公开封面');
      }
    } on Object {
      if (context.mounted) _showMessage(context, '刷新来源信息失败，请稍后重试');
    }
  }

  Future<void> _editSourceNote(BuildContext context, WidgetRef ref) async {
    final requestedNote = await showDialog<String>(
      context: context,
      builder: (context) => _SourceNoteDialog(initialNote: source.note),
    );
    if (requestedNote == null || !context.mounted) return;

    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .updateNote(source, requestedNote);
      ref.invalidate(practiceSourceByIdProvider(source.id));
      ref.invalidate(practiceSourcesProvider);
      if (context.mounted) {
        _showMessage(
          context,
          requestedNote.trim().isEmpty ? '已清空曲目笔记' : '已保存曲目笔记',
        );
      }
    } on FormatException catch (error) {
      if (context.mounted) _showMessage(context, error.message);
    } on Object {
      if (context.mounted) _showMessage(context, '保存曲目笔记失败，请稍后重试');
    }
  }

  Future<void> _exportNotes(
    BuildContext context,
    WidgetRef ref,
    List<PracticeSegment> segments,
  ) async {
    final service = ref.read(practiceNotesExportServiceProvider);
    if (!service.hasExportableNotes(source, segments)) {
      _showMessage(context, '请先添加曲目笔记或片段笔记');
      return;
    }

    final notedSegmentCount = segments
        .where((segment) => segment.note?.trim().isNotEmpty == true)
        .length;
    final action = await showModalBottomSheet<_NoteExportAction>(
      context: context,
      showDragHandle: true,
      builder: (context) => _NoteExportSheet(
        hasSourceNote: source.note?.trim().isNotEmpty == true,
        notedSegmentCount: notedSegmentCount,
      ),
    );
    if (action == null || !context.mounted) return;

    final export = service.build(source: source, segments: segments);
    switch (action) {
      case _NoteExportAction.share:
        final result = await ref
            .read(textShareGatewayProvider)
            .share(subject: export.subject, text: export.markdown);
        if (!context.mounted) return;
        if (result == TextShareResult.opened) {
          _showMessage(context, '已打开系统分享面板');
        } else {
          await Clipboard.setData(ClipboardData(text: export.markdown));
          if (context.mounted) {
            _showMessage(context, '系统分享不可用，已复制 Markdown');
          }
        }
      case _NoteExportAction.copy:
        await Clipboard.setData(ClipboardData(text: export.markdown));
        if (context.mounted) _showMessage(context, '练习笔记已复制为 Markdown');
    }
  }

  Future<void> _editSegment(
    BuildContext context,
    WidgetRef ref,
    PracticeSegment segment,
  ) async {
    final value = await showPracticeSegmentEditorSheet(
      context: context,
      mode: PracticeSegmentEditorMode.edit,
      initialValue: PracticeSegmentEditorResult(
        title: segment.title,
        start: segment.start,
        end: segment.end,
        note: segment.note,
        preferredSpeed: segment.preferredSpeed,
      ),
    );
    if (value == null || !context.mounted) return;

    try {
      await ref
          .read(practiceSegmentServiceProvider)
          .update(
            segment,
            title: value.title,
            start: value.start,
            end: value.end,
            note: value.note,
            preferredSpeed: value.preferredSpeed,
            sourceDuration: source.duration,
          );
      if (context.mounted) _showMessage(context, '已更新「${value.title}」');
    } on FormatException catch (error) {
      if (context.mounted) _showMessage(context, error.message);
    } on Object {
      if (context.mounted) _showMessage(context, '更新片段失败，请稍后重试');
    }
  }

  Future<void> _deleteSegment(
    BuildContext context,
    WidgetRef ref,
    PracticeSegment segment,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除练习片段？'),
        content: Text('「${segment.title}」将从这个练习中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('source_detail_confirm_delete_segment'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(practiceSegmentServiceProvider).delete(segment);
      if (context.mounted) _showMessage(context, '已删除「${segment.title}」');
    } on Object {
      if (context.mounted) _showMessage(context, '删除片段失败，请稍后重试');
    }
  }

  void _start(BuildContext context, WidgetRef ref, {bool audio = false}) {
    final saved = ref.read(practiceResumeProvider).asData?.value;
    context.push(
      '/practice/${Uri.encodeComponent(source.id)}${audio ? '?tool=audio' : ''}',
      extra: saved?.sourceId == source.id ? saved?.encode() : null,
    );
  }

  Future<void> _panel(
    BuildContext context,
    WidgetRef ref, {
    SongMetric? metric,
  }) async {
    if (metric == SongMetric.chords) {
      if (_canAnalyse) {
        _start(context, ref, audio: true);
      } else if (source.platform == SourcePlatform.local) {
        _showMessage(context, '当前版本暂未开放本地视频分析。');
      } else {
        _showMessage(context, '扒谱与分轨仅支持已导入的本地视频。');
      }
      return;
    }
    void startFromPanel() {
      if (context.mounted) _start(context, ref);
    }

    // Read again inside the sheet so edits and deletes are reflected in place.
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: const Color(0xff171523),
      showDragHandle: true,
      builder: (sheet) => Theme(
        data: PracticeColors.theme(sheet),
        child: SafeArea(
          child: Consumer(
            builder: (context, ref, _) {
              final updated =
                  ref
                      .watch(practiceSourceByIdProvider(source.id))
                      .asData
                      ?.value ??
                  source;
              final current = _SourceDetailView(source: updated);
              final segments = ref.watch(practiceSegmentsProvider(source.id));
              final rows = segments.asData?.value;
              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .82,
                ),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                  children: [
                    if (metric == null) ...[
                      if (updated.thumbnailUri != null)
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: SourceArtwork(
                            platform: updated.platform,
                            thumbnailUri: updated.thumbnailUri,
                            borderRadius: 22,
                          ),
                        ),
                      const SizedBox(height: 10),
                      _SourceInformationCard(source: updated),
                      if (updated.platform == SourcePlatform.local)
                        const Padding(
                          padding: EdgeInsets.all(14),
                          child: Text('视频副本保存在应用私有目录，删除曲目时会一并清理。'),
                        ),
                    ],
                    if (metric == SongMetric.notes) ...[
                      _SourceNoteCard(
                        source: updated,
                        onEdit: () => current._editSourceNote(context, ref),
                        onExport: rows == null
                            ? null
                            : () => current._exportNotes(context, ref, rows),
                      ),
                      for (final item in rows ?? const <PracticeSegment>[])
                        if (item.note?.trim().isNotEmpty == true)
                          ListTile(
                            title: Text(item.title),
                            subtitle: Text(item.note!),
                            trailing: const Icon(Icons.edit_outlined),
                            onTap: () =>
                                editPracticeSegmentNote(context, ref, item),
                          ),
                    ],
                    if (metric == SongMetric.segments) ...[
                      Text(
                        '曲目片段',
                        style: practiceText(20, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 14),
                      segments.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (_, _) => const Text('暂时无法读取练习片段'),
                        data: (items) => _SegmentList(
                          items: items,
                          canPracticeInline: _canPracticeInline,
                          onOpen: (segment) {
                            final location = Uri(
                              path:
                                  '/practice/${Uri.encodeComponent(source.id)}',
                              queryParameters: {'segmentId': segment.id},
                            );
                            final router = GoRouter.of(context);
                            Navigator.pop(sheet);
                            router.push(location.toString());
                          },
                          onEdit: (s) => current._editSegment(context, ref, s),
                          onDelete: (s) =>
                              current._deleteSegment(context, ref, s),
                        ),
                      ),
                      if (_canPracticeInline && rows?.isEmpty == true)
                        FilledButton(
                          onPressed: () {
                            Navigator.pop(sheet);
                            startFromPanel();
                          },
                          child: const Text('开始练习'),
                        ),
                    ],
                    if (metric == SongMetric.recordings) ...[
                      Text(
                        '练习录音',
                        style: practiceText(20, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      PracticeRecordingList(
                        sourceId: source.id,
                        onOpenPerformance: (id) {
                          final router = GoRouter.of(context);
                          Navigator.pop(sheet);
                          router.push(
                            Uri(
                              path: '/performance/review',
                              queryParameters: {'takeId': id},
                            ).toString(),
                          );
                        },
                        segments: rows ?? const [],
                        canStartPractice: _canPracticeInline,
                        onStartPractice: _canPracticeInline
                            ? () {
                                Navigator.pop(sheet);
                                startFromPanel();
                              }
                            : null,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segments = ref
        .watch(practiceSegmentsProvider(source.id))
        .asData
        ?.value;
    final notes =
        (source.note?.trim().isNotEmpty == true ? 1 : 0) +
        (segments?.where((s) => s.note?.trim().isNotEmpty == true).length ?? 0);
    final recordings =
        ref
            .watch(practiceRecordingsForSourceProvider(source.id))
            .asData
            ?.value ??
        const [];
    final local = source.platform == SourcePlatform.local;
    final performance =
        kDebugMode &&
        Platform.isAndroid &&
        local &&
        source.kind == SourceKind.video;
    final showStart = _canPracticeInline || source.instagramPreview != null;
    final progress =
        ref.watch(songProgressProvider)[source.id] ?? const SongProgress();
    final results = local
        ? ref
                  .watch(algorithmTasksProvider)
                  .asData
                  ?.value
                  .where(
                    (t) =>
                        t.linkedSourceId == source.id &&
                        t.operation == AlgorithmOperation.chords &&
                        t.mediaBindingJson != null &&
                        t.resultJson != null &&
                        t.state == AlgorithmTaskState.completed,
                  )
                  .length ??
              0
        : 0;
    final plans =
        ref
            .watch(practicePlansProvider)
            .asData
            ?.value
            .where((p) => p.sourceId == source.id) ??
        const <PracticePlan>[];
    final today = ref.watch(currentCalendarDateProvider);
    final next = _nextPractice(plans, today);
    void addPlan() => context.push(
      Uri(
        path: '/plans/quick',
        queryParameters: {'sourceId': source.id},
      ).toString(),
    );
    void stage(String path) => context.push(
      Uri(
        path: '/performance/$path',
        queryParameters: {'sourceId': source.id},
      ).toString(),
    );
    return PracticePage(
      scene: PracticeScene.detail,
      darkHeader: false,
      maxWidth: 460,
      footer: PracticeSurface(
        radius: 30,
        color: const Color(0xde101117),
        borderColor: Colors.transparent,
        onTap: next == null
            ? addPlan
            : () => context.push(
                '/plans/${Uri.encodeComponent(next.plan.id)}/edit',
              ),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 20,
                color: PracticeColors.paper,
              ),
              const SizedBox(width: 8),
              Text('下次练习', style: practiceText(14)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  next == null
                      ? '安排练习'
                      : _planSummary(next.plan, next.day, today),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: practiceText(13, color: PracticeColors.subtle),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: PracticeColors.paper,
              ),
            ],
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            '曲目详情',
            dark: false,
            trailing: [
              PopupMenuButton<_DetailAction>(
                tooltip: '更多操作',
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: PracticeColors.ink,
                ),
                style: IconButton.styleFrom(
                  side: const BorderSide(color: PracticeColors.lightOutline),
                  fixedSize: const Size.square(44),
                ),
                onSelected: (action) {
                  switch (action) {
                    case _DetailAction.toggleCompleted:
                      _setCompleted(context, ref, !source.isCompleted);
                    case _DetailAction.refreshMetadata:
                      _refreshMetadata(context, ref);
                    case _DetailAction.rename:
                      _rename(context, ref);
                    case _DetailAction.delete:
                      _delete(context, ref);
                    case _DetailAction.info:
                      _panel(context, ref);
                    case _DetailAction.folder:
                      addSongToFolder(context, ref, source.id);
                    case _DetailAction.takes:
                      stage('takes');
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('source_detail_toggle_completed'),
                    value: _DetailAction.toggleCompleted,
                    child: Text(source.isCompleted ? '移回待练' : '标记为完成'),
                  ),
                  const PopupMenuItem(
                    value: _DetailAction.folder,
                    child: Text('加入曲集'),
                  ),
                  const PopupMenuItem(
                    value: _DetailAction.info,
                    child: Text('来源信息'),
                  ),
                  if (performance)
                    const PopupMenuItem(
                      key: Key('source_detail_performance_takes'),
                      value: _DetailAction.takes,
                      child: Text('演奏录音'),
                    ),
                  if (!local)
                    const PopupMenuItem(
                      key: Key('source_detail_refresh_metadata'),
                      value: _DetailAction.refreshMetadata,
                      child: Text('刷新标题和封面'),
                    ),
                  const PopupMenuItem(
                    value: _DetailAction.rename,
                    child: Text('重命名'),
                  ),
                  const PopupMenuItem(
                    value: _DetailAction.delete,
                    child: Text('删除'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          PracticeSurface(
            gradient: PracticeColors.cardGradient,
            borderColor: const Color(0x40c2b1eb),
            radius: 28,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        source.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: practiceText(22, weight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      progress.status(source),
                      key: const Key('source_detail_completion_status'),
                      style: practiceText(12, color: PracticeColors.subtle),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.music_note_rounded,
                      color: PracticeColors.lime,
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () => _panel(context, ref),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: SongMotif(),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    if (showStart) ...[
                      Expanded(
                        flex: 11,
                        child: PracticePill(
                          _canPracticeInline
                              ? (progress.started ? '继续练习' : '开始练习')
                              : '预览帖子',
                          () => _start(context, ref),
                          key: const Key('source_detail_start_practice'),
                          color: const Color(0xff3c2b93),
                          icon: Icons.play_arrow_outlined,
                          padding: 6,
                          border: Colors.transparent,
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Expanded(
                      flex: 10,
                      child: PracticePill(
                        '加入计划',
                        addPlan,
                        key: const Key('source_detail_add_to_plan'),
                        icon: Icons.add_rounded,
                        height: 36,
                        padding: 6,
                        color: Colors.transparent,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      flex: 10,
                      child: performance
                          ? PracticePill(
                              '去演奏',
                              () => stage('prepare'),
                              key: const Key('source_detail_performance'),
                              icon: Icons.headphones_outlined,
                              height: 36,
                              padding: 6,
                              color: Colors.transparent,
                            )
                          : PracticePill(
                              local ? '来源信息' : '打开原文',
                              local
                                  ? () => _panel(context, ref)
                                  : () => _openOriginal(context, ref),
                              icon: local ? Icons.info_outline : Icons.link,
                              height: 36,
                              padding: 6,
                              color: Colors.transparent,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('练习记录', style: practiceText(20, weight: FontWeight.bold)),
          const SizedBox(height: 14),
          SongMetrics(
            notes: notes,
            segments: segments?.length ?? 0,
            recordings: recordings.length,
            recordingTime: recordings.fold(
              Duration.zero,
              (total, r) => total + r.duration,
            ),
            chords: results,
            canAnalyse: _canAnalyse,
            localVideo: local,
            onSelect: (m) => _panel(context, ref, metric: m),
          ),
        ],
      ),
    );
  }
}

({PracticePlan plan, CalendarDate day})? _nextPractice(
  Iterable<PracticePlan> plans,
  CalendarDate today,
) {
  ({PracticePlan plan, CalendarDate day})? best;
  for (final plan in plans) {
    final begin = plan.startDate > today ? plan.startDate : today;
    for (var i = 0; i < 7; i++) {
      final d = CalendarDate(begin.year, begin.month, begin.day).addDays(i);
      if (d > plan.endDate) break;
      if (!plan.isScheduledOn(d)) continue;
      if (best == null || d < best.day) best = (plan: plan, day: d);
      break;
    }
  }
  return best;
}

String _planSummary(PracticePlan plan, CalendarDate day, CalendarDate today) {
  final date = day == today
      ? '今天'
      : '${day.month}月${day.day}日 周${'一二三四五六日'[day.weekday - 1]}';
  final target = plan.goal.targetDuration;
  return '$date · ${target == null ? '${plan.goal.targetLoops} 遍' : '${target.inMinutes} 分钟'}';
}

class _RenameSourceDialog extends StatefulWidget {
  const _RenameSourceDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameSourceDialog> createState() => _RenameSourceDialogState();
}

class _RenameSourceDialogState extends State<_RenameSourceDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('重命名练习'),
      content: TextField(
        key: const Key('source_detail_rename_field'),
        controller: _controller,
        autofocus: true,
        maxLength: 300,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          labelText: '练习名称',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

class _SourceNoteDialog extends StatefulWidget {
  const _SourceNoteDialog({this.initialNote});

  final String? initialNote;

  @override
  State<_SourceNoteDialog> createState() => _SourceNoteDialogState();
}

class _SourceNoteDialogState extends State<_SourceNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.initialNote == null ? '添加曲目笔记' : '编辑曲目笔记'),
      content: SizedBox(
        width: 520,
        child: TextField(
          key: const Key('source_note_field'),
          controller: _controller,
          autofocus: true,
          minLines: 6,
          maxLines: 12,
          maxLength: 4000,
          maxLengthEnforcement: MaxLengthEnforcement.enforced,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: '例如：本周先稳定右手节奏；副歌换把时保持手腕放松……',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        if (widget.initialNote != null)
          TextButton(
            key: const Key('source_note_clear'),
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('清空'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('source_note_save'),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _SegmentList extends StatelessWidget {
  const _SegmentList({
    required this.items,
    required this.canPracticeInline,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final List<PracticeSegment> items;
  final bool canPracticeInline;
  final ValueChanged<PracticeSegment> onOpen;
  final ValueChanged<PracticeSegment> onEdit;
  final ValueChanged<PracticeSegment> onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            canPracticeInline
                ? '还没有保存片段。开始练习后设置 A、B 点，即可将常练区间保存到这里。'
                : '此来源尚无练习片段。',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
          ),
        ),
      );
    }

    return Column(
      children: items
          .map(
            (segment) => PracticeSegmentCard(
              cardKey: ValueKey('source_detail_segment_${segment.id}'),
              segment: segment,
              onOpen: canPracticeInline ? () => onOpen(segment) : null,
              onAddToPlan: () {
                final sourceId = Uri.encodeQueryComponent(segment.sourceId);
                final segmentId = Uri.encodeQueryComponent(segment.id);
                context.push(
                  '/plans/quick?sourceId=$sourceId&segmentId=$segmentId',
                );
              },
              onEdit: () => onEdit(segment),
              onDelete: () => onDelete(segment),
            ),
          )
          .toList(growable: false),
    );
  }
}

class _SourceUnavailableView extends StatelessWidget {
  const _SourceUnavailableView({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('练习详情')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.find_in_page_outlined, size: 48),
              const SizedBox(height: 16),
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => context.go('/library'),
                child: const Text('返回练习库'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceInformationCard extends StatelessWidget {
  const _SourceInformationCard({required this.source});

  final PracticeSource source;

  @override
  Widget build(BuildContext context) {
    final uri = source.canonicalUri;
    final externalUri = source.platform == SourcePlatform.local ? null : uri;
    return Card(
      key: const Key('source_detail_information'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '来源信息',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            _InformationRow(
              label: '平台',
              value: _platformLabel(source.platform),
            ),
            if (externalUri != null)
              _InformationRow(label: '域名', value: externalUri.host),
            if (source.externalId case final externalId?)
              _InformationRow(label: '内容 ID', value: externalId),
            if (source.duration case final duration?
                when duration > Duration.zero)
              _InformationRow(label: '时长', value: _formatDuration(duration)),
            _InformationRow(
              label: '添加时间',
              value: _formatDateTime(source.createdAt),
            ),
            if (externalUri != null) ...[
              const Divider(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      externalUri.toString(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('source_detail_copy_url'),
                    tooltip: '复制链接',
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: externalUri.toString()),
                      );
                      if (context.mounted) _showMessage(context, '链接已复制');
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SourceNoteCard extends StatelessWidget {
  const _SourceNoteCard({
    required this.source,
    required this.onEdit,
    required this.onExport,
  });

  final PracticeSource source;
  final VoidCallback onEdit;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final note = source.note;
    return Card(
      key: const Key('source_detail_note'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '曲目笔记',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  key: const Key('source_note_export'),
                  tooltip: '导出笔记',
                  onPressed: onExport,
                  icon: const Icon(Icons.ios_share_rounded),
                ),
                TextButton.icon(
                  key: const Key('source_note_edit'),
                  onPressed: onEdit,
                  icon: Icon(
                    note == null ? Icons.add_rounded : Icons.edit_outlined,
                  ),
                  label: Text(note == null ? '添加' : '编辑'),
                ),
              ],
            ),
            if (note != null)
              SelectableText(
                note,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(height: 1.55),
              )
            else
              Text(
                '记录整首曲目的练习目标、演奏要点或下一次需要继续处理的问题。',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
              ),
            const SizedBox(height: 8),
            Text(
              '片段的局部笔记会显示在下方对应的 A-B 片段中。',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteExportSheet extends StatelessWidget {
  const _NoteExportSheet({
    required this.hasSourceNote,
    required this.notedSegmentCount,
  });

  final bool hasSourceNote;
  final int notedSegmentCount;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final included = <String>[
      if (hasSourceNote) '曲目总体笔记',
      if (notedSegmentCount > 0) '$notedSegmentCount 个片段笔记',
    ].join('和');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '导出练习笔记',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              '将 $included 整理为 Markdown，并保留片段区间和建议倍速。',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('source_note_export_share'),
              onPressed: () => Navigator.pop(context, _NoteExportAction.share),
              icon: const Icon(Icons.share_rounded),
              label: const Text('使用系统分享'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('source_note_export_copy'),
              onPressed: () => Navigator.pop(context, _NoteExportAction.copy),
              icon: const Icon(Icons.content_copy_rounded),
              label: const Text('复制 Markdown'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InformationRow extends StatelessWidget {
  const _InformationRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

enum _DetailAction {
  toggleCompleted,
  refreshMetadata,
  rename,
  delete,
  folder,
  info,
  takes,
}

enum _NoteExportAction { share, copy }

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _platformLabel(SourcePlatform platform) {
  return switch (platform) {
    SourcePlatform.local => '本地视频',
    SourcePlatform.youtube => 'YouTube',
    SourcePlatform.bilibili => 'Bilibili',
    SourcePlatform.douyin => '抖音',
    SourcePlatform.instagram => 'Instagram',
    SourcePlatform.xiaohongshu => '小红书',
    SourcePlatform.genericWeb => '网页链接',
  };
}

String _formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour:$minute';
}
