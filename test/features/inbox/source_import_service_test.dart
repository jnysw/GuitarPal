import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/core/url/source_url_normalizer.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/domain/practice_source/practice_source_repository.dart';
import 'package:guitar_pal/domain/practice_source/source_capabilities.dart';
import 'package:guitar_pal/features/inbox/application/source_import_service.dart';
import 'package:guitar_pal/features/inbox/domain/shared_item.dart';
import 'package:guitar_pal/media/adapters/adapter_registry.dart';
import 'package:guitar_pal/media/adapters/practice_source_adapter.dart';
import 'package:guitar_pal/media/adapters/reference_source_adapters.dart';
import 'package:guitar_pal/media/adapters/source_resolver.dart';
import 'package:uuid/uuid.dart';

void main() {
  late _MemoryRepository repository;
  late SharedItemParser parser;
  late SourceImportService service;

  setUp(() {
    repository = _MemoryRepository();
    final normalizer = SourceUrlNormalizer();
    parser = SharedItemParser(normalizer);
    service = SourceImportService(
      SourceResolver(
        AdapterRegistry(const [
          YouTubeAdapter(),
          BilibiliAdapter(),
          XiaohongshuAdapter(),
          GenericWebAdapter(),
        ]),
        normalizer,
      ),
      repository,
      const Uuid(),
    );
  });

  Future<({PracticeSource source, bool created})> saveLink(
    String link, {
    bool copy = false,
  }) async {
    final item = parser.parse(link);
    final resolved = await service.prepare(item);
    return service.save(
      item: item,
      resolved: resolved,
      title: '练习教程',
      saveCopy: copy,
    );
  }

  test('save persists resolved title and thumbnail metadata', () async {
    final receivedAt = DateTime.utc(2026, 10, 14, 9);
    final canonicalUri = Uri.parse('https://example.com/lesson');
    final thumbnailUri = Uri.parse('https://example.com/cover.jpg');
    final item = SharedItem(
      id: 'shared-1',
      rawText: canonicalUri.toString(),
      detectedUri: canonicalUri,
      receivedAt: receivedAt,
    );
    final resolved = ResolvedSource(
      platform: SourcePlatform.genericWeb,
      kind: SourceKind.webReference,
      originalUri: canonicalUri,
      canonicalUri: canonicalUri,
      title: '页面标题',
      thumbnailUri: thumbnailUri,
      capabilities: SourceCapabilities.reference,
    );

    final result = await service.save(
      item: item,
      resolved: resolved,
      title: '',
    );
    final saved = result.source;

    expect(result.created, isTrue);
    expect(saved.title, '页面标题');
    expect(saved.thumbnailUri, thumbnailUri);
    expect(repository.sources.single.thumbnailUri, thumbnailUri);
    expect(saved.createdAt, receivedAt);
  });

  test('matches a Bilibili upload only within the same part', () async {
    const base = 'https://www.bilibili.com/video/BV1partVideo';
    final first = await saveLink(base);
    final explicitFirst = await saveLink('$base?p=1&utm_source=share');
    final second = await saveLink('$base?p=2');
    final explicitSecond = await saveLink('$base?p=2&from=mobile');

    expect(explicitFirst.created, isFalse);
    expect(explicitFirst.source.id, first.source.id);
    expect(second.created, isTrue);
    expect(second.source.id, isNot(first.source.id));
    expect(explicitSecond.created, isFalse);
    expect(explicitSecond.source.id, second.source.id);
    expect(repository.sources, hasLength(2));
  });

  test(
    'serializes matching imports and supports a deliberate second copy',
    () async {
      final results = await Future.wait([
        saveLink('https://youtu.be/dQw4w9WgXcQ?t=10'),
        saveLink('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=20'),
      ]);
      expect(results.where((item) => item.created), hasLength(1));
      expect(results[0].source.id, results[1].source.id);

      final copy = await saveLink('https://youtu.be/dQw4w9WgXcQ', copy: true);
      expect(copy.created, isTrue);
      expect(copy.source.id, isNot(results[0].source.id));
      expect(repository.sources, hasLength(2));
    },
  );

  test(
    'matches Xiaohongshu discovery routes by note and ignores title',
    () async {
      final first = await saveLink(
        'https://www.xiaohongshu.com/discovery/item/noteA',
      );
      final second = await saveLink(
        'https://www.xiaohongshu.com/discovery/item/noteB',
      );
      final shared = await saveLink(
        'https://www.xiaohongshu.com/explore/noteA',
      );

      expect(second.created, isTrue);
      expect(second.source.id, isNot(first.source.id));
      expect(shared.created, isFalse);
      expect(shared.source.id, first.source.id);
    },
  );

  test('allows a retry after a failed save', () async {
    const link = 'https://example.com/tutorial';
    repository.failNextSave = true;
    await expectLater(saveLink(link), throwsStateError);
    expect((await saveLink(link)).created, isTrue);
    expect(repository.sources, hasLength(1));
  });
}

final class _MemoryRepository implements PracticeSourceRepository {
  final sources = <PracticeSource>[];
  bool failNextSave = false;

  @override
  Future<void> delete(String id) async =>
      sources.removeWhere((source) => source.id == id);

  @override
  Future<PracticeSource?> getById(String id) async =>
      sources.where((source) => source.id == id).firstOrNull;

  @override
  Future<void> save(PracticeSource source) async {
    if (failNextSave) {
      failNextSave = false;
      throw StateError('save failed');
    }
    sources.add(source);
  }

  @override
  Stream<List<PracticeSource>> watchAll() => Stream.value(List.of(sources));
}
