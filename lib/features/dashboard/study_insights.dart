import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models/study.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/chart_providers.dart';
import '../../core/providers/goal_planner_providers.dart';
import '../../core/providers/study_providers.dart';
import '../../core/services/chart_backup.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/app_page.dart';
import '../assistant/mascot/mascot.dart';
import '../assistant/mascot/mascot_rig.dart';
import '../assistant/mascot/mascot_life.dart';
import 'widgets/study_week.dart';

void openStudyInsights(BuildContext context) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => const StudyInsights()));
}

/// Calendar arithmetic keeps DST changes from splitting consecutive days.
class StudyPeriod {
  StudyPeriod(this.start, int count, Iterable<FocusSession> sessions)
    : days = List.filled(count, 0) {
    final first = DateTime.utc(start.year, start.month, start.day);
    for (final session in sessions) {
      final at = session.startedAt;
      final i = DateTime.utc(
        at.year,
        at.month,
        at.day,
      ).difference(first).inDays;
      if (!session.completed || session.minutes <= 0 || i < 0 || i >= count) {
        continue;
      }
      days[i] += session.minutes;
      if (session.subjectId.isNotEmpty) {
        subjects.update(
          session.subjectId,
          (v) => v + session.minutes,
          ifAbsent: () => session.minutes,
        );
      }
    }
    var streak = 0;
    for (final value in days) {
      streak = value == 0 ? 0 : streak + 1;
      longest = math.max(longest, streak);
      if (value > 0) active++;
      total += value;
    }
  }
  final DateTime start;
  final List<int> days;
  final subjects = <String, int>{};
  int longest = 0, active = 0, total = 0;
  int get average => active == 0 ? 0 : (total / active).round();
  String? get top => subjects.keys.isEmpty
      ? null
      : subjects.keys.reduce((a, b) => subjects[a]! >= subjects[b]! ? a : b);
}

class StudyInsights extends ConsumerStatefulWidget {
  const StudyInsights({super.key});
  @override
  ConsumerState<StudyInsights> createState() => _InsightsState();
}

class _InsightsState extends ConsumerState<StudyInsights> {
  bool monthly = false;
  DateTime? selection;
  final rig = MascotRig();
  late final life = MascotLife(rig);
  @override
  void dispose() {
    life.dispose();
    rig.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      life.stop();
    } else {
      life.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.watch(focusCalendarDateProvider);
    final week = ref.watch(weekStudyProvider);
    final data = ref
        .watch(chartSessionsProvider)
        .where(
          (s) =>
              s.completed &&
              s.minutes > 0 &&
              s.startedAt.isBefore(
                DateTime(today.year, today.month, today.day + 1),
              ),
        )
        .toList();
    final months = {
      for (final s in data) DateTime(s.startedAt.year, s.startedAt.month),
    }.toList()..sort();
    final current = DateTime(today.year, today.month);
    if (months.isEmpty) months.add(current);
    final month = months.contains(selection) ? selection! : months.last;
    final start = monthly ? month : week.monday;
    final count = monthly ? DateTime(month.year, month.month + 1, 0).day : 7;
    final period = StudyPeriod(start, count, data);
    final previous = monthly
        ? DateTime(month.year, month.month - 1)
        : DateTime(start.year, start.month, start.day - 7);
    final elapsed = monthly
        ? (month == current ? today.day : count)
        : today.weekday;
    final compareDays = monthly
        ? math.min(elapsed, DateTime(month.year, month.month, 0).day)
        : elapsed;
    final prior = StudyPeriod(previous, compareDays, data).total;
    final comparable = period.days
        .take(compareDays)
        .fold<int>(0, (v, d) => v + d);
    final change = prior == 0
        ? null
        : ((comparable - prior) * 100 / prior).round();
    final names = {for (final s in ref.watch(subjectsProvider)) s.id: s.name};
    final top =
        names[period.top] ??
        data
            .where((s) => s.subjectId == period.top && s.label.isNotEmpty)
            .firstOrNull
            ?.label;
    final praise = top == null
        ? 'Nice work on ${period.active} study ${period.active == 1 ? 'day' : 'days'}!'
        : 'You spent the most time on $top — ${formatMinutes(period.subjects[period.top]!)}.';
    final advice = switch (change) {
      null => 'Keep showing up!',
      > 0 => 'That’s $change% more study overall. Great progress!',
      < 0 => 'A little less time overall. Try a short review today.',
      _ => 'You kept a steady pace!',
    };
    final coach = period.total == 0
        ? 'Start with one short block. I’ll keep track here.'
        : '$praise $advice';
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 350);
    final maxMinutes = math.max(1, math.max(prior, comparable));
    Widget bar(String title, int minutes, Color color) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(title)),
              Text(formatMinutes(minutes)),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            duration: duration,
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: minutes / maxMinutes),
            builder: (_, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: 9,
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ],
      ),
    );
    return AppPage(
      title: 'Study insights',
      onBack: () => Navigator.of(context).pop(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Week')),
              ButtonSegment(value: true, label: Text('Month')),
            ],
            selected: {monthly},
            onSelectionChanged: (s) => setState(() => monthly = s.single),
          ),
          if (monthly)
            DropdownButton<DateTime>(
              isExpanded: true,
              value: month,
              items: [
                for (final m in months)
                  DropdownMenuItem(
                    value: m,
                    child: Text(DateFormat.yMMMM().format(m)),
                  ),
              ],
              onChanged: (m) => setState(() => selection = m),
            ),
          const SizedBox(height: 18),
          Row(
            children: [
              Mascot(rig: rig, width: 56),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: duration,
                  child: Text(coach, key: ValueKey(coach)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          AnimatedSwitcher(
            duration: duration,
            child: Column(
              key: ValueKey((monthly, start)),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  formatMinutes(period.total),
                  style: theme.textTheme.headlineMedium,
                ),
                Text(monthly ? DateFormat.yMMMM().format(start) : 'This week'),
                const SizedBox(height: 16),
                if (monthly)
                  _Heatmap(period: period, duration: duration)
                else ...[
                  StudyWeekChart(
                    week: week,
                    named: week.subjects.take(3).toList(),
                    today: today.weekday - 1,
                    height: 148,
                  ),
                  if (week.subjects.isNotEmpty)
                    SubjectLegend(subjects: week.subjects.take(3).toList()),
                ],
                const SizedBox(height: 16),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.timer_outlined),
                        title: const Text('Average per study day'),
                        subtitle: Text(formatMinutes(period.average)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.menu_book_rounded),
                        title: const Text('Top subject'),
                        subtitle: Text(top ?? 'No tagged subject'),
                      ),
                      ListTile(
                        leading: const Icon(
                          Icons.local_fire_department_outlined,
                        ),
                        title: const Text('Longest streak'),
                        subtitle: Text(
                          '${period.longest} ${period.longest == 1 ? 'day' : 'days'}',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  change == null
                      ? 'No previous study to compare'
                      : change == 0
                      ? 'Same study time'
                      : '${change > 0 ? '+' : ''}$change% vs previous ${monthly ? 'month' : 'week'}',
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  'Comparing the first $compareDays ${compareDays == 1 ? 'day' : 'days'} of each period',
                ),
                bar(
                  monthly ? DateFormat.yMMM().format(previous) : 'Last week',
                  prior,
                  theme.colorScheme.secondary,
                ),
                bar(
                  monthly ? DateFormat.yMMM().format(start) : 'This week',
                  comparable,
                  theme.colorScheme.primary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (ref.watch(accountUidProvider) != null)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Back up study charts'),
              subtitle: const Text(
                'Save daily minutes by subject privately to your account for reinstall. No session times or notes. Turn off to remove these totals on the next sync.',
              ),
              value: ref.watch(chartBackupProvider),
              onChanged: (enabled) async {
                final store = ref.read(localStoreProvider);
                await store.setBool(ChartBackup.consent, enabled);
                if (!enabled) await store.remove(ChartBackup.key);
              },
            )
          else
            const Text(
              'Sign in and enable chart backup to restore daily totals after reinstall.',
            ),
        ],
      ),
    );
  }
}

class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.period, required this.duration});
  final StudyPeriod period;
  final Duration duration;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final peak = period.days.fold<int>(1, math.max);
    final offset = period.start.weekday - 1;
    return Column(
      children: [
        Table(
          children: [
            TableRow(
              children: [
                for (final label in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                  Center(child: Text(label)),
              ],
            ),
            for (int i = -offset; i < period.days.length; i += 7)
              TableRow(
                children: [
                  for (int d = i; d < i + 7; d++)
                    if (d < 0 || d >= period.days.length)
                      const SizedBox.shrink()
                    else
                      Tooltip(
                        message:
                            'Day ${d + 1} · ${formatMinutes(period.days[d])}',
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: 0,
                              end: period.days[d] == 0
                                  ? 0
                                  : .3 + .7 * period.days[d] / peak,
                            ),
                            duration: duration,
                            curve: Curves.easeOut,
                            builder: (_, v, _) {
                              final color = Color.lerp(
                                cs.surfaceContainerHighest,
                                const Color(0xff24ae70),
                                v,
                              )!;
                              return Container(
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: FittedBox(
                                  child: Text(
                                    '${d + 1}',
                                    style: TextStyle(
                                      color: color.computeLuminance() > .18
                                          ? Colors.black
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                ],
              ),
          ],
        ),
        Text(
          'Green marks study days · peak ${formatMinutes(peak == 1 && period.total == 0 ? 0 : peak)}',
        ),
      ],
    );
  }
}
