import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/study_providers.dart';
import 'package:focusforge/core/providers/todo_providers.dart';
import 'package:focusforge/core/services/local_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('to-dos count only matching tags and persist manual changes', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    await store.clearAll();
    final c = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c.dispose);
    c.read(subjectsProvider.notifier).hydrate([
      {'id': 'a', 'name': 'Maths'},
      {'id': 'b', 'name': 'History'},
    ]);
    final todos = c.read(todosProvider.notifier);
    await todos.add('Study maths for 1h 30m');
    await todos.add('History and Maths for 1 hour');
    await todos.add('Read chapter 3');
    expect(c.read(todosProvider).map((t) => t.target), [90, 0, 0]);
    void study(int maths) {
      c.read(sessionsProvider.notifier).hydrate([
        for (final id in ['', 'a', 'b'])
          FocusSession(
            id: id,
            subjectId: id,
            startedAt: DateTime.now(),
            minutes: id == 'a' ? maths : 180,
          ).toJson(),
      ]);
    }

    study(0);
    expect(c.read(todoProgressProvider).first.message, isNull);
    study(35);
    expect(c.read(todoProgressProvider).first.minutes, 35);
    expect(c.read(todoProgressProvider).first.complete, isFalse);
    study(90);
    expect(c.read(todoProgressProvider).first.complete, isTrue);
    await todos.change(c.read(todosProvider).last, remove: false);
    await todos.change(c.read(todosProvider)[1], remove: true);
    c.invalidate(todosProvider);
    expect(c.read(todosProvider), hasLength(2));
    expect(c.read(todosProvider).last.done, isTrue);
  });
}
