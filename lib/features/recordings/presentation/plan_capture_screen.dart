import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/practice_design/studio.dart';
import '../../library/practice_source_providers.dart';
import '../../plans/practice_plan_providers.dart';
import '../../segments/practice_segment_providers.dart';
import 'practice_recording_panel.dart';

class PlanCaptureScreen extends ConsumerWidget {
  const PlanCaptureScreen({required this.planId, this.draftId, super.key});
  final String? draftId;
  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(practicePlanByIdProvider(planId));
    final plan = result.asData?.value;
    final media = plan == null
        ? null
        : ref.watch(practiceSourceByIdProvider(plan.sourceId));
    final segmentId = plan?.segmentId;
    final range = segmentId == null
        ? null
        : ref.watch(practiceSegmentByIdProvider(segmentId));
    final segment = range?.asData?.value;
    final source = media?.asData?.value;
    if (plan == null ||
        source == null ||
        segmentId != null && segment?.sourceId != source.id) {
      final loading =
          result.isLoading ||
          media?.isLoading == true ||
          range?.isLoading == true;
      return PracticePage(
        scene: PracticeScene.plans,
        child: Column(
          children: [
            const PracticeHeading('录制计划成果'),
            const SizedBox(height: 24),
            if (loading)
              const CircularProgressIndicator()
            else
              const StudioCard(child: Text('找不到计划或对应的练习内容，请先检查计划。')),
          ],
        ),
      );
    }
    final detail = segment?.title ?? source.title;
    final contextTitle = plan.name.contains(detail) ? source.title : detail;
    return PracticeRecordingPanel(
      key: ValueKey('capture_$planId'),
      sourceId: source.id,
      planId: plan.id,
      initialDraftId: draftId,
      outcomeTitle: plan.name.contains(contextTitle)
          ? plan.name
          : '${plan.name} · $contextTitle',
      captureReference: () => PracticeRecordingReference(
        start: segment?.start ?? Duration.zero,
        end: segment?.end ?? source.duration,
        segmentId: segment?.id,
        segmentTitle: segment?.title ?? plan.name,
        speed: 1,
      ),
      // Direct recording deliberately leaves the original and tempo untouched.
      referencePosition: () => Duration.zero,
      referenceIsPlaying: () => false,
      seekReference: (_) async {},
      playReference: () async {},
      pauseReference: () async {},
    );
  }
}
