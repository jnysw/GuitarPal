import 'package:flutter/material.dart';

import 'presentation/stage_glass.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/practice_recording/practice_recording.dart';
import '../recordings/practice_recording_providers.dart';
import 'domain/performance_take.dart';
import 'domain/performance_comparison.dart';
import 'performance_take_providers.dart';
import 'performance_dialog.dart';

final performanceDraftsProvider = FutureProvider.autoDispose
    .family<List<PerformanceTake>, String>(
      (ref, sourceId) => ref.watch(performanceTakeStoreProvider).list(sourceId),
    );

class PerformanceTakesScreen extends ConsumerStatefulWidget {
  const PerformanceTakesScreen({super.key, required this.sourceId});
  final String sourceId;
  @override
  ConsumerState<PerformanceTakesScreen> createState() =>
      _PerformanceTakesState();
}

class _PerformanceTakesState extends ConsumerState<PerformanceTakesScreen> {
  String get sourceId => widget.sourceId;
  bool _selecting = false;
  final _selected = <String>{};
  final _deleting = <String>{};

  Future<void> _refresh() async {
    try {
      await Future.wait<Object?>([
        ref.refresh(performanceDraftsProvider(sourceId).future),
        ref.refresh(practiceRecordingsForSourceProvider(sourceId).future),
      ]);
    } on Object {
      // Async provider errors remain visible with an explicit retry action.
    }
  }

  Future<void> _compare(List<PracticeRecording> items) async {
    final chosen = _chosen(items);
    if (chosen.length != 2 || _incompatible(chosen) != null) return;
    await context.push(
      Uri(
        path: '/performance/compare',
        queryParameters: {
          'sourceId': sourceId,
          'firstId': chosen[0].id,
          'secondId': chosen[1].id,
        },
      ).toString(),
    );
    if (mounted) {
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    }
  }

  Future<void> _open(BuildContext context, WidgetRef ref, String id) async {
    await context.push(
      Uri(
        path: '/performance/review',
        queryParameters: {'takeId': id},
      ).toString(),
    );
    if (context.mounted) ref.invalidate(performanceDraftsProvider(sourceId));
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    String id, {
    PerformanceTake? draft,
    PracticeRecording? saved,
  }) async {
    if (!_deleting.add(id)) return;
    try {
      final yes = await showPerformanceDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('删除这条演奏录音？'),
          content: const Text('将删除本地原始录音及其信息，不影响伴奏或其它演奏。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (yes != true || !context.mounted) return;
      final service = ref.read(performanceTakeServiceProvider);
      final audio = ref.read(practiceAudioRecorderProvider);
      final repository = ref.read(practiceRecordingRepositoryProvider);
      try {
        if (draft != null) {
          await service.discard(draft);
        } else if (saved != null) {
          await audio.deleteRecording(saved.filePath);
          await repository.delete(id);
        }
        if (context.mounted) {
          ref.invalidate(performanceDraftsProvider(sourceId));
        }
      } on Object {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('删除未完成，请重试')));
        }
      }
    } finally {
      _deleting.remove(id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(practiceRecordingsForSourceProvider(sourceId));
    final drafts = ref.watch(performanceDraftsProvider(sourceId));
    final items =
        saved.asData?.value
            .where((r) => r.kind == PracticeRecordingKind.performanceTake)
            .toList() ??
        [];
    final pending =
        (saved.asData != null ? drafts.asData?.value : null)
            ?.where((t) => !items.any((r) => r.id == t.id))
            .toList() ??
        [];
    final busy = saved.isLoading || drafts.isLoading;
    final failed = saved.hasError || drafts.hasError;
    final empty = items.isEmpty && pending.isEmpty;
    final chosen = _chosen(items);
    final error = _incompatible(chosen);

    void toggleSelection() => setState(() {
      _selecting = !_selecting;
      _selected.clear();
    });

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _selecting) toggleSelection();
      },
      child: GlassPage(
        appBar: AppBar(
          title: Text(_selecting ? '选择两条录音' : '演奏录音'),
          actions: [
            if (_selecting)
              TextButton(onPressed: toggleSelection, child: const Text('取消')),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                  children: [
                    if (busy) const LinearProgressIndicator(),
                    if (failed)
                      GlassPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const GlassCopy('部分录音暂时无法读取', heading: true),
                            const GlassCopy('列表可能不完整，重新加载后再管理录音。'),
                            TextButton.icon(
                              key: const Key('performance_takes_retry'),
                              onPressed: _refresh,
                              icon: const Icon(Icons.refresh),
                              label: const Text('重新加载'),
                            ),
                          ],
                        ),
                      ),
                    if (!busy && !failed && empty)
                      GlassPanel(
                        child: Column(
                          children: [
                            const SizedBox(height: 20),
                            Image.asset(
                              'assets/practice/stage-player.png',
                              height: 170,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(height: 20),
                            const GlassCopy(
                              '还没有演奏录音',
                              heading: true,
                              center: true,
                            ),
                            const SizedBox(height: 6),
                            const GlassCopy('准备好伴奏，到舞台录下第一遍演奏。', center: true),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    if (!empty && !_selecting)
                      const GlassCopy('同一首歌，不同时间的你', heading: true),
                    if (!_selecting && items.length >= 2) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: const Key('performance_compare_select'),
                        onPressed: toggleSelection,
                        icon: const Icon(Icons.compare_arrows_rounded),
                        label: const Text('对比两次演奏'),
                      ),
                    ],
                    if (!_selecting && pending.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      GlassCopy('待处理  ·  ${pending.length}', heading: true),
                      for (final t in pending) ...[
                        const SizedBox(height: 10),
                        GlassRow(
                          t.trial ? '麦克风试录草稿' : t.draftTitle ?? '未保存的演奏草稿',
                          detail:
                              '${_date(t.createdAt)}  ·  ${t.durationMs > 0 ? _duration(t.durationMs) : '待恢复'}',
                          onTap: () => _open(context, ref, t.id),
                          trailing: IconButton(
                            tooltip: '删除草稿',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () =>
                                _delete(context, ref, t.id, draft: t),
                          ),
                        ),
                      ],
                    ],
                    if (_selecting) ...[
                      const GlassCopy('选择两次已保存的演奏。较早的一次标为 A，较晚的一次标为 B。'),
                      const SizedBox(height: 8),
                      if (error != null) GlassCopy(error, error: true),
                    ],
                    if (items.isNotEmpty) ...[
                      if (!_selecting) ...[
                        const SizedBox(height: 20),
                        GlassCopy('已保存  ·  ${items.length}', heading: true),
                      ],
                      for (final item in items) ...[
                        const SizedBox(height: 10),
                        _recording(item, items, chosen),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            if (_selecting || (!failed && !busy))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _selecting
                    ? FilledButton(
                        key: const Key('performance_compare_open'),
                        onPressed: chosen.length == 2 && error == null
                            ? () => _compare(items)
                            : null,
                        child: Text('开始对比（${chosen.length}/2）'),
                      )
                    : FilledButton(
                        key: const Key('performance_takes_prepare'),
                        onPressed: () async {
                          await context.push(
                            Uri(
                              path: '/performance/prepare',
                              queryParameters: {'sourceId': sourceId},
                            ).toString(),
                          );
                          if (mounted) await _refresh();
                        },
                        child: Text(empty ? '去准备伴奏' : '再录一遍'),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  List<PracticeRecording> _chosen(List<PracticeRecording> items) =>
      items.where((r) => _selected.contains(r.id)).toList()..sort((a, b) {
        final order = a.recordedAt.compareTo(b.recordedAt);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });

  String? _incompatible(List<PracticeRecording> chosen) {
    if (chosen.length != 2) return null;
    try {
      PerformanceComparison(
        PerformanceComparisonEntry.fromRecording(chosen.first),
        PerformanceComparisonEntry.fromRecording(chosen.last),
      );
      return null;
    } on FormatException catch (error) {
      return error.message;
    } on Object {
      return '录音信息不完整，请换一条录音。';
    }
  }

  Widget _recording(
    PracticeRecording r,
    List<PracticeRecording> items,
    List<PracticeRecording> chosen,
  ) {
    final index = chosen.indexWhere((s) => r.id == s.id);
    final selected = index >= 0;
    final locked = _selecting && !selected && chosen.length == 2;
    return Opacity(
      opacity: locked ? .55 : 1,
      child: GlassRow(
        r.title,
        key: Key(
          _selecting
              ? 'performance_select_${r.id}'
              : 'performance_review_${r.id}',
        ),
        selected: selected,
        detail:
            '${_date(r.recordedAt)}  ·  ${_duration(r.duration.inMilliseconds)}  ·  ${r.referenceSpeed.toStringAsFixed(2)}×',
        onTap: locked
            ? null
            : () {
                if (!_selecting) {
                  _open(context, ref, r.id);
                  return;
                }
                setState(() {
                  _selected.removeWhere((id) => !items.any((s) => s.id == id));
                  if (selected) {
                    _selected.remove(r.id);
                  } else if (_selected.length < 2) {
                    _selected.add(r.id);
                  }
                });
              },
        trailing: _selecting
            ? selected
                  ? CircleAvatar(
                      backgroundColor: StageGlass.lime,
                      foregroundColor: StageGlass.ink,
                      radius: 18,
                      child: Text(index == 0 ? 'A' : 'B'),
                    )
                  : const Icon(Icons.radio_button_unchecked)
            : IconButton(
                tooltip: '删除演奏录音',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => _delete(context, ref, r.id, saved: r),
              ),
      ),
    );
  }
}

String _duration(int ms) =>
    '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';

String _date(DateTime date) {
  final d = date.toLocal();
  return '${d.year}/${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
