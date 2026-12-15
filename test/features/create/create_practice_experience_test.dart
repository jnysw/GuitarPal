import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:guitar_pal/features/create/create_practice_screen.dart';

void main() {
  testWidgets(
    'switching to local import keeps the link draft and remains reachable at large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const CreatePracticeScreen()),
          GoRoute(
            path: '/create/local/pick',
            builder: (_, _) => const Scaffold(body: Text('本地视频')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('create_local_file')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('create_share_text_field')),
        '练习草稿',
      );
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('create_continue_button')),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('create_continue_button')));
      await tester.pumpAndSettle();
      expect(find.text('没有识别到有效的 http/https 链接'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('create_local_file')),
        -140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('create_local_file')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('create_share_text_field')), findsNothing);
      expect(find.text('本地视频'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.byKey(const Key('create_share_text_field')),
      );
      expect(field.controller!.text, '练习草稿');
      expect(field.decoration!.errorText, '没有识别到有效的 http/https 链接');
      expect(tester.takeException(), isNull);
    },
  );
}
