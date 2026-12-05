import 'package:uuid/uuid.dart';

import '../../../core/url/source_url_normalizer.dart';
import '../../../domain/practice_source/practice_source.dart';
import '../../../domain/practice_source/practice_source_repository.dart';
import '../../../media/adapters/bilibili_player_uri_builder.dart';
import '../../../media/adapters/practice_source_adapter.dart';
import '../../../media/adapters/source_resolver.dart';
import '../domain/shared_item.dart';

class SourceImportService {
  SourceImportService(this._resolver, this._repository, this._uuid);

  final SourceResolver _resolver;
  final PracticeSourceRepository _repository;
  final Uuid _uuid;
  Future<void> _pendingSave = Future.value();

  Future<ResolvedSource> prepare(SharedItem item) {
    final uri = item.detectedUri;
    if (uri == null) {
      throw const FormatException('分享内容中没有可识别的 URL');
    }
    return _resolver.resolve(uri);
  }

  PracticeSource? findExisting(
    ResolvedSource resolved,
    Iterable<PracticeSource> sources,
  ) {
    final identity = _sourceIdentity(
      resolved.platform,
      resolved.canonicalUri,
      resolved.externalId,
    );
    for (final source in sources) {
      if (source.kind != SourceKind.webReference ||
          source.platform != resolved.platform) {
        continue;
      }
      final uri = source.canonicalUri ?? source.originalUri;
      if (uri != null &&
          _sourceIdentity(source.platform, uri, source.externalId) ==
              identity) {
        return source;
      }
    }
    return null;
  }

  Future<({PracticeSource source, bool created})> save({
    required SharedItem item,
    required ResolvedSource resolved,
    required String title,
    bool saveCopy = false,
  }) {
    final save = _pendingSave.then((_) async {
      if (!saveCopy) {
        final existing = findExisting(
          resolved,
          await _repository.watchAll().first,
        );
        if (existing != null) return (source: existing, created: false);
      }

      final trimmedTitle = title.trim();
      final source = PracticeSource(
        id: _uuid.v4(),
        platform: resolved.platform,
        kind: resolved.kind,
        originalUri: resolved.originalUri,
        canonicalUri: resolved.canonicalUri,
        externalId: resolved.externalId,
        title: trimmedTitle.isEmpty ? resolved.title : trimmedTitle,
        thumbnailUri: resolved.thumbnailUri,
        createdAt: item.receivedAt,
        updatedAt: DateTime.now().toUtc(),
      );
      await _repository.save(source);
      return (source: source, created: true);
    });
    // Serialize repeated imports without letting a failed save block the next.
    _pendingSave = save.then<void>((_) {}, onError: (Object _) {});
    return save;
  }
}

(String, int?) _sourceIdentity(
  SourcePlatform platform,
  Uri uri,
  String? externalId,
) {
  if (platform == SourcePlatform.bilibili && externalId != null) {
    return (externalId, bilibiliVideoPart(uri) ?? 1);
  }
  if (uri.pathSegments case ['discovery', 'item', final id, ...]
      when platform == SourcePlatform.xiaohongshu) {
    return (id, null);
  }
  if (externalId != null &&
      (platform == SourcePlatform.youtube ||
          platform == SourcePlatform.instagram ||
          (platform == SourcePlatform.xiaohongshu && externalId != 'item'))) {
    return (externalId, null);
  }
  return (SourceUrlNormalizer().normalize(uri).canonicalUri.toString(), null);
}
