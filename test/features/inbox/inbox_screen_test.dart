import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:guitar_pal/core/url/source_url_normalizer.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/domain/practice_source/practice_source_repository.dart';
import 'package:guitar_pal/features/inbox/domain/shared_item.dart';
import 'package:guitar_pal/features/inbox/inbox_providers.dart';
import 'package:guitar_pal/features/inbox/inbox_screen.dart';
import 'package:guitar_pal/features/library/practice_source_providers.dart';
import 'package:guitar_pal/media/adapters/adapter_registry.dart';
import 'package:guitar_pal/media/adapters/practice_source_adapter.dart';
import 'package:guitar_pal/media/adapters/reference_source_adapters.dart';
import 'package:guitar_pal/media/adapters/source_resolver.dart';

const _link = 'https://example.com/lesson';
const _failedLink = 'https://example.com/unavailable';

void main() {
  testWidgets('the primary action opens the existing practice', (tester) async {
    final repository = _Repository();
    await _pumpInbox(
      tester,
      repository: repository,
      link: '$_link?utm_source=share',
    );

    expect(find.text('已在练习库'), findsOneWidget);
    expect(find.text('之前的练习'), findsOneWidget);
    await tester.tap(find.text('打开已有练习'));
    await tester.pumpAndSettle();

    expect(find.text('详情 existing'), findsOneWidget);
    expect(repository.sources, hasLength(1));
  });

  testWidgets('a copy can be named and saved separately', (tester) async {
    final repository = _Repository();
    await _pumpInbox(tester, repository: repository);
    await tester.tap(find.text('另存一份'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('shared_source_title')),
      '新的练习',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('save_shared_source'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repository.sources, hasLength(2));
    expect(repository.sources.map((source) => source.title), ['之前的练习', '新的练习']);
    expect(find.text('详情 ${repository.sources.last.id}'), findsOneWidget);
  });

  testWidgets('retry and link correction preserve the return to a new plan', (
    tester,
  ) async {
    final repository = _Repository();
    final resolver = _Resolver();
    await _pumpInbox(
      tester,
      repository: repository,
      resolver: resolver,
      link: _failedLink,
      returnToPlan: true,
    );

    expect(find.text('这个链接暂时无法识别'), findsOneWidget);
    await tester.tap(find.text('重试识别'));
    await tester.pumpAndSettle();
    expect(resolver.attempts, hasLength(2));

    await tester.tap(find.text('更换链接'));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('replace_shared_source_link'));
    expect(tester.widget<TextField>(field).controller?.text, _failedLink);
    await tester.enterText(field, _link);
    await tester.tap(find.text('识别新链接'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('用已有练习加入计划'));
    await tester.pumpAndSettle();
    expect(find.text('计划 existing'), findsOneWidget);
    expect(repository.sources, hasLength(1));
  });
}

Future<void> _pumpInbox(
  WidgetTester tester, {
  required _Repository repository,
  _Resolver? resolver,
  String link = _link,
  bool returnToPlan = false,
}) async {
  final item = SharedItemParser(SourceUrlNormalizer()).parse(link);
  final router = GoRouter(
    initialLocation: '/inbox',
    routes: [
      GoRoute(
        path: '/inbox',
        builder: (_, _) => InboxScreen(item: item, returnToPlan: returnToPlan),
      ),
      GoRoute(
        path: '/library/source/:id',
        builder: (_, state) =>
            Scaffold(body: Text('详情 ${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/plans/new',
        builder: (_, state) =>
            Scaffold(body: Text('计划 ${state.uri.queryParameters['sourceId']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        practiceSourceRepositoryProvider.overrideWithValue(repository),
        sourceResolverProvider.overrideWithValue(resolver ?? _Resolver()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

class _Resolver extends SourceResolver {
  _Resolver()
    : super(
        AdapterRegistry(const [GenericWebAdapter()]),
        SourceUrlNormalizer(),
      );

  final attempts = <Uri>[];

  @override
  Future<ResolvedSource> resolve(Uri uri) async {
    attempts.add(uri);
    if (uri.toString() == _failedLink) {
      throw const FormatException('这个链接暂时无法识别');
    }
    return super.resolve(uri);
  }
}

class _Repository implements PracticeSourceRepository {
  final sources = [
    PracticeSource(
      id: 'existing',
      platform: SourcePlatform.genericWeb,
      kind: SourceKind.webReference,
      title: '之前的练习',
      canonicalUri: Uri.parse(_link),
      createdAt: DateTime.utc(2026, 10, 14),
      updatedAt: DateTime.utc(2026, 10, 14),
    ),
  ];

  @override
  Future<void> delete(String id) async =>
      sources.removeWhere((source) => source.id == id);

  @override
  Future<PracticeSource?> getById(String id) async =>
      sources.where((source) => source.id == id).firstOrNull;

  @override
  Future<void> save(PracticeSource source) async => sources.add(source);

  @override
  Stream<List<PracticeSource>> watchAll() => Stream.value(List.of(sources));
}
