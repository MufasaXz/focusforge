import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/goal_planner_providers.dart';
import 'package:focusforge/core/providers/study_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/utils/format.dart';
import 'package:focusforge/features/dashboard/study_insights.dart';
import 'package:focusforge/features/dashboard/widgets/study_week.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Wednesday extends FocusCalendarDateNotifier {
  @override
  DateTime build() => DateTime(2026, 12, 9);
}

void main() {
  test('calendar month handles leap days, gaps, and untagged study', () {
    final period = StudyPeriod(DateTime(2024, 2), 29, [
      for (final day in [1, 28, 29, 30])
        FocusSession(
          id: '$day',
          subjectId: day == 1 ? '' : 'math',
          startedAt: DateTime(2024, 2, day),
          minutes: day == 1 ? 90 : 30,
        ),
    ]);
    expect(period.total, 150);
    expect(period.longest, 2);
    expect(period.top, 'math');
    expect(period.average, 50);
  });
  testWidgets('switch to monthly heatmap on a small screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: StudyInsights()),
      ),
    );
    await tester.tap(find.text('Month'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Table), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('restored daily totals say nothing about the time of day', () {
    FocusSession at(String id, int hour, int minutes) => FocusSession(
      id: id,
      subjectId: 'math',
      startedAt: DateTime(2026, 12, 1, hour),
      minutes: minutes,
    );
    expect(
      studyDayparts([
        at('a', 5, 10),
        at('b', 12, 20),
        at('c', 17, 30),
        at('d', 22, 40),
        at('e', 2, 5),
        at('chart-phone-2026-12-01-math', 12, 500),
      ]),
      [10, 20, 30, 45],
    );
  });

  test('a past week is drawn from its own days only', () {
    final week = studyWeekFrom(DateTime(2026, 12, 7), [
      for (final day in [6, 7, 13, 14])
        FocusSession(
          id: '$day',
          subjectId: 'math',
          startedAt: DateTime(2026, 12, day, 9),
          minutes: day,
        ),
    ], const []);
    expect(week.total, 20);
    expect(week.days.first, {'math': 7});
    expect(week.days.last, {'math': 13});
    expect(week.recentPeak, 0);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('steps back through weeks and months at ${scale}x', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      tester.view.physicalSize = const Size(320, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          focusCalendarDateProvider.overrideWith(_Wednesday.new),
        ],
      );
      addTearDown(container.dispose);
      container.read(sessionsProvider.notifier).hydrate([
        for (final (day, minutes) in [(8, 90), (1, 60), (3, 45), (-20, 30)])
          FocusSession(
            id: '$day',
            subjectId: '',
            startedAt: DateTime(2026, 12, day, 9),
            minutes: minutes,
          ).toJson(),
      ]);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const StudyInsights(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Tuesday against last Tuesday; last Thursday is still to come.
      expect(find.text('+50% vs the week before'), findsOneWidget);
      IconButton button(IconData icon) =>
          tester.widget(find.widgetWithIcon(IconButton, icon));
      expect(button(Icons.chevron_right_rounded).onPressed, isNull);

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Last week'), findsWidgets);
      expect(find.text(formatMinutes(105)), findsWidgets);
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pumpAndSettle();
      expect(find.text('+50% vs the week before'), findsOneWidget);

      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(find.text(formatMinutes(195)), findsWidgets);
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();
      expect(find.text('November 2026'), findsWidgets);
      // Nothing was logged before November, so there is nowhere to go.
      expect(button(Icons.chevron_left_rounded).onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
