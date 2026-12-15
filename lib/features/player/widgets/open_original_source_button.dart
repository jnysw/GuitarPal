import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/practice_source/practice_source.dart';
import '../../library/practice_source_providers.dart';

class OpenOriginalSourceButton extends ConsumerWidget {
  const OpenOriginalSourceButton({
    required this.source,
    this.label = '打开原内容',
    this.compact = false,
    super.key,
  });

  final PracticeSource source;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> open() async {
      try {
        if (await ref.read(sourceLauncherProvider).open(source)) return;
      } on Object {
        // The platform may not have a handler for this link.
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂时无法打开原内容')));
      }
    }

    const icon = Icon(Icons.open_in_new_rounded, size: 20);
    return compact
        ? IconButton(onPressed: open, tooltip: label, icon: icon)
        : OutlinedButton.icon(onPressed: open, icon: icon, label: Text(label));
  }
}
