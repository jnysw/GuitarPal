import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../features/create/create_practice_screen.dart';
import '../features/performance/performance_prepare_screen.dart';
import '../features/performance/performance_stage_screen.dart';
import '../features/performance/performance_review_screen.dart';
import '../features/performance/performance_takes_screen.dart';
import '../features/performance/performance_comparison_screen.dart';
import '../features/performance/performance_plan_link_screen.dart';
import '../features/performance/performance_route_observer.dart';
import '../features/audio_tools/algorithm_tools_screen.dart';
import '../features/audio_tools/algorithm_access_screen.dart';
import '../features/create/local_video_draft_screen.dart';
import '../features/home/home_screen.dart';
import '../features/inbox/domain/shared_item.dart';
import '../features/inbox/inbox_screen.dart';
import '../features/library/practice_library_screen.dart';
import '../features/library/practice_source_detail_screen.dart';
import '../features/plans/plan_overview_screen.dart';
import '../features/plans/practice_footprints_screen.dart';
import '../features/plans/plan_editor_screen.dart';
import '../features/plans/quick_plan_screen.dart';
import '../features/plans/practice_reminder_settings_screen.dart';
import '../features/plans/daily_reminders_screen.dart';
import '../features/player/application/practice_resume.dart';
import '../features/player/practice_player_screen.dart';
import '../features/profile/account_and_sync_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/profile/profile_support.dart';
import '../features/profile/device_profile_screen.dart';
import '../features/profile/app_settings_screen.dart';
import '../features/profile/practice_insights_screen.dart';
import '../features/recordings/presentation/plan_outcome_recordings_screen.dart';
import '../features/recordings/presentation/plan_capture_screen.dart';
import 'navigation/app_navigation_shell.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final GoRouter appRouter = GoRouter(
  navigatorKey: _rootNavigatorKey,
  observers: [performanceRouteObserver],
  initialLocation: '/library',
  routes: [
    GoRoute(
      path: '/profile/algorithm',
      builder: (context, state) => const AlgorithmAccessScreen(),
    ),
    GoRoute(
      path: '/audio-tools',
      builder: (context, state) => const AlgorithmToolsScreen(),
    ),
    GoRoute(
      path: '/performance/prepare',
      builder: (context, state) => PerformancePrepareRouteScreen(
        sourceId: state.uri.queryParameters['sourceId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/performance/stage',
      builder: (context, state) => PerformanceStageRouteScreen(
        sourceId: state.uri.queryParameters['sourceId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/performance/review',
      builder: (context, state) => PerformanceReviewRouteScreen(
        takeId: state.uri.queryParameters['takeId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/performance/compare',
      builder: (context, state) => PerformanceComparisonRouteScreen(
        ids: (
          sourceId: state.uri.queryParameters['sourceId'] ?? '',
          firstId: state.uri.queryParameters['firstId'] ?? '',
          secondId: state.uri.queryParameters['secondId'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/performance/plan',
      builder: (context, state) => PerformancePlanLinkScreen(
        recordingId: state.uri.queryParameters['takeId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/performance/takes',
      builder: (context, state) => PerformanceTakesScreen(
        sourceId: state.uri.queryParameters['sourceId'] ?? '',
      ),
    ),
    GoRoute(path: '/', redirect: (context, state) => '/library'),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppNavigationShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/today',
              builder: (context, state) => const HomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/library',
              builder: (context, state) => const PracticeLibraryScreen(),
              routes: [
                GoRoute(
                  path: 'source/:sourceId',
                  builder: (context, state) => PracticeSourceDetailScreen(
                    sourceId: state.pathParameters['sourceId']!,
                  ),
                  routes: [
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'practice',
                      builder: (context, state) => PracticePlayerRouteScreen(
                        openAudio: state.uri.queryParameters['tool'] == 'audio',
                        sourceId: state.pathParameters['sourceId']!,
                        segmentId: state.uri.queryParameters['segmentId'],
                        planId: state.uri.queryParameters['planId'],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/plans',
              builder: (context, state) => const PlanOverviewScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen(),
              routes: [
                GoRoute(
                  parentNavigatorKey: _rootNavigatorKey,
                  path: 'edit',
                  builder: (_, _) => const DeviceProfileScreen(),
                ),
                GoRoute(
                  parentNavigatorKey: _rootNavigatorKey,
                  path: 'feedback',
                  builder: (_, _) => const FeedbackScreen(),
                ),
                for (final article in ProfileArticle.values)
                  GoRoute(
                    parentNavigatorKey: _rootNavigatorKey,
                    path: article.name,
                    builder: (_, _) => ProfileArticleScreen(article),
                  ),
                GoRoute(
                  parentNavigatorKey: _rootNavigatorKey,
                  path: 'settings',
                  builder: (context, state) => const AppSettingsScreen(),
                ),
                GoRoute(
                  parentNavigatorKey: _rootNavigatorKey,
                  path: 'insights',
                  builder: (context, state) => const PracticeInsightsScreen(),
                ),
                GoRoute(
                  parentNavigatorKey: _rootNavigatorKey,
                  path: 'account',
                  builder: (context, state) => const AccountAndSyncScreen(),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/create',
      builder: (context, state) => CreatePracticeScreen(
        returnToPlan: state.uri.queryParameters['returnTo'] == 'plan',
      ),
      routes: [
        GoRoute(
          path: 'local/:draftId',
          builder: (context, state) => LocalVideoDraftScreen(
            draftId: state.pathParameters['draftId']!,
            origin: state.uri.queryParameters['origin'],
            returnToPlan: state.uri.queryParameters['returnTo'] == 'plan',
          ),
        ),
      ],
    ),
    GoRoute(
      path: '/inbox',
      builder: (context, state) {
        final item = state.extra;
        return InboxScreen(
          item: item is SharedItem
              ? item
              : _restoreSharedItem(state.uri.queryParameters['url']),
          returnToPlan: state.uri.queryParameters['returnTo'] == 'plan',
        );
      },
    ),
    GoRoute(
      path: '/plans/footprints',
      builder: (context, state) => const PracticeFootprintsScreen(),
    ),
    GoRoute(
      path: '/plans/quick',
      builder: (context, state) => QuickPlanScreen(
        sourceId: state.uri.queryParameters['sourceId'] ?? '',
        segmentId: state.uri.queryParameters['segmentId'],
      ),
    ),
    GoRoute(
      path: '/plans/new',
      builder: (context, state) => PlanEditorScreen(
        fromImport: state.uri.queryParameters['from'] == 'import',
        initialSourceId: state.uri.queryParameters['sourceId'],
        initialSegmentId: state.uri.queryParameters['segmentId'],
        preset: state.extra is PlanEditorPreset
            ? state.extra as PlanEditorPreset
            : null,
      ),
    ),
    GoRoute(
      path: '/plans/daily',
      builder: (_, _) => const DailyRemindersScreen(),
    ),
    GoRoute(
      path: '/plans/reminders',
      builder: (context, state) => const PracticeReminderSettingsScreen(),
    ),
    GoRoute(
      path: '/plans/:planId/reminder',
      builder: (context, state) => PracticeReminderSettingsScreen(
        planId: state.pathParameters['planId']!,
      ),
    ),
    GoRoute(
      path: '/plans/:planId/edit',
      builder: (context, state) =>
          PlanEditorScreen(planId: state.pathParameters['planId']),
    ),
    GoRoute(
      path: '/plans/:planId/record',
      builder: (_, state) => PlanCaptureScreen(
        planId: state.pathParameters['planId']!,
        draftId: state.uri.queryParameters['draft'],
      ),
    ),
    GoRoute(
      path: '/plans/:planId/recordings',
      builder: (context, state) =>
          PlanOutcomeRecordingsScreen(planId: state.pathParameters['planId']!),
    ),
    GoRoute(
      path: '/practice/:sourceId',
      builder: (context, state) {
        final extra = state.extra;
        return PracticePlayerRouteScreen(
          openAudio: state.uri.queryParameters['tool'] == 'audio',
          sourceId: state.pathParameters['sourceId']!,
          segmentId: state.uri.queryParameters['segmentId'],
          planId: state.uri.queryParameters['planId'],
          resumeBookmark: extra is String
              ? PracticeResumeBookmark.decode(extra)
              : null,
        );
      },
    ),
  ],
);

SharedItem _restoreSharedItem(String? value) {
  final uri = value == null ? null : Uri.tryParse(value);
  final isWebUri =
      uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
  return SharedItem(
    id: isWebUri ? 'restored-${value.hashCode}' : 'invalid',
    rawText: isWebUri ? value! : '',
    detectedUri: isWebUri ? uri : null,
    receivedAt: DateTime.now().toUtc(),
  );
}
