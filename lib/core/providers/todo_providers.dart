import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/study.dart';
import '../utils/format.dart';
import 'app_providers.dart';
import 'goal_planner_providers.dart';
import 'study_providers.dart';

class StudyTodo {
  const StudyTodo(
    this.text, {
    this.subject,
    this.target = 0,
    this.done = false,
  });
  final String text;
  final String? subject;
  final int target;
  final bool done;
  static StudyTodo parse(String text, List<Subject> subjects) {
    final lower = text.toLowerCase();
    final matches = subjects
        .where(
          (s) =>
              s.id.isNotEmpty &&
              s.name.trim().isNotEmpty &&
              RegExp(
                r'(?:^|[^\p{L}\p{N}])' +
                    RegExp.escape(s.name.trim().toLowerCase()) +
                    r'(?=$|[^\p{L}\p{N}])',
                unicode: true,
              ).hasMatch(lower),
        )
        .toList();
    if (matches.length != 1) return StudyTodo(text);
    var minutes = 0;
    final durations = RegExp(
      r'(?<![\d.\-])(\d{1,4}(?:\.\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m)(?![a-z])',
    );
    for (final match in durations.allMatches(lower)) {
      minutes +=
          (double.parse(match[1]!) * (match[2]!.startsWith('h') ? 60 : 1))
              .round();
    }
    if (minutes < 1 || minutes > 1440) return StudyTodo(text);
    return StudyTodo(text, subject: matches.single.id, target: minutes);
  }

  Map<String, dynamic> toJson() => {
    'text': text,
    'subject': subject,
    'target': target,
    'done': done,
  };
}

final todosProvider = NotifierProvider<Todos, List<StudyTodo>>(Todos.new);

class Todos extends Notifier<List<StudyTodo>> {
  late String key;
  late String day;
  @override
  List<StudyTodo> build() {
    key = 'today.todos.${ref.watch(userProvider.select((p) => p.uid))}';
    day = ref
        .watch(focusCalendarDateProvider)
        .toIso8601String()
        .split('T')
        .first;
    final data = ref.watch(localStoreProvider).getMap(key);
    if (data?['day'] != day || data?['items'] is! List) return [];
    return [
      for (final item in (data!['items'] as List).whereType<Map>())
        if (item['text'] is String &&
            item['target'] is int &&
            (item['subject'] == null || item['subject'] is String))
          StudyTodo(
            item['text'] as String,
            subject: item['subject'] as String?,
            target: item['target'] as int,
            done: item['done'] == true,
          ),
    ];
  }

  Future<void> _save(List<StudyTodo> items) async {
    state = items;
    await ref.read(localStoreProvider).setMap(key, {
      'day': day,
      'items': items.map((t) => t.toJson()).toList(),
    });
  }

  Future<void> add(String text) => _save([
    ...state,
    StudyTodo.parse(text.trim(), ref.read(subjectsProvider)),
  ]);
  Future<void> change(StudyTodo task, {required bool remove}) => _save([
    for (final t in state)
      if (t != task)
        t
      else if (!remove)
        StudyTodo(t.text, subject: t.subject, target: t.target, done: true),
  ]);
}

class TodoProgress {
  const TodoProgress(this.task, this.minutes);
  final StudyTodo task;
  final int minutes;
  bool get complete => task.done || task.target > 0 && minutes >= task.target;
  String? get message {
    if (task.subject == null || minutes <= 0 || task.done) return null;
    return complete
        ? 'You reached your ${formatMinutes(task.target)} target!'
        : '${formatMinutes(minutes)} of ${formatMinutes(task.target)} · ${formatMinutes(task.target - minutes)} left';
  }
}

final todoProgressProvider = Provider<List<TodoProgress>>((ref) {
  final todos = ref.watch(todosProvider);
  if (todos.isEmpty) return [];
  final minutes = ref.watch(todaySubjectMinutesProvider);
  return [
    for (final task in todos)
      TodoProgress(task, task.subject == null ? 0 : minutes[task.subject] ?? 0),
  ];
});
