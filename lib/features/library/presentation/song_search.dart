import 'package:flutter/material.dart';

import '../../../app/practice_design/practice_design.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../domain/practice_library_filter.dart';
import '../domain/song_progress.dart';

typedef SongQuery = ({
  String text,
  PracticeLibraryFilter filter,
  SongOrder order,
});
const defaultSongQuery = (
  text: '',
  filter: PracticeLibraryFilter(),
  order: SongOrder.lastPlayed,
);

class SongSearch extends StatefulWidget {
  const SongSearch({
    required this.initial,
    this.focusSearch = false,
    super.key,
  });
  final SongQuery initial;
  final bool focusSearch;
  @override
  State<SongSearch> createState() => _SongSearchState();
}

class _SongSearchState extends State<SongSearch> {
  late final _search = TextEditingController(text: widget.initial.text);
  late SourcePlatform? _platform = widget.initial.filter.platform;
  late var _completion = widget.initial.filter.completion;
  late var _plan = widget.initial.filter.plan;
  late var _order = widget.initial.order;
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop<SongQuery>(context, (
    text: _search.text.trim(),
    order: _order,
    filter: PracticeLibraryFilter(
      platform: _platform,
      completion: _completion,
      plan: _plan,
    ),
  ));
  void _reset() => setState(() {
    _search.clear();
    _platform = null;
    _completion = LibraryCompletionFilter.all;
    _plan = LibraryPlanFilter.all;
    _order = SongOrder.lastPlayed;
  });

  Widget _options<T>(
    String title,
    List<T> values,
    T? selected,
    ValueChanged<T> select,
    String Function(T) label,
    String Function(T) name,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: practiceText(
            18,
            color: PracticeColors.ink,
            weight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < values.length; i += 3)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                for (var j = i; j < i + 3; j++) ...[
                  if (j > i) const SizedBox(width: 8),
                  Expanded(
                    child: j >= values.length
                        ? const SizedBox.shrink()
                        : SizedBox(
                            height: 38,
                            child: PracticeSurface(
                              key: ValueKey(
                                'library_filter_${name(values[j])}',
                              ),
                              onTap: () => select(values[j]),
                              selected: values[j] == selected,
                              borderColor: Colors.transparent,
                              color: values[j] == selected
                                  ? PracticeColors.violet
                                  : const Color(0xe6eeecf5),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    label(values[j]),
                                    style: practiceText(
                                      14,
                                      color: values[j] == selected
                                          ? PracticeColors.paper
                                          : PracticeColors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PracticePage(
    scene: PracticeScene.search,
    dark: false,
    footer: Row(
      children: [
        SizedBox(
          width: 108,
          child: PracticePill(
            '重置',
            _reset,
            color: const Color(0xffebe8f5),
            foreground: PracticeColors.ink,
            border: Colors.transparent,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: PracticePill(
            '查看结果',
            _done,
            key: const Key('library_apply_filters'),
            color: PracticeColors.ink,
            height: 52,
            fontSize: 16,
            border: Colors.transparent,
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PracticeHeading('查找曲目'),
        const SizedBox(height: 20),
        TextField(
          key: const Key('library_search_field'),
          autofocus: widget.focusSearch,
          controller: _search,
          onSubmitted: (_) => _done(),
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          style: practiceText(15, color: PracticeColors.ink),
          decoration: InputDecoration(
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: PracticeColors.ink,
            ),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空搜索',
                    onPressed: () => setState(_search.clear),
                    icon: const Icon(Icons.close),
                  ),
            hintText: '曲名、来源、内容 ID 或笔记',
            filled: true,
            fillColor: const Color(0xeafcfcfc),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 13,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(30),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 30),
        _options<SourcePlatform>(
          '来源平台',
          SourcePlatform.values,
          _platform,
          (p) => setState(() => _platform = _platform == p ? null : p),
          songPlatform,
          (p) => 'platform_${p.name}',
        ),
        const SizedBox(height: 14),
        _options<LibraryCompletionFilter>(
          '完成状态',
          LibraryCompletionFilter.values,
          _completion,
          (v) => setState(() => _completion = v),
          (v) => const ['不限', '待练', '已完成'][v.index],
          (v) => 'completion_${v.name}',
        ),
        const SizedBox(height: 18),
        _options<LibraryPlanFilter>(
          '计划状态',
          LibraryPlanFilter.values,
          _plan,
          (v) => setState(() => _plan = v),
          (v) => const ['不限', '有计划', '无计划'][v.index],
          (v) => 'plan_${v.name}',
        ),
        const SizedBox(height: 16),
        Text(
          '排序',
          style: practiceText(
            18,
            color: PracticeColors.ink,
            weight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<SongOrder>(
          key: ValueKey(_order),
          initialValue: _order,
          decoration: InputDecoration(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(30),
              borderSide: BorderSide.none,
            ),
          ),
          icon: const Icon(Icons.expand_more_rounded),
          items: [
            for (final order in SongOrder.values)
              DropdownMenuItem(value: order, child: Text(order.label)),
          ],
          onChanged: (value) => setState(() => _order = value ?? _order),
        ),
      ],
    ),
  );
}
