import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../core/localization/app_strings.dart';
import '../../core/models/study.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/chart_providers.dart';
import '../../core/providers/goal_planner_providers.dart';
import '../../core/providers/study_providers.dart';
import '../../core/services/chart_backup.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/app_page.dart';
import '../../shared/widgets/app_segmented_control.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/icon_badge.dart';
import '../assistant/brain/study_snapshot.dart';
import '../assistant/mascot/mascot.dart';
import '../assistant/mascot/mascot_rig.dart';
import '../assistant/mascot/mascot_life.dart';
import 'widgets/day_summary_sheet.dart';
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

  /// The index of the busiest day, or null when nothing was studied.
  int? get best => total == 0 ? null : days.indexOf(days.reduce(math.max));
  int get average => active == 0 ? 0 : (total / active).round();
  String? get top => subjects.keys.isEmpty
      ? null
      : subjects.keys.reduce((a, b) => subjects[a]! >= subjects[b]! ? a : b);
}

/// Minutes studied in each part of the day, as Pip counts them.
/// Morning from 5, afternoon from 12, evening from 17, night from 22.
List<int> studyDayparts(Iterable<FocusSession> sessions) {
  final parts = [0, 0, 0, 0];
  for (final session in sessions) {
    // A restored daily total has a date but no real time of day.
    if (session.id.startsWith('chart-')) continue;
    if (!session.completed || session.minutes <= 0) continue;
    parts[StudySnapshot.daypartOf(session.startedAt.hour)] += session.minutes;
  }
  return parts;
}

/// How the user's study adds up, a week or a month at a time: the total and
/// its days, what it went on, when it happened, and how it compares with the
/// stretch before.
class StudyInsights extends ConsumerStatefulWidget {
  const StudyInsights({super.key});
  @override
  ConsumerState<StudyInsights> createState() => _InsightsState();
}

class _InsightsState extends ConsumerState<StudyInsights> {
  /// Subjects given a colour of their own; the rest share one neutral.
  static const _named = 5;

  bool _monthly = false;

  /// How many weeks or months before the current one is on screen.
  int _back = 0;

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

  DateTime _start(DateTime today, int back) => _monthly
      ? DateTime(today.year, today.month - back)
      : DateTime(
          today.year,
          today.month,
          today.day - (today.weekday - 1) - 7 * back,
        );

  /// "This week", "Last week", then the dates themselves.
  String _title(BuildContext context, DateTime start) {
    if (_monthly) {
      return _back == 0 ? context.tr('This month') : formatMonth(start);
    }
    return switch (_back) {
      0 => context.tr('This week'),
      1 => context.tr('Last week'),
      _ => _range(start),
    };
  }

  String _range(DateTime start) {
    final end = DateTime(start.year, start.month, start.day + 6);
    return '${formatDayMonth(start)} – ${formatDayMonth(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(focusCalendarDateProvider);
    final catalogue = ref.watch(subjectsProvider);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final data = [
      for (final s in ref.watch(chartSessionsProvider))
        if (s.completed && s.minutes > 0 && s.startedAt.isBefore(tomorrow)) s,
    ];
    final start = _start(today, _back);
    final end = _back == 0 ? tomorrow : _start(today, _back - 1);
    final count = _monthly ? DateTime(start.year, start.month + 1, 0).day : 7;
    final elapsed = _back > 0
        ? count
        : _monthly
        ? today.day
        : today.weekday;
    final period = StudyPeriod(start, count, data);
    final inPeriod = [
      for (final s in data)
        if (!s.startedAt.isBefore(start) && s.startedAt.isBefore(end)) s,
    ];
    final subjects = studySubjects(inPeriod, catalogue);
    final named = subjects.take(_named).toList();
    final dayparts = studyDayparts(inPeriod);
    final hasEarlier = data.any((s) => s.startedAt.isBefore(start));

    // Like with like: a week in progress is held against the same days of
    // the one before, never against all seven.
    final before = _start(today, _back + 1);
    final beforeCount = _monthly
        ? DateTime(before.year, before.month + 1, 0).day
        : 7;
    final sameDays = math.min(elapsed, beforeCount);
    final prior = StudyPeriod(before, sameDays, data).total;
    // A finished month is compared whole, though February is shorter.
    final whole = _back > 0;
    final now = whole
        ? period.total
        : period.days.take(sameDays).fold(0, (a, b) => a + b);
    final then = whole ? StudyPeriod(before, beforeCount, data).total : prior;

    return AppPage(
      title: context.tr('Study insights'),
      onBack: () => Navigator.of(context).pop(),
      actions: [
        AppSegmentedControl<bool>(
          options: {false: context.tr('Week'), true: context.tr('Month')},
          selected: _monthly,
          onChanged: (monthly) => setState(() {
            _monthly = monthly;
            _back = 0;
          }),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ContentCard(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.hero),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Gap.lg,
                Gap.sm,
                Gap.lg,
                Gap.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PeriodBar(
                    title: _title(context, start),
                    subtitle: _monthly || _back > 1 ? null : _range(start),
                    onEarlier: hasEarlier
                        ? () => setState(() => _back++)
                        : null,
                    onLater: _back > 0 ? () => setState(() => _back--) : null,
                  ),
                  const SizedBox(height: Gap.sm),
                  _Total(
                    minutes: period.total,
                    then: then,
                    now: now,
                    monthly: _monthly,
                  ),
                  const SizedBox(height: Gap.lg),
                  if (_monthly)
                    _MonthMap(period: period, today: today)
                  else
                    StudyWeekChart(
                      key: ValueKey(start),
                      week: studyWeekFrom(
                        start,
                        data,
                        catalogue,
                        today: _back == 0 ? today : null,
                      ),
                      named: named,
                      today: _back == 0 ? today.weekday - 1 : null,
                      height: 148,
                      onDayTap: (i) {
                        if (i >= elapsed) return;
                        showDaySummarySheet(
                          context,
                          DateTime(start.year, start.month, start.day + i),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.md),
          _PipNote(
            rig: rig,
            text: _note(
              context,
              total: period.total,
              now: now,
              then: then,
              hasEarlier: hasEarlier,
            ),
          ),
          if (period.total > 0) ...[
            const SizedBox(height: Gap.md),
            _Stats(period: period, elapsed: elapsed, monthly: _monthly),
            const SizedBox(height: Gap.xl),
            _Subjects(subjects: subjects, named: _named, total: period.total),
          ],
          // Every AppSection leaves its own space below it.
          if (_Dayparts.shows(dayparts)) _Dayparts(parts: dayparts),
          if (now > 0 || then > 0) ...[
            if (period.total == 0) const SizedBox(height: Gap.xl),
            AppSection(
              title: context.tr('Compared with before'),
              footnote: whole || sameDays == count
                  ? null
                  : context.tr(
                      'Only the same days are compared, so a week or month in progress gets a fair race.',
                    ),
              children: [
                Padding(
                  padding: const EdgeInsets.all(Gap.lg),
                  child: Column(
                    children: [
                      _Bar(
                        label: _title(context, start),
                        minutes: now,
                        of: math.max(now, then),
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: Gap.lg),
                      _Bar(
                        label: _monthly
                            ? formatMonth(before)
                            : _back == 0
                            ? context.tr('Last week')
                            : _range(before),
                        minutes: then,
                        of: math.max(now, then),
                        color: Theme.of(context).colorScheme.onSurfaceVariant
                            .withValues(alpha: .5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (now == 0 && then == 0) const SizedBox(height: Gap.xl),
          const _BackupSection(),
        ],
      ),
    );
  }

  /// One thing worth saying about the numbers above it.
  String _note(
    BuildContext context, {
    required int total,
    required int now,
    required int then,
    required bool hasEarlier,
  }) {
    final current = _back == 0;
    if (total == 0) {
      if (!current) {
        return context.tr('A quiet stretch. Rest is part of a long plan too.');
      }
      return context.tr(
        _monthly
            ? 'No study logged this month yet. One block is a great start.'
            : 'No study logged this week yet. A 25-minute block is a good start.',
      );
    }
    if (then == 0 && hasEarlier) {
      return context.tr(
        'Nothing on these days last time, so you’re already ahead.',
      );
    }
    if (then == 0) {
      return context.tr(
        'This is your starting line. Next time you’ll have something to beat.',
      );
    }
    final gap = now - then;
    if (gap >= then * .15) {
      return context.tr(
        'That’s {0} more than the stretch before. Whatever you changed, keep it.',
        [formatMinutes(gap)],
      );
    }
    if (gap > 0) {
      return context.tr(
        'A little more than before. Small gains are the ones that last.',
      );
    }
    if (gap >= -then * .15) {
      return context.tr(
        'About the same as before. Steady is how a big syllabus gets finished.',
      );
    }
    return context.tr(
      current
          ? 'You’re {0} behind the stretch before. One good block closes more of it than you’d think.'
          : 'This was {0} lighter than the stretch before. Everyone has those; what counts is coming back.',
      [formatMinutes(-gap)],
    );
  }
}

/// Which stretch is on screen, with a step to either side.
class _PeriodBar extends StatelessWidget {
  const _PeriodBar({
    required this.title,
    required this.subtitle,
    required this.onEarlier,
    required this.onLater,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        IconButton(
          tooltip: context.tr('Earlier'),
          onPressed: onEarlier,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Column(
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                if (subtitle case final subtitle?)
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: context.tr('Later'),
          onPressed: onLater,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// The stretch's total, with how it moved against the one before.
class _Total extends StatelessWidget {
  const _Total({
    required this.minutes,
    required this.now,
    required this.then,
    required this.monthly,
  });

  final int minutes;
  final int now;
  final int then;
  final bool monthly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final up = now >= then;
    return Column(
      children: [
        Text(
          formatMinutes(minutes),
          textAlign: TextAlign.center,
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (then > 0) ...[
          const SizedBox(height: Gap.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              color: up ? cs.primaryContainer : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.md,
                vertical: 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    up
                        ? Icons.trending_up_rounded
                        : Icons.trending_down_rounded,
                    size: 18,
                    color: up ? cs.onPrimaryContainer : cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      context.tr(
                        monthly
                            ? '{0} vs the month before'
                            : '{0} vs the week before',
                        ['${up ? '+' : '−'}${formatPercent((now - then).abs() / then)}'],
                      ),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: up ? cs.onPrimaryContainer : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Pip beside one observation.
class _PipNote extends StatelessWidget {
  const _PipNote({required this.rig, required this.text});

  final MascotRig rig;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ContentCard(
      color: Color.alphaBlend(
        cs.primary.withValues(alpha: .08),
        cs.surfaceContainerLow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(Gap.md),
        child: Row(
          children: [
            ExcludeSemantics(child: Mascot(rig: rig, width: 52)),
            const SizedBox(width: Gap.md),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : Motion.base,
                layoutBuilder: (current, previous) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [...previous, ?current],
                ),
                child: Text(
                  text,
                  key: ValueKey(text),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Four figures, two by two, or one a row when the text is large.
class _Stats extends StatelessWidget {
  const _Stats({
    required this.period,
    required this.elapsed,
    required this.monthly,
  });

  final StudyPeriod period;
  final int elapsed;
  final bool monthly;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final best = period.best!;
    final bestDate = DateTime(
      period.start.year,
      period.start.month,
      period.start.day + best,
    );
    final tiles = [
      _Stat(
        icon: Icons.event_available_rounded,
        color: cs.primary,
        value: context.tr('{0} of {1}', [period.active, elapsed]),
        label: context.tr('Days studied'),
      ),
      _Stat(
        icon: Icons.timelapse_rounded,
        color: cs.tertiary,
        value: formatMinutes(period.average),
        label: context.tr('Average on those days'),
      ),
      _Stat(
        icon: Icons.local_fire_department_rounded,
        color: cs.primary,
        value: context.tr('{0} in a row', [period.longest]),
        label: context.tr('Longest run of days'),
      ),
      _Stat(
        icon: Icons.star_rounded,
        color: cs.tertiary,
        value: formatMinutes(period.days[best]),
        label: context.tr('Best: {0}', [
          monthly ? formatDayMonth(bestDate) : formatWeekday(bestDate),
        ]),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = constraints.maxWidth / scale < 260 ? 1 : 2;
        return Column(
          children: [
            for (var i = 0; i < tiles.length; i += columns)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : Gap.md),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + columns; j++) ...[
                        if (j > i) const SizedBox(width: Gap.md),
                        Expanded(child: tiles[j]),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: ContentCard(
        child: Padding(
          padding: const EdgeInsets.all(Gap.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(icon: icon, color: color, size: 34),
              const SizedBox(height: Gap.md),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the time went, in the colours the chart above uses.
class _Subjects extends StatelessWidget {
  const _Subjects({
    required this.subjects,
    required this.named,
    required this.total,
  });

  final List<WeekSubject> subjects;
  final int named;
  final int total;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rest = subjects.skip(named).fold(0, (sum, s) => sum + s.minutes);
    return AppSection(
      title: context.tr('By subject'),
      children: [
        Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            children: [
              for (final (i, subject) in subjects.take(named).indexed) ...[
                if (i > 0) const SizedBox(height: Gap.lg),
                _Bar(
                  label: weekSubjectName(context, subject),
                  minutes: subject.minutes,
                  of: subjects.first.minutes,
                  share: subject.minutes / total,
                  color: weekSubjectColor(subject, cs),
                ),
              ],
              if (rest > 0) ...[
                const SizedBox(height: Gap.lg),
                _Bar(
                  label: context.tr('Everything else'),
                  minutes: rest,
                  of: subjects.first.minutes,
                  share: rest / total,
                  color: cs.onSurfaceVariant.withValues(alpha: .38),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// When in the day the studying happened.
class _Dayparts extends StatelessWidget {
  const _Dayparts({required this.parts});

  final List<int> parts;

  /// Two hours at least: a block or two says nothing about habits.
  static bool shows(List<int> parts) => parts.fold(0, (a, b) => a + b) >= 120;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = parts.fold(0, (a, b) => a + b);
    final peak = parts.reduce(math.max);
    final best = parts.indexOf(peak);
    const labels = ['Morning', 'Afternoon', 'Evening', 'Night'];
    return AppSection(
      title: context.tr('Time of day'),
      footnote: peak < total * .4
          ? null
          : context.tr(
              const [
                'You focus most in the morning.',
                'You focus most in the afternoon.',
                'You focus most in the evening.',
                'You focus most at night.',
              ][best],
            ),
      children: [
        Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            children: [
              for (final (i, minutes) in parts.indexed) ...[
                if (i > 0) const SizedBox(height: Gap.lg),
                _Bar(
                  label: context.tr(labels[i]),
                  icon: const [
                    Icons.wb_twilight_rounded,
                    Icons.wb_sunny_rounded,
                    Icons.nights_stay_rounded,
                    Icons.bedtime_rounded,
                  ][i],
                  minutes: minutes,
                  of: peak,
                  share: minutes / total,
                  color: i == best
                      ? cs.primary
                      : cs.primary.withValues(alpha: .45),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A labelled amount with its bar, and its share of the whole when asked.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.minutes,
    required this.of,
    required this.color,
    this.share,
    this.icon,
  });

  final String label;
  final int minutes;
  final int of;
  final Color color;
  final double? share;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final name = Row(
      children: [
        if (icon case final icon?) ...[
          Icon(icon, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: Gap.sm),
        ],
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final amount = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: formatMinutes(minutes),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (share case final share?)
            TextSpan(
              text: '  ${formatPercent(share)}',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
        ],
      ),
      style: theme.textTheme.bodyMedium?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Large text gives the amount a line of its own.
          if (MediaQuery.textScalerOf(context).scale(14) > 20) ...[
            name,
            amount,
          ] else
            Row(
              children: [
                Expanded(child: name),
                const SizedBox(width: Gap.sm),
                amount,
              ],
            ),
          const SizedBox(height: Gap.sm),
          ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: of <= 0 ? 0 : minutes / of),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Motion.deliberate,
              curve: Motion.emphasized,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 8,
                color: color,
                backgroundColor: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A month as a calendar, each day tinted by how much was studied.
class _MonthMap extends StatelessWidget {
  const _MonthMap({required this.period, required this.today});

  final StudyPeriod period;
  final DateTime today;

  /// Tint strengths for a share of the month's best day.
  static double _strength(double share) => share <= 0 ? 0 : .22 + .78 * share;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final peak = period.days.fold<int>(1, math.max);
    final offset = period.start.weekday - 1;
    final letters = MaterialLocalizations.of(context).narrowWeekdays;
    final small = theme.textTheme.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    return Column(
      children: [
        Table(
          children: [
            TableRow(
              children: [
                for (var i = 0; i < 7; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.xs),
                    child: Center(
                      child: Text(letters[(i + 1) % 7], style: small),
                    ),
                  ),
              ],
            ),
            for (var i = -offset; i < period.days.length; i += 7)
              TableRow(
                children: [
                  for (var d = i; d < i + 7; d++)
                    if (d < 0 || d >= period.days.length)
                      const SizedBox.shrink()
                    else
                      _day(context, d, peak),
                ],
              ),
          ],
        ),
        const SizedBox(height: Gap.md),
        ExcludeSemantics(
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(context.tr('Less'), style: small),
              const SizedBox(width: 6),
              for (final share in const [0.0, .25, .5, .75, 1.0])
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      cs.surfaceContainerHighest,
                      cs.primary,
                      _strength(share),
                    ),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              const SizedBox(width: 6),
              Text(context.tr('More'), style: small),
            ],
          ),
        ),
      ],
    );
  }

  Widget _day(BuildContext context, int d, int peak) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final date = DateTime(
      period.start.year,
      period.start.month,
      period.start.day + d,
    );
    final future = date.isAfter(today);
    final isToday =
        date.year == today.year &&
        date.month == today.month &&
        date.day == today.day;
    final minutes = period.days[d];
    return Semantics(
      button: !future,
      label: '${formatDayMonth(date)}, ${formatMinutes(minutes)}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: future ? null : () => showDaySummarySheet(context, date),
        child: Padding(
          padding: const EdgeInsets.all(2.5),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: _strength(minutes / peak)),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : Motion.deliberate,
            curve: Motion.decelerate,
            builder: (context, tint, _) {
              final fill = Color.lerp(
                cs.surfaceContainerHighest,
                cs.primary,
                tint,
              )!;
              return Container(
                height: 43,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: future ? null : fill,
                  borderRadius: BorderRadius.circular(Radii.tile),
                  border: isToday
                      ? Border.all(color: cs.onSurface, width: 1.5)
                      : null,
                ),
                child: FittedBox(
                  child: Text(
                    '${d + 1}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                      color: future
                          ? cs.onSurfaceVariant.withValues(alpha: .5)
                          : fill.computeLuminance() > .18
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
    );
  }
}

/// Keeps these charts across a reinstall, when the user wants that.
class _BackupSection extends ConsumerWidget {
  const _BackupSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(accountUidProvider) != null;
    return AppSection(
      title: context.tr('Keep your charts'),
      footnote: signedIn
          ? context.tr(
              'Saves minutes per day and subject to your account, privately. No session times or notes. Turning it off removes them at the next sync.',
            )
          : context.tr(
              'Sign in to keep your daily totals if you reinstall the app.',
            ),
      children: [
        SwitchListTile(
          title: Text(context.tr('Back up study charts')),
          value: signedIn && ref.watch(chartBackupProvider),
          onChanged: !signedIn
              ? null
              : (enabled) async {
                  final store = ref.read(localStoreProvider);
                  await store.setBool(ChartBackup.consent, enabled);
                  if (!enabled) await store.remove(ChartBackup.key);
                },
        ),
      ],
    );
  }
}
