import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/practice_design/practice_design.dart';
import '../../domain/practice_source/practice_source.dart';
import '../../media/adapters/online_video_links.dart';
import '../plans/practice_plan_providers.dart';
import '../player/practice_resume_providers.dart';
import '../segments/practice_segment_providers.dart';
import 'data/song_collections.dart';
import 'domain/practice_library_filter.dart';
import 'domain/song_progress.dart';
import 'practice_source_providers.dart';
import 'presentation/landscape_library.dart';
import 'presentation/library_scroll.dart';
import 'presentation/library_song_tile.dart';
import 'presentation/practice_library_cards.dart';
import 'presentation/song_collection_picker.dart';
import 'presentation/song_collection_screen.dart';
import 'presentation/song_search.dart';

class PracticeLibraryScreen extends ConsumerStatefulWidget {
  const PracticeLibraryScreen({super.key});

  @override
  ConsumerState<PracticeLibraryScreen> createState() =>
      _PracticeLibraryScreenState();
}

class _PracticeLibraryScreenState extends ConsumerState<PracticeLibraryScreen> {
  SongQuery _query = defaultSongQuery;
  String? _selected;
  int _tab = 0;

  Future<void> _openSource(PracticeSource source) async {
    try {
      final opened = await ref.read(sourceLauncherProvider).open(source);
      if (!opened && mounted) _showMessage('暂时无法打开该来源');
    } on Object {
      if (mounted) _showMessage('打开失败，请检查系统中是否安装了对应应用');
    }
  }

  Future<void> _renameSource(PracticeSource source) async {
    final requestedTitle = await showDialog<String>(
      context: context,
      builder: (context) => _RenameSourceDialog(initialTitle: source.title),
    );
    if (requestedTitle == null || !mounted) return;

    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .rename(source, requestedTitle);
      if (mounted) _showMessage('已更新练习名称');
    } on FormatException catch (error) {
      if (mounted) _showMessage(error.message);
    } on Object {
      if (mounted) _showMessage('重命名失败，请稍后重试');
    }
  }

  Future<void> _deleteSource(PracticeSource source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除练习来源？'),
        content: Text('「${source.title}」将从练习库中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('library_confirm_delete'),
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(practiceLibraryServiceProvider).delete(source);
      if (mounted) _showMessage('已删除「${source.title}」');
    } on Object {
      if (mounted) _showMessage('删除失败，请稍后重试');
    }
  }

  Future<void> _setSourceCompleted(
    PracticeSource source,
    bool completed,
  ) async {
    try {
      await ref
          .read(practiceLibraryServiceProvider)
          .setCompleted(source, completed);
      ref.invalidate(practiceSourcesProvider);
      if (mounted) {
        _showMessage(
          completed ? '已将「${source.title}」标记为完成' : '已将「${source.title}」移回待练',
        );
      }
    } on Object {
      if (mounted) _showMessage('更新完成状态失败，请稍后重试');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _detail(PracticeSource source) =>
      context.push('/library/source/${Uri.encodeComponent(source.id)}');
  void _create() => context.push('/create');
  void _start(PracticeSource song) {
    if (!song.canPracticeInApp) {
      _detail(song);
      return;
    }
    final saved = ref.read(practiceResumeProvider).asData?.value;
    context.push(
      '/practice/${Uri.encodeComponent(song.id)}',
      extra: saved?.sourceId == song.id ? saved?.encode() : null,
    );
  }

  Future<void> _search({bool focus = false}) async {
    final query = await Navigator.of(context, rootNavigator: true)
        .push<SongQuery>(
          MaterialPageRoute(
            builder: (_) => SongSearch(initial: _query, focusSearch: focus),
          ),
        );
    if (query != null && mounted) {
      setState(() {
        _query = query;
        _tab = 0;
        _selected = null;
      });
    }
  }

  Future<void> _archive(PracticeSource source) async {
    final store = ref.read(songCollectionStoreProvider);
    final ok = await changeFolder(
      context,
      () => store.setArchived([source.id], true),
    );
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('曲目已归档，可在我的曲集中恢复'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (mounted) {
                changeFolder(
                  context,
                  () => store.setArchived([source.id], false),
                );
              }
            },
          ),
        ),
      );
  }

  Future<void> _actions(PracticeSource source) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xff19172b),
      showDragHandle: true,
      builder: (context) => Theme(
        data: PracticeColors.theme(context),
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: [
              ListTile(
                title: Text(
                  source.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: practiceText(18, weight: FontWeight.w700),
                ),
                subtitle: Text(songPlatform(source.platform)),
              ),
              for (final (value, label, icon) in [
                ('detail', '曲目详情', Icons.library_music_outlined),
                ('add', '加入曲集', Icons.create_new_folder_outlined),
                (
                  'done',
                  source.isCompleted ? '移回待练' : '标记为完成',
                  Icons.task_alt_rounded,
                ),
                ('rename', '重命名', Icons.edit_outlined),
                if (source.platform != SourcePlatform.local)
                  ('open', '打开原文', Icons.open_in_new_rounded),
                ('archive', '归档曲目', Icons.archive_outlined),
                ('delete', '删除', Icons.delete_outline_rounded),
              ])
                ListTile(
                  key: value == 'done'
                      ? ValueKey('library_toggle_completed_${source.id}')
                      : null,
                  leading: Icon(icon),
                  title: Text(label),
                  onTap: () => Navigator.pop(context, value),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'detail':
        _detail(source);
      case 'add':
        await addSongToFolder(context, ref, source.id);
      case 'done':
        await _setSourceCompleted(source, !source.isCompleted);
      case 'rename':
        await _renameSource(source);
      case 'open':
        await _openSource(source);
      case 'archive':
        await _archive(source);
      case 'delete':
        await _deleteSource(source);
    }
  }

  Future<void> _folders(SongFolders folders) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: const Color(0xff19172b),
      builder: (context) => Theme(
        data: PracticeColors.theme(context),
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: [
              ListTile(
                title: Text(
                  '我的曲集',
                  style: practiceText(20, weight: FontWeight.bold),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('新建曲集'),
                onTap: () => Navigator.pop(context, 'new'),
              ),
              for (final f in folders.folders)
                ListTile(
                  title: Text(f.name),
                  leading: const Icon(Icons.folder_outlined),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(context, f.id),
                ),
              ListTile(
                title: Text('已归档（${folders.archived.length}）'),
                leading: const Icon(Icons.archive_outlined),
                onTap: () => Navigator.pop(context, 'archive'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'new') {
      final folder = await editFolderName(context);
      if (mounted && folder != null) {
        await openSongCollection(context, id: folder.id);
      }
    } else {
      await openSongCollection(
        context,
        id: action == 'archive' ? null : action,
      );
    }
  }

  void _navigation() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (route, label, icon) in [
              ('/today', '今日练习', Icons.today_outlined),
              ('/plans', '练习计划', Icons.event_note_outlined),
              ('/profile', '个人中心', Icons.person_outline_rounded),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () {
                  Navigator.pop(sheet);
                  context.go(route);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(bool wide) => Row(
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('library_navigation'),
            onPressed: _navigation,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 44),
              foregroundColor: PracticeColors.ink,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  wide ? '练习库' : '练习',
                  style: practiceText(
                    24,
                    color: PracticeColors.ink,
                    weight: FontWeight.w800,
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
              ],
            ),
          ),
        ),
      ),
      RoundAction(
        Icons.search_rounded,
        '搜索曲目',
        () => _search(focus: true),
        key: const Key('library_search_button'),
        dark: false,
        solid: wide,
      ),
      const SizedBox(width: 8),
      RoundAction(
        Icons.add_rounded,
        '添加曲目',
        _create,
        dark: false,
        solid: wide,
        iconSize: 26,
      ),
    ],
  );

  Widget _folderRow(SongFolders folders) {
    final scale = MediaQuery.textScalerOf(context);
    final textHeight = (scale.scale(14) + scale.scale(12)) * 1.35;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '我的曲集',
                style: practiceText(18, weight: FontWeight.w700),
              ),
            ),
            RoundAction(
              Icons.tune_rounded,
              '管理曲集',
              () => _folders(folders),
              plain: true,
              iconSize: 22,
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: (textHeight + 14).clamp(60, double.infinity),
          child: LayoutBuilder(
            builder: (context, box) {
              final width = (box.maxWidth - 8) * (textHeight > 48 ? .78 : .5);
              return ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: folders.folders.length < 2
                    ? 2
                    : folders.folders.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final folder = folders.folders.elementAtOrNull(i);
                  final isArchive =
                      folder == null && folders.folders.isEmpty && i == 1;
                  final label = isArchive ? '已归档' : folder?.name ?? '新建曲集';
                  final count = isArchive
                      ? folders.archived.length
                      : folder?.sourceIds.difference(folders.archived).length;
                  return SizedBox(
                    width: width,
                    child: PracticeSurface(
                      color: i == 0
                          ? const Color(0x26fcfcfc)
                          : const Color(0x0ffcfcfc),
                      radius: 16,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      onTap: () async {
                        if (isArchive || folder != null) {
                          await openSongCollection(context, id: folder?.id);
                        } else {
                          final added = await editFolderName(context);
                          if (context.mounted && added != null) {
                            await openSongCollection(context, id: added.id);
                          }
                        }
                      },
                      child: Row(
                        children: [
                          Icon(
                            isArchive
                                ? Icons.archive_outlined
                                : folder == null
                                ? Icons.create_new_folder_outlined
                                : Icons.folder_outlined,
                            size: 22,
                            color: i == 0
                                ? PracticeColors.lime
                                : PracticeColors.paper,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: practiceText(
                                    14,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                if (count != null)
                                  Text(
                                    '$count 首',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: practiceText(
                                      12,
                                      color: PracticeColors.subtle,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(practiceSourcesProvider);
    final all = sources.asData?.value ?? const <PracticeSource>[];
    final folders =
        ref.watch(songCollectionsProvider).asData?.value ?? const SongFolders();
    final planned =
        ref
            .watch(practicePlansProvider)
            .asData
            ?.value
            .map((p) => p.sourceId)
            .toSet() ??
        const <String>{};
    final progress = ref.watch(songProgressProvider);
    final saved = ref.watch(practiceResumeProvider).asData?.value;
    final visible = all.where((s) => !folders.archived.contains(s.id)).toList();
    final query = _query.text.toLowerCase();
    final matchedSegments = query.isEmpty
        ? <String>{}
        : {
            for (final s
                in ref.watch(allPracticeSegmentsProvider).asData?.value ??
                    const [])
              if (s.title.toLowerCase().contains(query) ||
                  s.note?.toLowerCase().contains(query) == true)
                s.sourceId,
          };
    final narrowed = query.isNotEmpty || _query.filter.isActive;
    final matches = visible.where((s) {
      if (_tab == 2 && !s.isCompleted) return false;
      if (_tab == 1 && (s.isCompleted || progress[s.id]?.started != true)) {
        return false;
      }
      if (!_query.filter.matches(s, hasPlan: planned.contains(s.id))) {
        return false;
      }
      return query.isEmpty ||
          matchedSegments.contains(s.id) ||
          [
            s.title,
            songPlatform(s.platform),
            if (s.platform == SourcePlatform.bilibili) '哔哩哔哩 B站',
            ?s.externalId,
            ?s.note,
          ].any((v) => v.toLowerCase().contains(query));
    }).toList()..sort((a, b) => _query.order.compare(a, b, progress));
    final playable = visible.where((s) => s.canPracticeInApp);
    final featured =
        playable.where((s) => s.id == saved?.sourceId).firstOrNull ??
        playable.fold<PracticeSource?>(
          null,
          (recent, song) =>
              recent == null ||
                  SongOrder.lastPlayed.compare(song, recent, progress) < 0
              ? song
              : recent,
        ) ??
        visible.firstOrNull;
    final selection =
        matches.where((s) => s.id == _selected).firstOrNull ??
        matches.firstOrNull;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height && size.width >= 650;
    void reset() => setState(() {
      _query = defaultSongQuery;
      _tab = 0;
      _selected = null;
    });
    Widget more(PracticeSource song) => RoundAction(
      Icons.more_horiz_rounded,
      '更多操作',
      () => _actions(song),
      plain: !wide,
    );
    final empty = Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          if (sources.isLoading)
            const CircularProgressIndicator()
          else ...[
            Text(
              sources.hasError
                  ? '暂时无法读取练习库'
                  : narrowed || _tab != 0
                  ? '没有找到匹配内容'
                  : all.isNotEmpty
                  ? '所有曲目已归档'
                  : '练习库还是空的',
              style: practiceText(
                16,
                color: wide ? PracticeColors.ink : PracticeColors.paper,
              ),
            ),
            const SizedBox(height: 12),
            if (sources.hasError)
              PracticePill(
                '重新加载',
                () => ref.invalidate(practiceSourcesProvider),
              )
            else if (narrowed || _tab != 0)
              PracticePill('清除搜索和筛选', reset, color: PracticeColors.violet)
            else if (all.isNotEmpty)
              PracticePill(
                '查看已归档',
                () => openSongCollection(context),
                color: PracticeColors.violet,
              )
            else
              PracticePill(
                '导入曲目',
                _create,
                key: const Key('library_empty_create'),
                color: PracticeColors.violet,
                icon: Icons.add_rounded,
              ),
          ],
        ],
      ),
    );
    Widget row(BuildContext context, int index) {
      if (matches.isEmpty) return empty;
      final song = matches[index];
      return LibrarySongTile(
        key: ValueKey('library_source_${song.id}'),
        source: song,
        index: index,
        progress: progress[song.id] ?? const SongProgress(),
        light: wide,
        selected: selection?.id == song.id,
        onLongPress: () => _actions(song),
        onTap: () {
          if (wide && _selected != song.id) {
            setState(() => _selected = song.id);
          } else {
            _detail(song);
          }
        },
      );
    }

    final listTitle = Row(
      children: [
        Expanded(
          child: Text(
            narrowed ? '找到 ${matches.length} 项' : '我的曲目',
            style: practiceText(
              18,
              color: wide ? PracticeColors.ink : PracticeColors.paper,
              weight: FontWeight.w700,
            ),
          ),
        ),
        if (narrowed)
          TextButton(
            onPressed: reset,
            child: Text(
              _query.filter.isActive
                  ? '筛选 ${_query.filter.activeCount} ×'
                  : '清空搜索',
              style: practiceText(
                13,
                color: wide ? PracticeColors.violet : PracticeColors.lime,
              ),
            ),
          ),
        if (wide && !narrowed)
          TextButton(
            onPressed: () => _folders(folders),
            child: const Text('曲集'),
          ),
        RoundAction(
          Icons.tune_rounded,
          '筛选与排序',
          _search,
          key: const Key('library_filter_button'),
          plain: true,
          dark: !wide,
          iconSize: 22,
        ),
      ],
    );
    if (wide) {
      return LandscapeLibrary(
        selected: selection,
        progress: progress[selection?.id] ?? const SongProgress(),
        menu: selection == null ? null : more(selection),
        onDetail: () {
          if (selection != null) _detail(selection);
        },
        onPractice: () {
          if (selection != null) _start(selection);
        },
        list: Column(
          children: [
            _header(true),
            const SizedBox(height: 8),
            listTitle,
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                key: const Key('library_source_list'),
                itemBuilder: row,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemCount: matches.isEmpty ? 1 : matches.length,
              ),
            ),
          ],
        ),
      );
    }
    return LibraryScroll(
      listKey: const Key('library_source_list'),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(false),
          const SizedBox(height: 12),
          ResumeSongCard(
            song: featured,
            bookmark: saved,
            progress: progress[featured?.id] ?? const SongProgress(),
            start: featured == null ? _create : () => _start(featured),
            more: featured == null ? null : more(featured),
          ),
          const SizedBox(height: 8),
          _folderRow(folders),
          const SizedBox(height: 8),
          listTitle,
          const SizedBox(height: 8),
          PracticeTabs(
            labels: const ['全部', '练习中', '已完成'],
            index: _tab,
            background: const Color(0x521b1f28),
            onSelected: (value) => setState(() {
              _tab = value;
              if (_query.filter.completion != LibraryCompletionFilter.all) {
                _query = (
                  text: _query.text,
                  order: _query.order,
                  filter: PracticeLibraryFilter(
                    platform: _query.filter.platform,
                    plan: _query.filter.plan,
                  ),
                );
              }
            }),
          ),
          const SizedBox(height: 4),
        ],
      ),
      count: matches.isEmpty ? 1 : matches.length,
      row: row,
      footer: PracticeDock(onPractice: _navigation),
    );
  }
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
      title: const Text('重命名练习来源'),
      content: TextField(
        key: const Key('library_rename_field'),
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
        FilledButton(
          key: const Key('library_confirm_rename'),
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
