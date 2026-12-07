import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/models/social.dart';
import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/models/study_avatar.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/social_providers.dart';
import 'package:focusforge/core/providers/study_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/features/focus/custom_plan_sheet.dart';
import 'package:focusforge/features/focus/subject_picker.dart';
import 'package:focusforge/features/settings/notifications_screen.dart';
import 'package:focusforge/shared/widgets/avatars/study_portrait.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStore store;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    store = await LocalStore.open();
  });

  setUp(() async {
    await store.clearAll();
  });

  test('CustomPlan supports custom break lengths and cycle count', () {
    const plan = CustomPlan(
      goalMinutes: 240,
      focusMinutes: 45,
      shortBreakMinutes: 7,
      longBreakMinutes: 22,
      segments: 3,
    );
    expect(plan.shortBreak, 7);
    expect(plan.longBreak, 22);
    expect(plan.cadence, 3);

    final roundTrip = CustomPlan.fromJson(plan.toJson());
    expect(roundTrip, isNotNull);
    expect(roundTrip!.shortBreak, 7);
    expect(roundTrip.longBreak, 22);
    expect(roundTrip.cadence, 3);

    final preset = roundTrip.toPreset();
    expect(preset.shortBreak, 7);
    expect(preset.longBreak, 22);
    expect(preset.segments, 3);
  });

  testWidgets('CustomPlanSheet reveals break & cycle sliders when toggled on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    CustomPlan? saved;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  saved = await showCustomPlanSheet(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Custom breaks & cycles'), findsOneWidget);
    await tester.tap(find.text('Custom breaks & cycles'));
    await tester.pumpAndSettle();

    expect(find.text('Short break'), findsOneWidget);
    expect(find.text('Long break'), findsOneWidget);
    expect(find.text('Blocks before long break'), findsOneWidget);

    await tester.ensureVisible(find.text('Use this plan'));
    await tester.tap(find.text('Use this plan'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.shortBreakMinutes, isNotNull);
    expect(saved!.longBreakMinutes, isNotNull);
    expect(saved!.segments, isNotNull);
  });

  testWidgets('SubjectPicker shows only subject name without minutes today', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(subjectsProvider.notifier).add(
      const Subject(
        id: 'math',
        name: 'Mathematics',
        icon: Icons.calculate_rounded,
        color: Colors.blue,
      ),
    );
    await container.read(sessionsProvider.notifier).record(
      FocusSession(
        id: 's1',
        subjectId: 'math',
        startedAt: DateTime.now(),
        minutes: 90,
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: SubjectPicker(accent: Colors.blue)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mathematics'), findsOneWidget);
    expect(find.text('90m'), findsNothing);
    expect(find.text('90 min'), findsNothing);
  });

  testWidgets('NotificationsScreen exposes reminder and timer sound toggles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: NotificationsScreen()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Reminder notification sound'), findsOneWidget);
    expect(find.text('Timer completion sound'), findsOneWidget);
    expect(container.read(notificationsProvider).reminderSound, isTrue);
    expect(container.read(notificationsProvider).timerEndSound, isTrue);

    await tester.tap(find.text('Reminder notification sound'));
    await tester.pumpAndSettle();
    expect(container.read(notificationsProvider).reminderSound, isFalse);

    await tester.tap(find.text('Timer completion sound'));
    await tester.pumpAndSettle();
    expect(container.read(notificationsProvider).timerEndSound, isFalse);

    final restored = NotificationPrefs.fromJson(
      store.getMap(StoreKeys.notifications)!,
    );
    expect(restored.reminderSound, isFalse);
    expect(restored.timerEndSound, isFalse);
  });

  testWidgets('All 11 StudyAvatar portraits have unique kinds and paint cleanly', (
    tester,
  ) async {
    expect(StudyAvatar.values.map((a) => a.kind).toSet().length, 11);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: [
              for (final avatar in StudyAvatar.values)
                StudyPortrait(avatar: avatar, size: 64),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
