import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../domain/practice_plan/daily_reminders.dart';
import 'widgets/plan_components.dart';
import 'practice_plan_providers.dart';

class PracticeReminderNavigation extends ConsumerStatefulWidget {
  const PracticeReminderNavigation({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<PracticeReminderNavigation> createState() =>
      _PracticeReminderNavigationState();
}

class _PracticeReminderNavigationState
    extends ConsumerState<PracticeReminderNavigation> {
  static const _channel = MethodChannel(
    'com.guitarpal/practice_reminder_navigation',
  );

  bool _listening = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'reminderOpened') await _openPendingPlan();
      });
      _listening = true;
      unawaited(_openPendingPlan());
    });
  }

  Future<void> _openPendingPlan() async {
    final String? planId;
    try {
      planId = await _channel.invokeMethod<String>('takePendingPlanId');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (!mounted || planId == null) return;

    if (DailyReminders.isDaily(planId)) {
      if (appRouter.state.uri.path != '/plans') appRouter.go('/plans');
      return;
    }
    String location;
    try {
      final plan = await ref
          .read(practicePlanRepositoryProvider)
          .getById(planId);
      location = plan == null ? '/plans' : planPlayerLocation(plan);
    } on Exception {
      location = '/plans';
    }
    if (!mounted) return;
    final current = appRouter.state.uri;
    final target = Uri.parse(location);
    if (current.path == target.path &&
        current.queryParameters['planId'] == target.queryParameters['planId'] &&
        current.queryParameters['segmentId'] ==
            target.queryParameters['segmentId']) {
      return;
    }
    unawaited(appRouter.push<void>(location));
  }

  @override
  void dispose() {
    if (_listening) _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
