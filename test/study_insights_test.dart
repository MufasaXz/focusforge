import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/features/dashboard/study_insights.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
}
