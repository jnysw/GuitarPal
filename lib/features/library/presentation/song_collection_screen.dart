import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../data/song_collections.dart';
import '../domain/song_progress.dart';
import '../practice_source_providers.dart';
import 'library_scroll.dart';
import 'library_song_tile.dart';
import 'song_collection_picker.dart';

Future<void> openSongCollection(BuildContext context, {String? id}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => SongCollectionScreen(id: id)),
    );

class SongCollectionScreen extends ConsumerStatefulWidget {
  const SongCollectionScreen({super.key, this.id});

  /// Null selects the recoverable archive.
  final String? id;
  @override
  ConsumerState<SongCollectionScreen> createState() =>
      _SongCollectionScreenState();
}

class _SongCollectionScreenState extends ConsumerState<SongCollectionScreen> {
  final _chosen = <String>{};
  bool _busy = false;
  bool get _archive => widget.id == null;

  Future<void> _apply(
    Future<void> Function(SongCollectionStore) update,
    String message,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await changeFolder(
      context,
      () => update(ref.read(songCollectionStoreProvider)),
      message: message,
    );
    if (mounted) {
      setState(() {
        if (ok) _chosen.clear();
        _busy = false;
      });
    }
  }

  Future<void> _delete(SongFolder folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除曲集？'),
        content: Text('仅删除「${folder.name}」这个曲集，曲目、片段和录音都会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除曲集'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final success = await changeFolder(
      context,
      () => ref.read(songCollectionStoreProvider).delete(folder.id),
    );
    if (mounted && success) Navigator.pop(context);
  }

  Future<void> _add(SongFolder folder, List<PracticeSource> sources) async {
    final choices = sources
        .where((s) => !folder.sourceIds.contains(s.id))
        .toList();
    final selected = <String>{};
    final save = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .66,
            child: Column(
              children: [
                ListTile(
                  title: const Text('添加曲目'),
                  trailing: TextButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, true),
                    child: Text('添加 (${selected.length})'),
                  ),
                ),
                Expanded(
                  child: choices.isEmpty
                      ? const Center(child: Text('暂无其他可添加的曲目'))
                      : ListView.builder(
                          itemCount: choices.length,
                          itemBuilder: (_, index) {
                            final song = choices[index];
                            return CheckboxListTile(
                              title: Text(song.title),
                              value: selected.contains(song.id),
                              onChanged: (v) => setSheetState(() {
                                if (v == true) {
                                  selected.add(song.id);
                                } else {
                                  selected.remove(song.id);
                                }
                              }),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || save != true) return;
    await _apply((store) => store.add(folder.id, selected), '已加入曲集');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(songCollectionsProvider);
    final folders = state.asData?.value ?? const SongFolders();
    final progress = ref.watch(songProgressProvider);
    final songs = ref.watch(practiceSourcesProvider).asData?.value ?? const [];
    final folder = folders.byId(widget.id);
    final available = songs
        .where((s) => !folders.archived.contains(s.id))
        .toList();
    final items = _archive
        ? songs.where((s) => folders.archived.contains(s.id)).toList()
        : available
              .where((s) => folder?.sourceIds.contains(s.id) == true)
              .toList();
    final ids = items.map((e) => e.id).toSet();
    final selected = ids.intersection(_chosen);
    final all = selected.length == items.length;
    final canAct = !_busy && selected.isNotEmpty;
    return LibraryScroll(
      scene: PracticeScene.shelves,
      bottomInset: 224,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(
            _archive ? '已归档' : '曲集管理',
            dark: false,
            trailing: [
              PracticePill(
                '完成',
                () => Navigator.pop(context),
                foreground: PracticeColors.ink,
                color: const Color(0x80fcfcfc),
                height: 36,
                padding: 16,
              ),
            ],
          ),
          const SizedBox(height: 20),
          PracticeSurface(
            gradient: PracticeColors.cardGradient,
            radius: 32,
            borderColor: Colors.transparent,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('我的曲集', style: practiceText(13)),
                    const Spacer(),
                    if (folder != null)
                      PopupMenuButton<String>(
                        tooltip: '曲集操作',
                        icon: const Icon(
                          Icons.more_horiz_rounded,
                          color: PracticeColors.paper,
                        ),
                        onSelected: (op) {
                          if (op == 'rename') {
                            editFolderName(context, folder: folder);
                          }
                          if (op == 'delete') _delete(folder);
                          if (op == 'add') _add(folder, available);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'add', child: Text('添加曲目')),
                          PopupMenuItem(value: 'rename', child: Text('重命名曲集')),
                          PopupMenuItem(value: 'delete', child: Text('删除曲集')),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _archive ? '已归档' : folder?.name ?? '曲集',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: practiceText(22, weight: FontWeight.w700),
                ),
                const SizedBox(height: 26),
                Row(
                  children: [
                    Text('${items.length} 首曲目', style: practiceText(14)),
                    const Spacer(),
                    if (folder != null)
                      PracticePill(
                        '添加曲目',
                        () => _add(folder, available),
                        key: const Key('collection_add_songs'),
                        icon: Icons.add,
                        height: 36,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  '选择曲目',
                  style: practiceText(18, weight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: items.isEmpty
                    ? null
                    : () => setState(() {
                        if (all) {
                          _chosen.clear();
                        } else {
                          _chosen.addAll(ids);
                        }
                      }),
                child: Text(
                  all && items.isNotEmpty ? '取消全选' : '全选',
                  style: practiceText(14),
                ),
              ),
            ],
          ),
          if (state.hasError)
            TextButton(
              onPressed: () => ref.invalidate(songCollectionsProvider),
              child: const Text('读取失败，重试'),
            )
          else if (items.isEmpty && !state.isLoading)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                _archive ? '暂无归档曲目' : '还没有曲目，点「添加曲目」选入。',
                textAlign: TextAlign.center,
                style: practiceText(14),
              ),
            ),
        ],
      ),
      count: items.length,
      row: (_, i) {
        final song = items[i];
        return LibrarySongTile(
          source: song,
          progress: progress[song.id] ?? const SongProgress(),
          index: i,
          checked: selected.contains(song.id),
          onTap: () => setState(() {
            if (!_chosen.remove(song.id)) _chosen.add(song.id);
          }),
        );
      },
      footer: PracticeSurface(
        color: const Color(0xf511111a),
        radius: 28,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '已选 ${selected.length} 首',
              style: practiceText(20, weight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _archive ? '恢复后会回到原有曲集。' : '移出曲集后，仍可在练习库中找到。',
              style: practiceText(14),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (folder != null) ...[
                  Expanded(
                    child: PracticePill(
                      '移出曲集',
                      canAct
                          ? () => _apply(
                              (store) => store.remove(folder.id, selected),
                              '已移出曲集',
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: PracticePill(
                    _archive ? '恢复曲目' : '归档曲目',
                    canAct
                        ? () => _apply(
                            (store) => store.setArchived(selected, !_archive),
                            _archive ? '已恢复曲目' : '已归档，可在曲集管理中恢复',
                          )
                        : null,
                    color: const Color(0xff3c2b93),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
