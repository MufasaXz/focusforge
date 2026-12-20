import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusforge/core/providers/todo_providers.dart';
import 'package:focusforge/features/dashboard/widgets/today_todos.dart';

void main() {
  for (final compact in [true, false]) {
    testWidgets(
      'To-dos keep 48dp targets and wrap progress, compact=$compact',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              todoProgressProvider.overrideWithValue([
                TodoProgress(
                  const StudyTodo('Study maths', done: true),
                  0,
                ),
                TodoProgress(const StudyTodo('Read notes'), 0),
                TodoProgress(
                  const StudyTodo(
                    'Study maths for 2 hours and review last week’s notes',
                    subject: 'maths',
                    target: 120,
                  ),
                  50,
                ),
              ]),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(width: 320, child: TodayTodos(compact: compact)),
              ),
            ),
          ),
        );
        final rows = find.byType(ListTile);
        expect(rows, findsNWidgets(3));
        expect(tester.getSize(rows.at(0)).height, 48);
        expect(tester.getSize(rows.at(1)).height, 48);
        expect(tester.getSize(rows.at(2)).height, greaterThan(48));
        expect(find.textContaining('Pip ·'), findsOneWidget);
        await tester.tap(rows.at(1));
        await tester.pumpAndSettle();
        expect(find.text('Done'), findsOneWidget);
        expect(find.text('Remove'), findsOneWidget);
      },
    );
  }
}
