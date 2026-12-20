import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/todo_providers.dart';

class TodayTodos extends ConsumerWidget {
  const TodayTodos({super.key, this.compact = false});
  final bool compact;
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    var value = '';
    final notifier = ref.read(todosProvider.notifier);
    final day = notifier.day;
    final key = notifier.key;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New to-do'),
        scrollable: true,
        content: TextField(
          autofocus: true,
          maxLength: 140,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (s) => value = s,
          onSubmitted: (s) => Navigator.pop(ctx, s),
          decoration: const InputDecoration(
            hintText: 'Study Maths for 1h 30m',
            helperText: 'Use a saved subject name and duration to track tagged focus time.',
            helperMaxLines: 4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (context.mounted &&
        text != null &&
        text.trim().isNotEmpty &&
        notifier.key == key &&
        notifier.day == day) {
      await notifier.add(text);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(todoProgressProvider);
    if (compact && entries.isEmpty) return const SizedBox.shrink();
    return Material(
      color: Colors.transparent,
      child: Column(
        children: [
          if (compact)
            const Padding(
              padding: EdgeInsets.only(top: 20, bottom: 10),
              child: Divider(height: 1),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  'To-dos',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Add to-do',
                onPressed: () => _add(context, ref),
                icon: const Icon(Icons.add_circle_outline_rounded),
              ),
            ],
          ),
          for (final (i, entry) in entries.indexed) ...[
            if (!compact && i > 0)
              const FractionallySizedBox(
                widthFactor: .8,
                child: Divider(height: 1),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              visualDensity: const VisualDensity(vertical: -2),
              leading: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                child: Icon(
                  entry.complete
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  key: ValueKey(entry.complete),
                  color: entry.complete ? Colors.green : null,
                ),
              ),
              title: Text(
                entry.task.text,
                style: TextStyle(
                  decoration: entry.complete
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
              subtitle: entry.message != null
                  ? Text('Pip · ${entry.message}')
                  : !compact && entry.task.subject != null && !entry.complete
                  ? const Text(
                      'Pip · Nice plan! Tag this subject to track your progress.',
                    )
                  : null,
              onTap: () async {
                final remove = await showModalBottomSheet<bool>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!entry.complete)
                          ListTile(
                            leading: const Icon(Icons.done),
                            title: const Text('Done'),
                            onTap: () => Navigator.pop(ctx, false),
                          ),
                        ListTile(
                          leading: const Icon(Icons.delete_outline),
                          title: const Text('Remove'),
                          onTap: () => Navigator.pop(ctx, true),
                        ),
                      ],
                    ),
                  ),
                );
                if (context.mounted && remove != null) {
                  await ref
                      .read(todosProvider.notifier)
                      .change(entry.task, remove: remove);
                }
              },
            ),
          ],
          if (compact)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Divider(height: 1),
            ),
        ],
      ),
    );
  }
}
