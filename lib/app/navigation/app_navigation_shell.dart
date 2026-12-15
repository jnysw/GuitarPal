import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Root pages own the floating dock. A pushed page must never inherit it.
class AppNavigationShell extends StatelessWidget {
  const AppNavigationShell({required this.navigationShell, super.key});
  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final path = GoRouterState.of(context).uri.path;
    final aboveDock =
        const {'/plans', '/today', '/profile', '/library'}.contains(path) &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        MediaQuery.sizeOf(context).height >= 440;
    return Theme(
      data: aboveDock
          ? theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(
                behavior: SnackBarBehavior.floating,
                insetPadding: const EdgeInsets.fromLTRB(18, 4, 18, 102),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            )
          : theme,
      child: Scaffold(
        key: const Key('app_navigation_shell'),
        body: navigationShell,
      ),
    );
  }
}
