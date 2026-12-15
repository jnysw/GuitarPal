import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/practice_design.dart';
import '../data/song_collections.dart';

/// A null selection means dismissal. A selection with no folder deliberately
/// chooses the whole library (an import need not belong to any collection).
class SongDestination {
  const SongDestination([this.folder]);
  final SongFolder? folder;
}

Future<SongDestination?> pickSongDestination(
  BuildContext context, {
  SongFolder? current,
  bool allowLibrary = true,
}) => showModalBottomSheet<SongDestination>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true,
  useSafeArea: true,
  backgroundColor: const Color(0xff19172b),
  showDragHandle: true,
  builder: (context) => Theme(
    data: PracticeColors.theme(context),
    child: _ChooseFolder(current: current, allowLibrary: allowLibrary),
  ),
);

Future<SongFolder?> editFolderName(
  BuildContext context, {
  SongFolder? folder,
}) => showDialog<SongFolder>(
  context: context,
  builder: (context) => Theme(
    data: PracticeColors.theme(context),
    child: _FolderName(folder: folder),
  ),
);

Future<bool> changeFolder(
  BuildContext context,
  Future<void> Function() action, {
  String? message,
}) async {
  try {
    await action();
    if (message != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    return true;
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('曲集更新失败，请稍后重试')));
    }
    return false;
  }
}

Future<void> addSongToFolder(
  BuildContext context,
  WidgetRef ref,
  String id,
) async {
  final destination = await pickSongDestination(context, allowLibrary: false);
  if (!context.mounted || destination?.folder == null) return;
  final folder = destination!.folder!;
  await changeFolder(
    context,
    () => ref.read(songCollectionStoreProvider).add(folder.id, [id]),
    message: '已加入「${folder.name}」',
  );
}

class SongDestinationField extends StatelessWidget {
  const SongDestinationField({
    required this.value,
    required this.onChanged,
    this.dark = true,
    super.key,
  });
  final SongFolder? value;
  final ValueChanged<SongFolder?>? onChanged;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final color = dark ? PracticeColors.paper : PracticeColors.ink;
    return PracticeSurface(
      key: const Key('song_destination'),
      onTap: onChanged == null
          ? null
          : () async {
              final result = await pickSongDestination(context, current: value);
              if (context.mounted && result != null) {
                onChanged?.call(result.folder);
              }
            },
      color: dark ? PracticeColors.glass : const Color(0xffeeecf5),
      radius: dark ? 24 : 16,
      borderColor: dark ? PracticeColors.outline : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        height: dark ? 46 : 56,
        child: Row(
          children: [
            Icon(Icons.folder_outlined, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value?.name ?? '我的曲目',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: practiceText(15, color: color),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: color),
          ],
        ),
      ),
    );
  }
}

class _FolderName extends ConsumerStatefulWidget {
  const _FolderName({this.folder});
  final SongFolder? folder;
  @override
  ConsumerState<_FolderName> createState() => _FolderNameState();
}

class _FolderNameState extends ConsumerState<_FolderName> {
  late final _name = TextEditingController(text: widget.folder?.name);
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(songCollectionStoreProvider)
          .saveName(name, id: widget.folder?.id);
      if (mounted) {
        Navigator.pop(
          context,
          SongFolder(
            id: id,
            name: name,
            sourceIds: widget.folder?.sourceIds ?? const {},
          ),
        );
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is FormatException ? e.message : '保存失败，请稍后重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.folder == null ? '新建曲集' : '重命名曲集'),
    content: TextField(
      key: const Key('folder_name'),
      controller: _name,
      autofocus: true,
      maxLength: 48,
      onSubmitted: (_) => _save(),
      decoration: InputDecoration(hintText: '曲集名称', errorText: _error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        key: const Key('save_folder'),
        onPressed: _saving ? null : _save,
        child: const Text('保存'),
      ),
    ],
  );
}

class _ChooseFolder extends ConsumerWidget {
  const _ChooseFolder({required this.current, required this.allowLibrary});
  final SongFolder? current;
  final bool allowLibrary;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(songCollectionsProvider);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .67,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          children: [
            ListTile(
              title: Text(
                allowLibrary ? '保存到' : '加入曲集',
                style: practiceText(20, weight: FontWeight.w700),
              ),
              trailing: TextButton.icon(
                key: const Key('new_folder'),
                icon: const Icon(Icons.add),
                label: const Text('新建曲集'),
                onPressed: () async {
                  final result = await editFolderName(context);
                  if (context.mounted && result != null) {
                    Navigator.pop(context, SongDestination(result));
                  }
                },
              ),
            ),
            if (allowLibrary)
              ListTile(
                leading: const Icon(Icons.library_music_outlined),
                title: const Text('我的曲目'),
                trailing: current == null
                    ? const Icon(
                        Icons.check_rounded,
                        color: PracticeColors.lime,
                      )
                    : null,
                onTap: () => Navigator.pop(context, const SongDestination()),
              ),
            if (state.hasError)
              ListTile(
                title: const Text('读取曲集失败'),
                trailing: TextButton(
                  onPressed: () => ref.invalidate(songCollectionsProvider),
                  child: const Text('重试'),
                ),
              ),
            for (final folder
                in state.asData?.value.folders ?? const <SongFolder>[])
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(folder.name),
                trailing: current?.id == folder.id
                    ? const Icon(
                        Icons.check_rounded,
                        color: PracticeColors.lime,
                      )
                    : null,
                onTap: () => Navigator.pop(context, SongDestination(folder)),
              ),
            if (state.asData?.value.folders.isEmpty == true)
              const ListTile(title: Text('还没有曲集，可以新建一个来整理曲目。')),
          ],
        ),
      ),
    );
  }
}
