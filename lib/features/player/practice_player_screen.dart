import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/practice_design/practice_design.dart';
import '../../domain/practice_segment/practice_segment.dart';
import '../../domain/practice_source/practice_source.dart';
import '../../media/adapters/online_video_links.dart';
import '../library/practice_source_providers.dart';
import '../plans/practice_plan_providers.dart';
import '../profile/app_settings_providers.dart';
import '../segments/practice_segment_providers.dart';
import 'application/practice_resume.dart';
import 'bilibili_web_player_screen.dart';
import 'instagram_preview_screen.dart';
import 'local_video_player_screen.dart';
import 'widgets/open_original_source_button.dart';
import 'youtube_practice_screen.dart';

class PracticePlayerRouteScreen extends ConsumerWidget {
  const PracticePlayerRouteScreen({
    required this.sourceId,
    this.segmentId,
    this.planId,
    this.openAudio = false,
    this.resumeBookmark,
    super.key,
  });

  final String sourceId;
  final String? segmentId;
  final String? planId;
  final bool openAudio;
  final PracticeResumeBookmark? resumeBookmark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(practiceSourceByIdProvider(sourceId));
    return source.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) =>
          const _PlayerUnavailableView(message: '暂时无法读取练习内容，请返回后重试。'),
      data: (source) {
        if (source == null) {
          return const _PlayerUnavailableView(message: '这个练习内容不存在或已被删除。');
        }

        final bookmark = resumeBookmark;
        if (bookmark != null && bookmark.sourceId == source.id) {
          return _buildResume(ref, source, bookmark);
        }

        final requestedPlanId = planId;
        if (requestedPlanId != null) {
          final plan = ref.watch(practicePlanByIdProvider(requestedPlanId));
          return plan.when(
            loading: () => const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => _buildPlayer(ref, source),
            data: (plan) {
              final validPlan = plan?.sourceId == source.id ? plan : null;
              return _buildPlayer(
                ref,
                source,
                effectivePlanId: validPlan?.id,
                planSegmentId: validPlan?.segmentId,
                usePlanSegment: validPlan != null,
              );
            },
          );
        }

        return _buildPlayer(ref, source);
      },
    );
  }

  Widget _buildResume(
    WidgetRef ref,
    PracticeSource source,
    PracticeResumeBookmark bookmark,
  ) {
    final segmentId = bookmark.segmentId;
    final segments = segmentId == null
        ? const AsyncData<List<PracticeSegment>>([])
        : ref.watch(practiceSegmentsProvider(source.id));
    final requestedPlanId = bookmark.planId;
    final plan = requestedPlanId == null
        ? null
        : ref.watch(practicePlanByIdProvider(requestedPlanId));
    if (segments.isLoading || plan?.isLoading == true) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final segment = segments.asData?.value
        .where(
          (item) =>
              item.id == segmentId &&
              item.start == bookmark.loopStart &&
              item.end == bookmark.loopEnd,
        )
        .firstOrNull;
    final candidate = plan?.asData?.value;
    final validPlan =
        candidate != null &&
            candidate.sourceId == source.id &&
            candidate.segmentId == bookmark.planSegmentId &&
            (candidate.segmentId == null ||
                (bookmark.loopEnabled && candidate.segmentId == segment?.id))
        ? candidate
        : null;
    return PracticePlayerScreen(
      openAudio: openAudio,
      source: source,
      initialSegment: validPlan?.segmentId == null ? null : segment,
      planId: validPlan?.id,
      resumeBookmark: bookmark,
      resumeSegment: segment,
    );
  }

  Widget _buildPlayer(
    WidgetRef ref,
    PracticeSource source, {
    String? effectivePlanId,
    String? planSegmentId,
    bool usePlanSegment = false,
  }) {
    final defaultPlaybackSpeed =
        ref.watch(appSettingsProvider).asData?.value.defaultPlaybackSpeed ??
        1.0;
    final requestedSegmentId = usePlanSegment ? planSegmentId : segmentId;
    if (requestedSegmentId == null) {
      return PracticePlayerScreen(
        openAudio: openAudio,
        source: source,
        planId: effectivePlanId,
        defaultPlaybackSpeed: defaultPlaybackSpeed,
      );
    }

    final segments = ref.watch(practiceSegmentsProvider(source.id));
    return segments.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => PracticePlayerScreen(
        openAudio: openAudio,
        source: source,
        planId: effectivePlanId,
        defaultPlaybackSpeed: defaultPlaybackSpeed,
      ),
      data: (items) {
        final initialSegment = items
            .where((segment) => segment.id == requestedSegmentId)
            .firstOrNull;
        return PracticePlayerScreen(
          openAudio: openAudio,
          source: source,
          initialSegment: initialSegment,
          planId: initialSegment == null ? null : effectivePlanId,
          defaultPlaybackSpeed: defaultPlaybackSpeed,
        );
      },
    );
  }
}

class PracticePlayerScreen extends StatelessWidget {
  const PracticePlayerScreen({
    required this.source,
    this.initialSegment,
    this.planId,
    this.defaultPlaybackSpeed = 1.0,
    this.openAudio = false,
    this.resumeBookmark,
    this.resumeSegment,
    super.key,
  });

  final PracticeSource source;
  final PracticeSegment? initialSegment;
  final String? planId;
  final double defaultPlaybackSpeed;
  final bool openAudio;
  final PracticeResumeBookmark? resumeBookmark;
  final PracticeSegment? resumeSegment;

  @override
  Widget build(BuildContext context) {
    if (source.platform == SourcePlatform.local &&
        source.kind == SourceKind.video) {
      return LocalVideoPlayerScreen(
        openAudio: openAudio,
        source: source,
        initialSegment: initialSegment,
        planId: planId,
        defaultPlaybackSpeed: defaultPlaybackSpeed,
        resumeBookmark: resumeBookmark,
        resumeSegment: resumeSegment,
      );
    }

    if (source.platform == SourcePlatform.bilibili) {
      return BilibiliWebPlayerScreen(
        source: source,
        initialSegment: initialSegment,
        planId: planId,
        defaultPlaybackSpeed: defaultPlaybackSpeed,
        resumeBookmark: resumeBookmark,
        resumeSegment: resumeSegment,
      );
    }

    if (source.youtubeId case final videoId?) {
      return YouTubePracticeScreen(
        source: source,
        videoId: videoId,
        initialSegment: initialSegment,
        planId: planId,
        defaultPlaybackSpeed: defaultPlaybackSpeed,
        resumeBookmark: resumeBookmark,
        resumeSegment: resumeSegment,
      );
    }

    if (source.instagramPreview case final post?) {
      return InstagramPreviewScreen(source: source, post: post);
    }

    return PracticePage(
      scene: PracticeScene.playing,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PracticeHeading(source.title),
          const SizedBox(height: 24),
          PracticeSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Icon(
                  Icons.link_rounded,
                  color: PracticeColors.lime,
                  size: 42,
                ),
                const SizedBox(height: 12),
                const Text('此链接可从原平台查看。', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                OpenOriginalSourceButton(source: source),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerUnavailableView extends StatelessWidget {
  const _PlayerUnavailableView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return PracticePage(
      scene: PracticeScene.playing,
      child: Column(
        children: [
          const PracticeHeading('练习播放器'),
          const SizedBox(height: 24),
          PracticeSurface(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
