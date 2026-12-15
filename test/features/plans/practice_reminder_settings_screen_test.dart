import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:guitar_pal/core/database/app_database.dart' as db;
import 'package:guitar_pal/core/database/database_providers.dart';
import 'package:guitar_pal/core/platform/practice_reminder_gateway.dart';
import 'package:guitar_pal/domain/practice_plan/calendar_date.dart';
import 'package:guitar_pal/domain/practice_plan/practice_plan.dart';
import 'package:guitar_pal/domain/practice_plan/daily_reminders.dart';
import 'package:guitar_pal/domain/practice_plan/reminder_time.dart';
import 'package:guitar_pal/domain/practice_source/practice_source.dart';
import 'package:guitar_pal/features/library/data/drift_practice_source_repository.dart';
import 'package:guitar_pal/features/plans/data/drift_practice_plan_repository.dart';
import 'package:guitar_pal/features/plans/daily_reminders_screen.dart';
import 'package:guitar_pal/features/plans/data/daily_reminder_store.dart';
import 'package:guitar_pal/features/plans/practice_reminder_providers.dart';
import 'package:guitar_pal/features/plans/practice_reminder_settings_screen.dart';

final _saveReminder = find.byKey(const Key('save_reminder_settings'));
final _cancelReminder = find.byKey(const Key('cancel_reminder_settings'));

void main() {
  testWidgets(
    'daily permission denial retains preferences without creating a plan',
    (tester) async {
      final database = db.AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final store = _DailyStore();
      final gateway = _FakeReminderGateway()
        ..permission = ReminderPermissionStatus.denied;
      final results = <String?>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            practiceReminderGatewayProvider.overrideWithValue(gateway),
            dailyReminderStoreProvider.overrideWithValue(store),
          ],
          child: PracticeReminderCoordinator(
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async => results.add(
                      await Navigator.of(context).push<String>(
                        MaterialPageRoute(
                          builder: (_) => const DailyRemindersScreen(),
                        ),
                      ),
                    ),
                    child: const Text('设置'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.pumpAndSettle();
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      expect(gateway.daily.schedules, isEmpty);
      await tap(find.text('设置'));
      final morning = find.byKey(const Key('daily_morning'));
      expect(tester.widget<SwitchListTile>(morning).value, isFalse);
      expect(tester.widget<SwitchListTile>(morning).onChanged, isNull);
      await tap(find.byKey(const Key('daily_enabled')));
      expect(tester.widget<SwitchListTile>(morning).value, isTrue);
      await tap(find.byKey(const Key('daily_evening')));
      await tap(find.byKey(const Key('daily_morning')));
      expect(find.text('请至少选择一个时段，或关闭早晚通知'), findsOneWidget);
      await tap(find.byKey(const Key('daily_morning')));
      await tap(find.byKey(const Key('daily_save')));
      expect(results.single, contains('允许通知'));
      expect(gateway.permissionRequests, 1);
      expect(gateway.daily.summary, '08:50');
      expect(store.settings.evening, isFalse);
      await tap(find.text('设置'));
      await tap(find.byKey(const Key('daily_enabled')));
      await tap(find.byKey(const Key('daily_save')));
      expect(gateway.daily.schedules, isEmpty);
      expect(gateway.permissionRequests, 1);
      expect(gateway.lastSynchronizedPlans, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('empty reminder center offers to create a plan', (tester) async {
    final database = db.AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const PracticeReminderSettingsScreen(),
        ),
        GoRoute(
          path: '/plans/new',
          builder: (_, _) => const Scaffold(body: Text('计划编辑器哨兵')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有可设置提醒的练习计划。'), findsOneWidget);
    await tester.ensureVisible(find.text('新建计划'));
    await tester.tap(find.text('新建计划'));
    await tester.pumpAndSettle();
    expect(find.text('计划编辑器哨兵'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('enables and disables a reminder outside the plan editor', (
    tester,
  ) async {
    final database = db.AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final gateway = _FakeReminderGateway();
    await _seedPlan(database);
    await _pumpSettings(tester, database, gateway);

    expect(find.text('0 / 1 个计划已开启'), findsOneWidget);
    final switchFinder = find.byKey(
      const ValueKey('plan_reminder_switch_plan-1'),
    );
    expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(gateway.permissionRequests, 0);
    expect(gateway.lastSynchronizedPlans.single.reminderTime, isNull);
    await tester.tap(_cancelReminder);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    await tester.tap(_saveReminder);
    await tester.pumpAndSettle();

    expect(gateway.permissionRequests, 1);
    expect(find.text('1 / 1 个计划已开启'), findsOneWidget);
    final enabledPlan = await DriftPracticePlanRepository(database)
        .getById('plan-1');
    expect(enabledPlan?.reminderTime?.hhmm, '20:00');
    expect(gateway.lastSynchronizedPlans.single.reminderTime?.hhmm, '20:00');

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();

    expect(find.text('0 / 1 个计划已开启'), findsOneWidget);
    final disabledPlan = await DriftPracticePlanRepository(database)
        .getById('plan-1');
    expect(disabledPlan?.reminderTime, isNull);
    expect(gateway.lastSynchronizedPlans.single.reminderTime, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('refreshes system settings and keeps a denied reminder saved', (
    tester,
  ) async {
    final database = db.AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final gateway = _FakeReminderGateway()
      ..permission = ReminderPermissionStatus.denied;
    await _seedPlan(database);
    await _pumpSettings(tester, database, gateway);

    final switchFinder = find.byKey(
      const ValueKey('plan_reminder_switch_plan-1'),
    );
    await tester.ensureVisible(switchFinder);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    await tester.tap(_saveReminder);
    await tester.pumpAndSettle();

    expect(gateway.permissionRequests, 1);
    expect(gateway.lastSynchronizedPlans.single.reminderTime?.hhmm, '20:00');
    expect(find.textContaining('下次预定提醒'), findsOneWidget);
    final notificationSettings = find.text('打开通知设置');
    await tester.ensureVisible(notificationSettings);
    await tester.tap(notificationSettings);
    expect(gateway.notificationSettingsOpened, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    gateway
      ..permission = ReminderPermissionStatus.granted
      ..exactAlarmsAllowed = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(notificationSettings, findsNothing);
    expect(gateway.lastSynchronizedPlans.single.reminderTime?.hhmm, '20:00');
    final exactAlarmSettings = find.text('允许准点提醒');
    await tester.ensureVisible(exactAlarmSettings);
    await tester.tap(exactAlarmSettings);
    expect(gateway.exactAlarmSettingsOpened, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('weekday and wheel editor fits a compact phone at large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final database = db.AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final initial = ReminderTime(hour: 23, minute: 59);
    await _seedPlan(database, reminderTime: initial);
    await _pumpSettings(tester, database, _FakeReminderGateway());
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tap(find.byKey(const ValueKey('plan_reminder_edit_plan-1')));
    expect(find.byType(FilterChip), findsNWidgets(7));
    await tap(find.byKey(const Key('reminder_editor_time')));
    expect(find.text('手动输入'), findsOneWidget);
    await tap(find.text('确定时间'));
    await tap(_saveReminder);
    expect(
      (await DriftPracticePlanRepository(database).getById('plan-1'))!
          .reminderTime,
      initial,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('previews and saves both parts of a reminder together', (
    tester,
  ) async {
    final database = db.AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final gateway = _FakeReminderGateway()
      ..permission = ReminderPermissionStatus.denied;
    final reminder = ReminderTime(hour: 19, minute: 35);
    await _seedPlan(database, reminderTime: reminder);
    final repository = DriftPracticePlanRepository(database);
    final original = (await repository.getById('plan-1'))!;
    final newDate = original.startDate.addDays(1);
    await _pumpSettings(tester, database, gateway);

    final edit = find.byKey(const ValueKey('plan_reminder_edit_plan-1'));
    final originalDay = find.byKey(
      ValueKey('reminder_weekday_${original.startDate.weekday}'),
    );
    final newDay = find.byKey(ValueKey('reminder_weekday_${newDate.weekday}'));
    final scheduledDate = '${newDate.year}/${newDate.month}/${newDate.day}';
    await tester.ensureVisible(edit);
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(originalDay).selected, isTrue);
    await tester.tap(originalDay);
    await tester.pumpAndSettle();
    expect(tester.widget<ButtonStyleButton>(_saveReminder).onPressed, isNull);
    await tester.tap(newDay);
    await tester.tap(_cancelReminder);
    await tester.pumpAndSettle();
    expect((await repository.getById('plan-1'))!.repeatWeekdays, {
      original.startDate.weekday,
    });

    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(originalDay);
    await tester.tap(newDay);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reminder_editor_time')));
    await tester.pumpAndSettle();
    expect(find.text('确定时间'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reminder_time_input')));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '18');
    await tester.enterText(fields.at(1), '10');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    final preview = find.textContaining(
      RegExp('下次预定提醒 · $scheduledDate .+ 18:10'),
    );
    expect(preview, findsOneWidget);
    final draft = (await repository.getById('plan-1'))!;
    expect(draft.repeatWeekdays, original.repeatWeekdays);
    expect(draft.reminderTime, reminder);
    final syncCount = gateway.synchronizations;

    await tester.tap(_saveReminder);
    await tester.pumpAndSettle();

    final saved = (await repository.getById('plan-1'))!;
    expect(saved.repeatWeekdays, {newDate.weekday});
    expect(saved.startDate, original.startDate);
    expect(saved.endDate, original.endDate);
    expect(saved.reminderTime?.hhmm, '18:10');
    expect(gateway.permissionRequests, 0);
    expect(gateway.synchronizations, syncCount + 1);
    expect(gateway.lastSynchronizedPlans.single.repeatWeekdays, {
      newDate.weekday,
    });
    expect(gateway.lastSynchronizedPlans.single.reminderTime?.hhmm, '18:10');
    expect(preview, findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });
}

Future<void> _seedPlan(
  db.AppDatabase database, {
  ReminderTime? reminderTime,
}) async {
  final now = DateTime.now();
  final tomorrow = CalendarDate.fromDateTime(now).addDays(1);
  await DriftPracticeSourceRepository(database).save(
    PracticeSource(
      id: 'source-1',
      platform: SourcePlatform.local,
      kind: SourceKind.video,
      title: '测试曲目',
      createdAt: now,
      updatedAt: now,
    ),
  );
  await DriftPracticePlanRepository(database).save(
    PracticePlan(
      id: 'plan-1',
      name: '晚间练习',
      sourceId: 'source-1',
      goal: const PracticeGoal.loops(5),
      startDate: tomorrow,
      endDate: tomorrow.addDays(10),
      repeatWeekdays: {tomorrow.weekday},
      reminderTime: reminderTime,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

Future<void> _pumpSettings(
  WidgetTester tester,
  db.AppDatabase database,
  PracticeReminderGateway gateway,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        practiceReminderGatewayProvider.overrideWithValue(gateway),
        dailyReminderProvider.overrideWith((ref) => const DailyReminders()),
      ],
      child: const PracticeReminderCoordinator(
        child: MaterialApp(home: PracticeReminderSettingsScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final class _DailyStore extends DailyReminderStore {
  DailyReminders settings = const DailyReminders();
  @override
  Future<DailyReminders> load() async => settings;
  @override
  Future<void> save(DailyReminders value) async => settings = value;
}

final class _FakeReminderGateway extends MethodChannelPracticeReminderGateway {
  ReminderPermissionStatus permission = ReminderPermissionStatus.granted;
  bool exactAlarmsAllowed = true;
  int permissionRequests = 0;
  int notificationSettingsOpened = 0;
  int exactAlarmSettingsOpened = 0;
  int synchronizations = 0;
  DailyReminders daily = const DailyReminders();
  List<PracticePlan> lastSynchronizedPlans = [];

  @override
  Future<ReminderPermissionStatus> requestPermission() async {
    permissionRequests += 1;
    return permission;
  }

  @override
  Future<ReminderPermissionStatus> getPermissionStatus() async => permission;

  @override
  Future<bool> canScheduleExactAlarms() async => exactAlarmsAllowed;

  @override
  Future<bool> openNotificationSettings() async {
    notificationSettingsOpened += 1;
    return true;
  }

  @override
  Future<bool> openExactAlarmSettings() async {
    exactAlarmSettingsOpened += 1;
    return true;
  }

  @override
  Future<void> synchronize(
    Iterable<PracticePlan> plans, {
    DailyReminders daily = const DailyReminders(),
  }) async {
    this.daily = daily;
    synchronizations += 1;
    lastSynchronizedPlans = plans.toList();
  }
}
