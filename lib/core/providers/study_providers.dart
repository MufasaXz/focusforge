import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/seed.dart';
import '../services/local_store.dart';
import 'app_providers.dart';
import 'goal_planner_providers.dart';

// -- Subjects ----------------------------------------------------------------

class SubjectsNotifier extends Notifier<List<Subject>> {
  /// Subject metadata — name, icon, colour, weekly target — with whatever
  /// counters happened to be attached. Counters are not state: they are
  /// recomputed from the session log on every [build], which is what keeps the
  /// breakdown from disagreeing with the ring above it, and from carrying
  /// yesterday's minutes into today.
  List<Subject> _base = const [];

  @override
  List<Subject> build() => _withDerivedCounters(
    _base,
    ref.watch(sessionsProvider),
    ref.watch(focusCalendarDateProvider),
  );

  LocalStore get _store => ref.read(localStoreProvider);

  /// Restores the stored catalogue.
  ///
  /// New users start empty. Templates are suggestions in onboarding, not
  /// stored subjects; only choices and later additions enter this catalogue.
  /// A saved list remains authoritative, including an explicitly empty list.
  void hydrate(List<Map<String, dynamic>>? stored) {
    if (stored == null) return;
    _base = stored.map(Subject.fromJson).toList(growable: false);
    state = _withDerivedCounters(
      _base,
      ref.read(sessionsProvider),
      ref.read(focusCalendarDateProvider),
    );
  }

  Future<void> _persist() => _store.setList(
    StoreKeys.subjects,
    _base.map((s) => s.toJson()).toList(growable: false),
  );

  Future<void> add(Subject subject) async {
    _base = [..._base, subject];
    state = _withDerivedCounters(
      _base,
      ref.read(sessionsProvider),
      ref.read(focusCalendarDateProvider),
    );
    await _persist();
  }

  Future<void> remove(String id) async {
    final subject = _base.where((s) => s.id == id).firstOrNull;
    if (subject == null) return;
    final sessions = ref.read(sessionsProvider.notifier);
    final goals = ref.read(focusGoalPlannerProvider.notifier);
    final next = _base.where((s) => s.id != id).toList(growable: false);
    _base = next;
    state = _withDerivedCounters(
      _base,
      ref.read(sessionsProvider),
      ref.read(focusCalendarDateProvider),
    );
    if (ref.read(timerProvider).subjectId == id) {
      ref.read(timerProvider.notifier).setSubject(null);
    }
    // Publish the catalogue before yielding so a simultaneous selection or
    // addition starts from this change instead of a stale snapshot.
    await _persist();
    await goals.removeSubjectAllocation(id);
    // Publishing session labels rebuilds this notifier's derived counters.
    // Do it last, after the catalogue and timer no longer reference the ID.
    await sessions.retainSubjectName(id, subject.name);
  }

  Future<void> setWeeklyTarget(String id, double hours) async {
    _base = [
      for (final s in _base)
        if (s.id == id) s.copyWith(weekTarget: hours) else s,
    ];
    state = _withDerivedCounters(
      _base,
      ref.read(sessionsProvider),
      ref.read(focusCalendarDateProvider),
    );
    await _persist();
  }
}

/// Recomputes today's and this week's minutes for every subject from the
/// session log.
///
/// Deriving beats accumulating: the ring, the weekly chart and the heatmap
/// already read the log, so a counter incremented separately can drift from
/// them. The week is Monday-aligned, matching the heatmap, so "this week"
/// means the same span everywhere the app says it.
///
/// [today] is passed in rather than read from the clock so the caller can
/// watch [focusCalendarDateProvider] for it. Reading `DateTime.now()` here
/// made these counters correct only until the clock passed midnight: this is a
/// derived value inside a cached provider, so nothing recomputed it, and the
/// breakdown kept yesterday's minutes while the chart beside it rolled over.
List<Subject> _withDerivedCounters(
  List<Subject> subjects,
  List<FocusSession> sessions,
  DateTime today,
) {
  final monday = DateTime(
    today.year,
    today.month,
    today.day - (today.weekday - 1),
  );

  int minutesSince(String id, DateTime from) => sessions
      .where(
        (s) => s.completed && s.subjectId == id && !s.startedAt.isBefore(from),
      )
      .fold(0, (sum, s) => sum + s.minutes);

  return [
    for (final s in subjects)
      s.copyWith(
        minutesToday: minutesSince(s.id, today),
        weekDone: minutesSince(s.id, monday) / 60,
      ),
  ];
}

final subjectsProvider = NotifierProvider<SubjectsNotifier, List<Subject>>(
  SubjectsNotifier.new,
);

// -- Sessions ----------------------------------------------------------------

class SessionsNotifier extends Notifier<List<FocusSession>> {
  @override
  List<FocusSession> build() => const [];

  LocalStore get _store => ref.read(localStoreProvider);

  void hydrate(List<Map<String, dynamic>> stored) {
    state = stored.map(FocusSession.fromJson).toList(growable: false);
  }

  Future<void> _persist() => _store.setList(
    StoreKeys.sessions,
    state.map((s) => s.toJson()).toList(growable: false),
  );

  /// Republish the current log before acknowledging a recovered duplicate.
  /// SharedPreferences updates its memory cache even when its disk write fails.
  Future<void> ensurePersisted() => _persist();

  /// Keep legacy sessions readable after removing their catalogue entry.
  /// No minutes, ownership, timestamps or IDs change.
  Future<void> retainSubjectName(String id, String name) async {
    if (!state.any((s) => s.subjectId == id && s.label.isEmpty)) return;
    final next = [
      for (final s in state)
        if (s.subjectId == id && s.label.isEmpty)
          FocusSession(
            id: s.id,
            subjectId: s.subjectId,
            startedAt: s.startedAt,
            minutes: s.minutes,
            completed: s.completed,
            label: name,
            ownerUid: s.ownerUid,
            partial: s.partial,
            checkpoint: s.checkpoint,
          )
        else
          s,
    ];
    // Match record(): publish before yielding, so a timer completion cannot
    // be overwritten when the label write finishes.
    state = next;
    await _store.setList(
      StoreKeys.sessions,
      next.map((s) => s.toJson()).toList(),
    );
  }

  /// Appends or upgrades [session] and returns whether the log changed.
  ///
  /// Session ids are deterministic (`s-<segment start>`). Replaying a finished
  /// block is rejected so a crash between logging and clearing the timer
  /// snapshot can never count the block twice; advancing a partial checkpoint
  /// (25% -> 50% -> completed) replaces that segment's single partial entry in
  /// place.
  Future<bool> record(FocusSession session) async {
    final idx = state.indexWhere((s) => s.id == session.id);
    final owned = FocusSession(
      id: session.id,
      subjectId: session.subjectId,
      startedAt: session.startedAt,
      minutes: session.minutes,
      completed: session.completed,
      label: session.label,
      ownerUid: session.ownerUid.isEmpty
          ? ref.read(userProvider).uid
          : session.ownerUid,
      partial: session.partial,
      checkpoint: session.checkpoint,
    );
    if (idx >= 0) {
      final existing = state[idx];
      if (!existing.partial) return false;
      if (owned.partial && owned.checkpoint <= existing.checkpoint) return false;
      state = [
        for (var i = 0; i < state.length; i++)
          if (i == idx) owned else state[i],
      ];
    } else {
      state = [...state, owned];
    }
    await _persist();
    return true;
  }

  List<FocusSession> forDay(DateTime day) => state
      .where(
        (s) =>
            s.startedAt.year == day.year &&
            s.startedAt.month == day.month &&
            s.startedAt.day == day.day,
      )
      .toList(growable: false);

  int minutesToday() =>
      forDay(DateTime.now())
          .where((s) => s.completed)
          .fold(0, (sum, s) => sum + s.minutes);
}

final sessionsProvider = NotifierProvider<SessionsNotifier, List<FocusSession>>(
  SessionsNotifier.new,
);

/// Minutes of completed focus logged today. Drives the dashboard ring.
///
/// Watches the session *state*, not the notifier: watching a notifier rebuilds
/// only when the notifier object itself is replaced, so reading the count
/// through it left the ring at its launch-time value until something else
/// forced a rebuild.
///
/// Which day "today" is comes from [focusCalendarDateProvider] for the same
/// reason. A cached provider that reads the clock itself is only recomputed
/// when something else it watches changes, so an app left open overnight held
/// yesterday's total in the ring while the chart below it — which does watch
/// the calendar — had already moved on.
final focusMinutesTodayProvider = Provider<int>(
  (ref) => _minutesOn(
    ref.watch(sessionsProvider),
    ref.watch(focusCalendarDateProvider),
  ),
);

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Minutes of completed focus on a given calendar day.
int _minutesOn(List<FocusSession> sessions, DateTime day) => sessions
    .where((s) => s.completed && _sameDay(s.startedAt, day))
    .fold(0, (sum, s) => sum + s.minutes);

/// The span the study tracker is showing.
///
/// Two windows rather than a date picker: a week answers "how am I doing" and
/// a month answers "how has this month gone", and those are the only two
/// questions the chart is asked.
enum StudyRange {
  week('Week'),
  month('Month');

  const StudyRange(this.label);

  final String label;
}

/// Minutes of completed focus on each day of [range], oldest first.
///
/// Derived from the session log rather than stored, so the chart can never
/// disagree with the ring above it — both read the same source of truth.
final rangeBarsProvider = Provider.family<List<DayBar>, StudyRange>((
  ref,
  range,
) {
  final sessions = ref.watch(sessionsProvider);
  final today = ref.watch(focusCalendarDateProvider);

  return switch (range) {
    StudyRange.week => List.generate(7, (i) {
      final day = DateTime(
        today.year,
        today.month,
        today.day - today.weekday + 1 + i,
      );
      return DayBar(
        _weekdayLetter(day.weekday),
        _minutesOn(sessions, day) / 60,
        isToday: _sameDay(day, today),
        date: day,
      );
    }),
    // Every day of the current month so far, not the whole calendar: a chart
    // that draws empty bars for days that have not happened yet reads as a
    // month of failure.
    StudyRange.month => List.generate(today.day, (i) {
      final day = DateTime(today.year, today.month, i + 1);
      // A label on every day would collide at this width, so only the first,
      // today, and every seventh day carry one — enough to place any bar.
      final labelled = i == 0 || (i + 1) % 7 == 0 || day == today;
      return DayBar(
        labelled ? '${day.day}' : '',
        _minutesOn(sessions, day) / 60,
        isToday: day == today,
        date: day,
      );
    }),
  };
});

/// The last seven days as bar-chart data. The tracker's default window.
final weeklyBarsProvider = Provider<List<DayBar>>(
  (ref) => ref.watch(rangeBarsProvider(StudyRange.week)),
);

/// Total hours across the days in [range], for the headline.
final rangeTotalHoursProvider = Provider.family<double, StudyRange>(
  (ref, range) =>
      ref.watch(rangeBarsProvider(range)).fold(0.0, (sum, d) => sum + d.hours),
);

/// Average hours across the days in [range] that actually have time on them.
///
/// Dividing by the number of days in the window would make a strong week look
/// weak just because the user rests at weekends; the average is meant to
/// describe a *working* day.
final rangeAverageHoursProvider = Provider.family<double, StudyRange>((
  ref,
  range,
) {
  final bars = ref.watch(rangeBarsProvider(range));
  final active = bars.where((d) => d.hours > 0).length;
  if (active == 0) return 0;
  return bars.fold<double>(0, (sum, d) => sum + d.hours) / active;
});

/// Colour for a session whose subject has been deleted.
///
/// Deliberately a neutral rather than a theme role: it is *data* standing in
/// for data that is missing, and it must not be mistaken for a real subject's
/// colour.
const _unassignedSubjectColor = Color(0xFFB0BEC5);

/// One subject's share of a single day.
@immutable
class DaySubjectSlice {
  const DaySubjectSlice({
    required this.name,
    required this.color,
    required this.minutes,
  });

  final String name;
  final Color color;
  final int minutes;
}

/// What one calendar day actually consisted of.
@immutable
class DaySummary {
  const DaySummary({
    required this.day,
    required this.slices,
    required this.totalMinutes,
    required this.sessions,
  });

  const DaySummary.empty(this.day)
    : slices = const [],
      totalMinutes = 0,
      sessions = 0;

  final DateTime day;

  /// Busiest subject first.
  final List<DaySubjectSlice> slices;

  final int totalMinutes;

  /// How many finished blocks went into it.
  final int sessions;

  bool get isEmpty => slices.isEmpty;
}

/// Completed blocks on a calendar day, in the order they were started.
///
/// Keyed on the date rather than on an index into the chart, so the sheet that
/// shows it is describing a day rather than a bar — the bars are a window onto
/// the log and the window can change under it.
final daySessionsProvider = Provider.family<List<FocusSession>, DateTime>((
  ref,
  day,
) {
  final sessions =
      ref
          .watch(sessionsProvider)
          .where((s) => s.completed && !s.partial && _sameDay(s.startedAt, day))
          .toList()
        ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  return List.unmodifiable(sessions);
});

final daySummaryProvider = Provider.family<DaySummary, DateTime>((ref, day) {
  final sessions = ref
      .watch(sessionsProvider)
      .where((s) => s.completed && _sameDay(s.startedAt, day))
      .toList(growable: false);

  if (sessions.isEmpty) return DaySummary.empty(_dateOnly(day));

  // Subjects are looked up live so a rename or a recolour shows here too; a
  // session whose subject has since been deleted keeps its recorded name and
  // gets the fallback colour rather than vanishing from the day it was part of.
  final subjects = {
    for (final subject in ref.watch(subjectsProvider)) subject.id: subject,
  };

  final minutes = <String, int>{};
  final names = <String, String>{};
  final colors = <String, Color>{};

  for (final session in sessions) {
    final id = session.subjectId;
    final subject = subjects[id];
    minutes[id] = (minutes[id] ?? 0) + session.minutes;
    names[id] =
        subject?.name ?? (session.label.isEmpty ? 'Unassigned' : session.label);
    colors[id] = subject?.color ?? _unassignedSubjectColor;
  }

  final slices = [
    for (final entry in minutes.entries)
      DaySubjectSlice(
        name: names[entry.key] ?? 'Unassigned',
        color: colors[entry.key] ?? _unassignedSubjectColor,
        minutes: entry.value,
      ),
  ]..sort((a, b) => b.minutes.compareTo(a.minutes));

  return DaySummary(
    day: _dateOnly(day),
    slices: slices,
    totalMinutes: minutes.values.fold(0, (a, b) => a + b),
    sessions: sessions.where((s) => !s.partial).length,
  );
});

/// The run of consecutive days, ending today, that carry a finished session.
///
/// Derived from the log rather than stored. The stats aggregate used to carry
/// a `currentStreak` field that nothing in the session path ever wrote, so the
/// dashboard showed a permanent zero next to a flame — a number that looked
/// measured and was not.
///
/// A day with nothing on it yet does not break the run: the streak counts
/// backwards from yesterday until the day is actually over, which is the only
/// reading that does not punish the user at 9 a.m.
final currentStreakProvider = Provider<int>((ref) {
  final days = <DateTime>{
    for (final session in ref.watch(sessionsProvider))
      if (session.completed && !session.partial) _dateOnly(session.startedAt),
  };
  if (days.isEmpty) return 0;

  var cursor = ref.watch(focusCalendarDateProvider);
  if (!days.contains(cursor)) {
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    if (!days.contains(cursor)) return 0;
  }

  var streak = 0;
  // Stepped as a calendar date, not as a 24-hour span: a 23-hour DST day
  // would make a duration-based step skip or repeat a date.
  while (days.contains(cursor)) {
    streak++;
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
  }
  return streak;
});

/// The subject that has taken the most time this week.
@immutable
class TopSubjectSummary {
  const TopSubjectSummary({
    required this.name,
    required this.color,
    required this.icon,
    required this.minutes,
    required this.sessions,
  });

  final String name;
  final Color color;
  final IconData icon;
  final int minutes;

  /// How many finished blocks went into it.
  final int sessions;
}

/// The leading subject over [range], or null when the span has nothing on it.
///
/// The week is Monday-aligned and the month starts on the 1st, so "top
/// subject" means the same span as the chart above it: switching the tracker
/// to Month asks the same question of the same dates. The subject is looked up
/// live, so a rename or a recolour shows here too — and a subject that has
/// since been deleted keeps the name it was studied under rather than
/// vanishing from the span it was part of.
final topSubjectProvider = Provider.family<TopSubjectSummary?, StudyRange>((
  ref,
  range,
) {
  final now = ref.watch(focusCalendarDateProvider);
  final start = switch (range) {
    StudyRange.week => DateTime(
      now.year,
      now.month,
      now.day - (now.weekday - 1),
    ),
    StudyRange.month => DateTime(now.year, now.month),
  };
  final sessions = ref
      .watch(sessionsProvider)
      .where((s) => s.completed && !s.startedAt.isBefore(start))
      .toList(growable: false);
  if (sessions.isEmpty) return null;

  final minutes = <String, int>{};
  final counts = <String, int>{};
  for (final session in sessions) {
    final id = session.subjectId;
    minutes[id] = (minutes[id] ?? 0) + session.minutes;
    if (!session.partial) counts[id] = (counts[id] ?? 0) + 1;
  }

  // A tie keeps the subject that got there first — `reduce` only replaces on a
  // strictly greater value, and the map is in the log's own order.
  final topId = minutes.entries.reduce((a, b) => b.value > a.value ? b : a).key;

  final subject = ref
      .watch(subjectsProvider)
      .where((s) => s.id == topId)
      .firstOrNull;
  final label = sessions
      .where((s) => s.subjectId == topId && s.label.isNotEmpty)
      .map((s) => s.label)
      .firstOrNull;

  return TopSubjectSummary(
    name: subject?.name ?? label ?? 'Unassigned',
    color: subject?.color ?? _unassignedSubjectColor,
    icon: subject?.icon ?? Icons.menu_book_rounded,
    minutes: minutes[topId] ?? 0,
    sessions: counts[topId] ?? 0,
  );
});

/// Average hours across the days that actually have time on them.
///
/// Dividing by seven would make a strong week look weak just because the user
/// rests at weekends; the average is meant to describe a *working* day.
/// Five weeks of dated cells ending with the current week, Monday-first.
///
/// The grid is aligned to real weeks so the weekday columns mean something,
/// which is also why cells later in the current week read as empty rather than
/// being omitted — the shape of the month should not shift as the week fills.
final heatmapWeeksProvider = Provider<List<List<HeatCell>>>((ref) {
  final sessions = ref.watch(sessionsProvider);
  final today = ref.watch(focusCalendarDateProvider);
  final thisMonday = DateTime(
    today.year,
    today.month,
    today.day - (today.weekday - 1),
  );
  final start = DateTime(
    thisMonday.year,
    thisMonday.month,
    thisMonday.day - 28,
  );

  return List.generate(5, (row) {
    return List.generate(7, (col) {
      final date = DateTime(start.year, start.month, start.day + row * 7 + col);
      final future = date.isAfter(today);
      return HeatCell(
        date: date,
        hours: future ? 0 : _minutesOn(sessions, date) / 60,
      );
    });
  });
});

/// The three-letter weekday the chart's axis uses. Long enough to tell Tuesday
/// from Thursday, which a single letter cannot.
String _weekdayLetter(int weekday) =>
    const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1];

// -- Timer -------------------------------------------------------------------

enum TimerPhase {
  focus('Focus', 0),
  shortBreak('Short break', 1),
  longBreak('Long break', 2);

  const TimerPhase(this.label, this.index0);

  final String label;
  final int index0;

  bool get isBreak => this != TimerPhase.focus;
}

/// Everything the Focus screen renders. Immutable so `ref.watch` comparisons
/// stay cheap.
class TimerState {
  const TimerState({
    this.phase = TimerPhase.focus,
    this.running = false,
    this.remaining = const Duration(minutes: 25),
    this.targetEnd,
    this.completedFocusSegments = 0,
    this.presetIndex = 0,
    this.subjectId,
    this.segmentStartedAt,
    this.segmentOwnerUid,
    this.segmentExtra = Duration.zero,
    this.sampledFocusDuration,
    this.segmentId,
    this.checkpointPercent = 0,
    this.creditedMinutes = 0,
  });

  final TimerPhase phase;
  final bool running;
  final Duration remaining;

  /// Wall-clock instant the current segment ends.
  ///
  /// This — not a decrementing counter — is the source of truth. A backgrounded
  /// isolate stops firing timers, so a tick-counting clock silently loses time;
  /// comparing against a stored instant means the timer is still correct after
  /// the app has been asleep for an hour.
  final DateTime? targetEnd;

  final int completedFocusSegments;
  final int presetIndex;
  final String? subjectId;

  /// When the current focus segment began, so a completed block can be logged
  /// with a real start time.
  final DateTime? segmentStartedAt;
  final String? segmentOwnerUid;

  /// Stable across snapshots whose timestamp representation loses precision.
  final String? segmentId;

  /// What the dock's ±5 controls have added to (or taken off) this segment.
  ///
  /// It belongs to the segment, not to the plan: the next block runs its own
  /// length again. It is part of the segment's length, so the ring's
  /// denominator and the minutes a finished block logs both include it.
  final Duration segmentExtra;

  /// One sample for this focus block, retained across pause and process death.
  final Duration? sampledFocusDuration;

  /// The highest checkpoint milestone (0, 25, or 50) already passed in this
  /// focus segment, and how many minutes have already been credited to the
  /// session log for it so subjects and leaderboard stay current mid-block
  /// without ever double-counting on completion.
  final int checkpointPercent;
  final int creditedMinutes;

  bool hidesDuration(PomodoroPreset preset) =>
      phase == TimerPhase.focus && preset.isRandomFocus;

  /// How long this segment is actually running for.
  Duration plannedDuration(PomodoroPreset preset) =>
      (phase == TimerPhase.focus && sampledFocusDuration != null
          ? sampledFocusDuration!
          : _durationForPreset(preset, phase)) +
      segmentExtra;

  TimerState copyWith({
    TimerPhase? phase,
    bool? running,
    Duration? remaining,
    DateTime? targetEnd,
    bool clearTargetEnd = false,
    int? completedFocusSegments,
    int? presetIndex,
    String? subjectId,
    bool clearSubject = false,
    DateTime? segmentStartedAt,
    String? segmentOwnerUid,
    Duration? segmentExtra,
    Duration? sampledFocusDuration,
    String? segmentId,
    int? checkpointPercent,
    int? creditedMinutes,
  }) => TimerState(
    phase: phase ?? this.phase,
    running: running ?? this.running,
    remaining: remaining ?? this.remaining,
    targetEnd: clearTargetEnd ? null : (targetEnd ?? this.targetEnd),
    completedFocusSegments:
        completedFocusSegments ?? this.completedFocusSegments,
    presetIndex: presetIndex ?? this.presetIndex,
    // A null argument cannot mean "clear" — every other field reads null as
    // "keep" — so clearing needs its own flag, exactly like [clearTargetEnd].
    subjectId: clearSubject ? null : (subjectId ?? this.subjectId),
    segmentStartedAt: segmentStartedAt ?? this.segmentStartedAt,
    segmentOwnerUid: segmentOwnerUid ?? this.segmentOwnerUid,
    segmentExtra: segmentExtra ?? this.segmentExtra,
    sampledFocusDuration: sampledFocusDuration ?? this.sampledFocusDuration,
    segmentId: segmentId ?? this.segmentId,
    checkpointPercent: checkpointPercent ?? this.checkpointPercent,
    creditedMinutes: creditedMinutes ?? this.creditedMinutes,
  );

  static Duration _durationForPreset(PomodoroPreset preset, TimerPhase phase) =>
      switch (phase) {
        TimerPhase.focus => preset.focusDuration,
        TimerPhase.shortBreak => preset.shortBreakDuration,
        TimerPhase.longBreak => preset.longBreakDuration,
      };

  /// 0..1 through the current segment, for the ring.
  double progressFor(PomodoroPreset preset) {
    final total = plannedDuration(preset);
    if (total.inMilliseconds == 0) return 0;
    return (1 - remaining.inMilliseconds / total.inMilliseconds).clamp(
      0.0,
      1.0,
    );
  }
}

/// The Pomodoro engine.
///
/// Two rules keep this honest:
///   1. [TimerState.targetEnd] is authoritative — ticks only recompute the
///      display, they never accumulate.
///   2. Every tick re-reads the wall clock, so a suspended isolate, a dropped
///      frame or a slow rebuild cannot cause drift.
final timerRandomProvider = Provider<Random>((ref) => Random());

class TimerNotifier extends Notifier<TimerState> {
  Timer? _ticker;

  /// Fires when a focus segment completes, so the UI can celebrate.
  final _completions = StreamController<int>.broadcast();

  Stream<int> get completions => _completions.stream;

  // A completion remains in every timer snapshot until the session write
  // confirms. A crash can replay this journal without dropping or duplicating
  // the block, even after the next segment has already started.
  final _completionJournal = <String, FocusSession>{};
  final _pendingStats = <String>{};
  int _recoveryGeneration = 0;
  int? _drainingGeneration;

  /// Whether this notifier has been torn down.
  ///
  /// Riverpod 3 exposes `ref.mounted`; Riverpod 2 does not, so the flag is
  /// maintained by hand. [_scheduleRecovery] defers through a microtask, and a
  /// provider that was invalidated in the meantime would otherwise read a
  /// store it no longer belongs to.
  bool _disposed = false;

  @override
  TimerState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _recoveryGeneration++;
      _completionJournal.clear();
      _pendingStats.clear();
      _ticker?.cancel();
      _completions.close();
    });
    ref.listen(userProvider, (previous, next) {
      if (previous == null || previous.uid.isEmpty) return;
      if (previous.uid != next.uid ||
          (!previous.isAnonymous && next.isAnonymous)) {
        // A live block belongs to its starting identity. Never append it to
        // another account's freshly restored session log.
        _recoveryGeneration++;
        // Completed blocks retain their original owner while another account
        // is active. Only the live, unfinished segment is abandoned.
        _ticker?.cancel();
        final first = _presets.first;
        final duration = _sampleFocus(first);
        state = TimerState(
          remaining: duration,
          sampledFocusDuration: first.isRandomFocus ? duration : null,
        );
        _scheduleRecovery();
      }
    });
    // Bootstrap hydrates the session log in the same synchronous pass as this
    // notifier, but not necessarily before it. A recovered block must not be
    // recorded into an empty log: `record` persists the in-memory list, so it
    // would replace the stored history with a single entry. Waiting for the
    // log to arrive keeps the recovery honest whatever the wiring order.
    ref.listen(sessionsProvider, (_, next) {
      if (_completionJournal.isEmpty || next.isEmpty) return;
      _scheduleRecovery();
    });
    final preset = ref.read(presetsProvider).first;
    final duration = _sampleFocus(preset);
    return TimerState(
      remaining: duration,
      sampledFocusDuration: preset.isRandomFocus ? duration : null,
    );
  }

  /// The presets as they stand right now, custom plan included.
  ///
  /// Read rather than watched: the timer holds an index into this list and
  /// rebuilds when the state changes, not when the list does. Watching would
  /// rebuild every listener of [timerProvider] the moment the user saved a
  /// plan, for a list the timer only consults on a phase change.
  List<PomodoroPreset> get _presets => ref.read(presetsProvider);

  PomodoroPreset get preset {
    final presets = _presets;
    return presets[state.presetIndex.clamp(0, presets.length - 1)];
  }

  Duration _sampleFocus(PomodoroPreset plan) =>
      plan.sampleFocusDuration(ref.read(timerRandomProvider));

  Duration _durationFor(TimerPhase phase) => switch (phase) {
    TimerPhase.focus => _sampleFocus(preset),
    TimerPhase.shortBreak => preset.shortBreakDuration,
    TimerPhase.longBreak => preset.longBreakDuration,
  };

  /// Explicit history deletion also discards pending completed blocks. An
  /// ordinary sign-out keeps them for their original account.
  Future<void> discardPendingHistory() {
    _recoveryGeneration++;
    _completionJournal.clear();
    _pendingStats.clear();
    return _persist();
  }

  static Duration _durationForPreset(PomodoroPreset preset, TimerPhase phase) =>
      switch (phase) {
        TimerPhase.focus => preset.focusDuration,
        TimerPhase.shortBreak => preset.shortBreakDuration,
        TimerPhase.longBreak => preset.longBreakDuration,
      };

  void _startTicker() {
    _ticker?.cancel();
    // 250ms so the seconds digit never visibly stutters, but the value shown
    // is always derived from the wall clock rather than from tick count.
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => tick());
  }

  /// The last state the timer can be rebuilt from after a cold start.
  ///
  /// [TimerState.targetEnd] is what lets a running segment survive process
  /// death; the rest of the snapshot restores the user's choices (preset,
  /// subject, cycle position) and lets an idle timer come back as it was left.
  /// Ticks are deliberately not persisted — the deadline already encodes them.
  Future<void> _persist() =>
      ref.read(localStoreProvider).setMap(StoreKeys.presets, {
        'presetIndex': state.presetIndex,
        'presetKey': preset.key,
        'subjectId': state.subjectId,
        'subjectName': ref
            .read(subjectsProvider)
            .where((s) => s.id == state.subjectId)
            .firstOrNull
            ?.name,
        'phase': state.phase.name,
        'running': state.running,
        'targetEnd': state.targetEnd?.millisecondsSinceEpoch,
        'segmentStartedAt': state.segmentStartedAt?.millisecondsSinceEpoch,
        'segmentOwnerUid': state.segmentOwnerUid,
        'segmentId': state.segmentId,
        'pendingCompletions': [
          for (final session in _completionJournal.values) session.toJson(),
        ],
        'pendingStats': _pendingStats.toList(growable: false),
        'completedFocusSegments': state.completedFocusSegments,
        'remainingMs': state.remaining.inMilliseconds,
        'plannedMs': state.plannedDuration(preset).inMilliseconds,
        'segmentExtraMs': state.segmentExtra.inMilliseconds,
        'sampledFocusMs': state.sampledFocusDuration?.inMilliseconds,
        'hideRandomDuration': state.hidesDuration(preset),
        'checkpointPercent': state.checkpointPercent,
        'creditedMinutes': state.creditedMinutes,
      });

  /// Restores the persisted timer.
  ///
  /// A segment whose deadline is still ahead resumes exactly where it left
  /// off; one whose deadline has passed finished while the process was dead,
  /// so its minutes are written to the session log and the timer lands idle.
  /// Nothing is dropped.
  ///
  /// Call this after `sessionsProvider` has been hydrated where possible —
  /// [build] installs a fallback for when it has not.
  void hydrate(Map<String, dynamic>? stored) {
    if (stored == null) return;
    _recoveryGeneration++;
    _completionJournal.clear();
    _pendingStats
      ..clear()
      ..addAll(
        (stored['pendingStats'] is List
                ? stored['pendingStats'] as List
                : const [])
            .whereType<String>(),
      );
    final journal = stored['pendingCompletions'];
    if (journal is List) {
      for (final raw in journal.whereType<Map<String, dynamic>>()) {
        final session = FocusSession.fromJson(raw);
        if (session.completed &&
            ((session.minutes > 0 && session.minutes <= 180) ||
                (!session.partial && session.minutes == 0))) {
          _completionJournal[session.id] = session;
        }
      }
    }

    final presets = _presets;
    final keyedIndex = presets.indexWhere((p) => p.key == stored['presetKey']);
    final presetIndex = keyedIndex >= 0
        ? keyedIndex
        : _intOr(stored['presetIndex'], 0).clamp(0, presets.length - 1).toInt();
    final preset = presets[presetIndex];
    final subjectId = _stringOrNull(stored['subjectId']);
    final segments = _intOr(stored['completedFocusSegments'], 0);
    final phase =
        TimerPhase.values.asNameMap()[stored['phase']] ?? TimerPhase.focus;
    final targetEnd = _dateOrNull(stored['targetEnd']);
    final startedAt = _dateOrNull(stored['segmentStartedAt']);
    final segmentId = _stringOrNull(stored['segmentId']);
    final ownerUid =
        _stringOrNull(stored['segmentOwnerUid']) ??
        ref
            .read(localStoreProvider)
            .getString(StoreKeys.achievementHistoryOwner) ??
        ref.read(userProvider).uid;
    final running = stored['running'] == true;
    final pausedMs = _intOr(
      stored['remainingMs'],
      _durationForPreset(preset, phase).inMilliseconds,
    );
    final paused = Duration(milliseconds: pausedMs < 0 ? 0 : pausedMs);
    final sampleMs = _intOr(stored['sampledFocusMs'], 0);
    final validSample =
        preset.isRandomFocus &&
        phase == TimerPhase.focus &&
        sampleMs >= preset.randomMinMinutes! * 60000 &&
        sampleMs <= preset.randomMaxMinutes! * 60000;
    final sampled = validSample ? Duration(milliseconds: sampleMs) : null;
    final actualFocus = sampled ?? preset.focusDuration;
    // The dock's −5 is stored as a negative extra, and it has to survive with
    // the +5: dropping it logged a block cut to 20 minutes as the 25 it was
    // planned for. An extra that lands outside what the dock allows is not one
    // it wrote, so it degrades to none.
    final storedExtra = Duration(
      milliseconds: _intOr(stored['segmentExtraMs'], 0),
    );
    final extended =
        (phase == TimerPhase.focus
            ? actualFocus
            : _durationForPreset(preset, phase)) +
        storedExtra;
    final extra = extended < minSegment || extended > maxSegment
        ? Duration.zero
        : storedExtra;
    final checkpointPercent = _intOr(
      stored['checkpointPercent'],
      0,
    ).clamp(0, 50);
    final creditedMinutes = _intOr(
      stored['creditedMinutes'],
      0,
    ).clamp(0, 180);

    _ticker?.cancel();
    final now = DateTime.now();

    // The deadline is authoritative: if it has passed, the block completed —
    // even though the app was not alive to watch it finish.
    final finishedWhileAway =
        running && targetEnd != null && !targetEnd.isAfter(now);

    if (finishedWhileAway && phase == TimerPhase.focus) {
      // A running segment's start is recoverable even if the snapshot lost it:
      // it began one focus duration before the deadline.
      final started = startedAt ?? targetEnd.subtract(actualFocus + extra);
      final totalMinutes = (actualFocus + extra).inMinutes;
      final session = FocusSession(
        id: segmentId ?? 's-${started.microsecondsSinceEpoch}',
        subjectId: subjectId ?? '',
        startedAt: started,
        minutes: totalMinutes,
        ownerUid: ownerUid,
      );
      _completionJournal[session.id] = session;
    }

    if (running && targetEnd != null && !finishedWhileAway) {
      state = TimerState(
        phase: phase,
        running: true,
        remaining: targetEnd.difference(now),
        targetEnd: targetEnd,
        completedFocusSegments: segments,
        presetIndex: presetIndex,
        subjectId: subjectId,
        segmentStartedAt: startedAt,
        segmentOwnerUid: ownerUid,
        segmentId: segmentId,
        segmentExtra: extra,
        sampledFocusDuration: sampled,
        checkpointPercent: checkpointPercent,
        creditedMinutes: creditedMinutes,
      );
      _maybeCheckpoint(now);
      _startTicker();
      if (_completionJournal.isEmpty) {
        unawaited(_persist());
      } else {
        _scheduleRecovery();
      }
      return;
    }

    // Idle. A break whose window elapsed while the app was dead has nothing
    // left to give, and a recovered focus block has already been logged, so
    // the next action is a fresh focus block. A paused segment, on the other
    // hand, comes back exactly where it was left.
    final nextFocus = running ? _sampleFocus(preset) : null;
    state = TimerState(
      presetIndex: presetIndex,
      subjectId: subjectId,
      phase: running ? TimerPhase.focus : phase,
      remaining: nextFocus ?? paused,
      completedFocusSegments:
          segments + (finishedWhileAway && phase == TimerPhase.focus ? 1 : 0),
      segmentStartedAt: running ? null : startedAt,
      segmentOwnerUid: running ? null : ownerUid,
      segmentId: running ? null : segmentId,
      segmentExtra: running ? Duration.zero : extra,
      sampledFocusDuration: running
          ? (preset.isRandomFocus ? nextFocus : null)
          : sampled,
      checkpointPercent: running ? 0 : checkpointPercent,
      creditedMinutes: running ? 0 : creditedMinutes,
    );
    if (_completionJournal.isEmpty) {
      unawaited(_persist());
    } else {
      _scheduleRecovery();
    }
  }

  bool _recoveryIsCurrent(int generation, String uid) =>
      !_disposed &&
      generation == _recoveryGeneration &&
      ref.read(userProvider).uid == uid;

  void _scheduleRecovery() {
    final generation = _recoveryGeneration;
    final uid = ref.read(userProvider).uid;
    Future.microtask(() async {
      if (!_recoveryIsCurrent(generation, uid)) return;
      try {
        // Write the journal before acknowledging any completion. Until this
        // succeeds, the old expired snapshot itself remains recoverable.
        await _persist();
        if (!_recoveryIsCurrent(generation, uid)) return;
        await _drainRecoveries(generation, uid);
      } catch (_) {
        // Keep the journal for the next foreground sync or cold launch.
      }
    });
  }

  bool _alreadyRecorded(FocusSession recovered) =>
      ref.read(sessionsProvider).any((session) {
        if (session.id == recovered.id) {
          if (!session.partial) return true;
          return recovered.partial &&
              recovered.checkpoint <= session.checkpoint;
        }
        // Older snapshots stored milliseconds but live IDs encoded
        // microseconds. Recognize that legacy replay without rewriting IDs.
        final oldMicros = session.id.startsWith('s-')
            ? int.tryParse(session.id.substring(2))
            : null;
        final recoveredMicros = recovered.id.startsWith('s-')
            ? int.tryParse(recovered.id.substring(2))
            : null;
        return oldMicros != null &&
            recoveredMicros != null &&
            oldMicros ~/ 1000 == recoveredMicros ~/ 1000 &&
            session.ownerUid == recovered.ownerUid &&
            session.subjectId == recovered.subjectId &&
            session.minutes == recovered.minutes &&
            session.completed &&
            !session.partial;
      });

  Future<void> _drainRecoveries(int generation, String uid) async {
    if (!_recoveryIsCurrent(generation, uid) ||
        _drainingGeneration == generation) {
      return;
    }
    final store = ref.read(localStoreProvider);
    if (ref.read(sessionsProvider).isEmpty &&
        store.getList(StoreKeys.sessions).isNotEmpty) {
      return;
    }
    _drainingGeneration = generation;
    try {
      while (_completionJournal.isNotEmpty &&
          _recoveryIsCurrent(generation, uid)) {
        final session = _completionJournal.values.where((session) {
          final aliases =
              store.getMap(StoreKeys.achievementAliases) ?? const {};
          return session.ownerUid == uid ||
              aliases[session.ownerUid] == uid ||
              (session.ownerUid.isEmpty &&
                  (store.getString(StoreKeys.achievementHistoryOwner) ?? uid) ==
                      uid);
        }).firstOrNull;
        // Preserve other accounts' pending completions without exposing them
        // in the current account's history or awarding its totals.
        if (session == null) break;
        final statsId = session.partial
            ? '${session.id}_cp${session.checkpoint}'
            : session.id;
        String? pendingEntry = _pendingStats
            .where((e) => e == statsId || e.startsWith('$statsId|'))
            .firstOrNull;
        final prevMinutes =
            ref
                .read(sessionsProvider)
                .where((s) => s.id == session.id)
                .firstOrNull
                ?.minutes ??
            0;
        var statsDelta = (session.minutes - prevMinutes).clamp(
          0,
          session.minutes,
        );
        var added = false;
        if (!_alreadyRecorded(session)) {
          if (pendingEntry == null) {
            pendingEntry = '$statsId|$statsDelta';
            _pendingStats.add(pendingEntry);
          }
          // Persist the aggregate intent before publishing the session.
          await _persist();
          if (!_recoveryIsCurrent(generation, uid)) return;
          added = await ref.read(sessionsProvider.notifier).record(session);
          if (!_recoveryIsCurrent(generation, uid)) return;
        } else {
          // The previous attempt may have reached memory but failed on disk.
          // Keep the journal until a fresh session write is acknowledged.
          await ref.read(sessionsProvider.notifier).ensurePersisted();
          if (!_recoveryIsCurrent(generation, uid)) return;
        }
        if (added || pendingEntry != null) {
          final sep = pendingEntry?.indexOf('|') ?? -1;
          final creditMinutes = sep >= 0
              ? int.tryParse(pendingEntry!.substring(sep + 1)) ?? statsDelta
              : session.minutes;
          await ref
              .read(statsProvider.notifier)
              .recordSession(
                sessionId: statsId,
                minutes: creditMinutes,
                completed: true,
                partial: session.partial,
              );
          if (!_recoveryIsCurrent(generation, uid)) return;
        }
        // The block can reach its next mark, or finish, while these writes
        // are in flight, under the same id. Only what was just recorded is
        // done with; a newer entry stays for the next turn of the loop.
        if (identical(_completionJournal[session.id], session)) {
          _completionJournal.remove(session.id);
        }
        _pendingStats.removeWhere(
          (e) => e == statsId || e.startsWith('$statsId|'),
        );
        await _persist();
      }
    } finally {
      if (_drainingGeneration == generation) _drainingGeneration = null;
    }
  }

  Future<void> setPreset(int index) {
    final presets = _presets;
    if (index < 0 || index >= presets.length) return Future.value();
    _ticker?.cancel();
    final preset = presets[index];
    // Switching pace is not a reason to lose the chosen subject.
    final duration = _sampleFocus(preset);
    state = TimerState(
      presetIndex: index,
      subjectId: state.subjectId,
      remaining: duration,
      sampledFocusDuration: preset.isRandomFocus ? duration : null,
    );
    return _persist();
  }

  /// Keep a running block when another plan is removed; reset when this plan
  /// is removed or its timing changes. The completion stream stays attached.
  void reconcilePresets(
    List<PomodoroPreset> previous,
    List<PomodoroPreset> next,
  ) {
    final old = previous[state.presetIndex.clamp(0, previous.length - 1)];
    final index = next.indexWhere((p) => p.key == old.key);
    if (index < 0) {
      setPreset(0);
      return;
    }
    final current = next[index];
    if (current.randomMinMinutes != old.randomMinMinutes ||
        current.randomMaxMinutes != old.randomMaxMinutes ||
        current.focus != old.focus ||
        current.shortBreak != old.shortBreak ||
        current.longBreak != old.longBreak ||
        current.segments != old.segments) {
      setPreset(index);
      return;
    }
    state = state.copyWith(presetIndex: index);
    unawaited(_persist());
  }

  void setSubject(String? id) {
    state = state.copyWith(subjectId: id, clearSubject: id == null);
    unawaited(_persist());
  }

  void start() {
    if (state.running) return;
    final now = DateTime.now();
    state = state.copyWith(
      running: true,
      targetEnd: now.add(state.remaining),
      segmentStartedAt: state.phase == TimerPhase.focus
          ? (state.segmentStartedAt ?? now)
          : state.segmentStartedAt,
      segmentId: state.phase == TimerPhase.focus
          ? (state.segmentId ??
                's-${(state.segmentStartedAt ?? now).microsecondsSinceEpoch}')
          : state.segmentId,
      segmentOwnerUid: state.phase == TimerPhase.focus
          ? (state.segmentOwnerUid ?? ref.read(userProvider).uid)
          : state.segmentOwnerUid,
    );
    _startTicker();
    unawaited(_persist());
  }

  void pause() {
    if (!state.running) return;
    _ticker?.cancel();
    state = state.copyWith(
      running: false,
      remaining: _clampedRemaining(),
      clearTargetEnd: true,
    );
    unawaited(_persist());
  }

  void toggle() => state.running ? pause() : start();

  /// The shortest a segment can be nudged down to, and the longest up to.
  static const minSegment = Duration(minutes: 5);
  static const maxSegment = Duration(minutes: 180);

  /// Adds [delta] to the current segment — the focus block while focusing,
  /// the break while resting.
  ///
  /// A running segment moves its deadline rather than its counter, so the
  /// clock, the ring and the minutes a finished block logs all agree on how
  /// long the block really was. A block shortened past its own end simply
  /// finishes on the next tick; one that would fall under [minSegment] or
  /// past [maxSegment] is left alone rather than half-applied.
  void nudge(Duration delta) {
    if (state.hidesDuration(preset)) return;
    final planned = state.plannedDuration(preset) + delta;
    if (planned < minSegment || planned > maxSegment) return;

    final extra = state.segmentExtra + delta;
    final target = state.targetEnd;
    if (state.running && target != null) {
      final moved = target.add(delta);
      final remaining = moved.difference(DateTime.now());
      state = state.copyWith(
        segmentExtra: extra,
        targetEnd: moved,
        remaining: remaining.isNegative ? Duration.zero : remaining,
      );
      _maybeCheckpoint();
    } else {
      // Paused or not started: what has already run stays run. Only a focus
      // block is stamped when it starts, so the stamp cannot tell a half-run
      // break from one that has not begun; the remaining time can. A segment
      // that has not begun has its whole old length left, so it lands on the
      // new one and the clock shows it before the first tick.
      final remaining = state.remaining + delta;
      state = state.copyWith(
        segmentExtra: extra,
        remaining: remaining.isNegative ? Duration.zero : remaining,
      );
    }
    unawaited(_persist());
  }

  /// Abandons the current segment and returns to a fresh focus block.
  void reset() {
    _ticker?.cancel();
    final duration = _sampleFocus(preset);
    state = TimerState(
      presetIndex: state.presetIndex,
      subjectId: state.subjectId,
      completedFocusSegments: state.completedFocusSegments,
      remaining: duration,
      sampledFocusDuration: preset.isRandomFocus ? duration : null,
    );
    unawaited(_persist());
  }

  /// Jumps to the next phase without logging a session.
  void skip() => _advance(log: false);

  /// Recomputes from the wall clock. Call on resume — a backgrounded app gets
  /// no ticks, so the first frame after waking must resync.
  void sync() {
    if (_completionJournal.isNotEmpty) _scheduleRecovery();
    if (!state.running) return;
    tick();
  }

  void tick() {
    if (!state.running) return;
    final target = state.targetEnd;
    if (target == null) return;

    final now = DateTime.now();
    final diff = target.difference(now);
    if (diff.isNegative || diff == Duration.zero) {
      _advance(log: true);
      return;
    }
    // Only rebuild when the visible second actually changes — the ticker runs
    // at 4Hz but the UI updates at 1Hz.
    if (diff.inSeconds != state.remaining.inSeconds) {
      state = state.copyWith(remaining: diff);
    }
    _maybeCheckpoint(now);
  }

  /// Records elapsed focus minutes at the 25% and 50% marks of a running focus
  /// block so tagged subjects and the leaderboard stay up to date mid-session.
  void _maybeCheckpoint([DateTime? at]) {
    if (state.phase != TimerPhase.focus || !state.running) return;
    final target = state.targetEnd;
    final started = state.segmentStartedAt;
    if (target == null || started == null) return;
    final planned = state.plannedDuration(preset);
    final totalMs = planned.inMilliseconds;
    if (totalMs <= 0) return;

    final now = at ?? DateTime.now();
    final remaining = target.difference(now);
    final elapsedMs = (totalMs - remaining.inMilliseconds).clamp(0, totalMs);
    final totalMinutes = planned.inMinutes;
    final segId = state.segmentId ?? 's-${started.microsecondsSinceEpoch}';
    final ownerUid = state.segmentOwnerUid ?? ref.read(userProvider).uid;

    var cp = state.checkpointPercent;
    var credited = state.creditedMinutes;
    FocusSession? latestSlice;

    for (final milestone in const [25, 50]) {
      if (cp >= milestone) continue;
      if (elapsedMs * 100 < totalMs * milestone) break;
      cp = milestone;
      final targetMinutes = (totalMinutes * milestone / 100).floor().clamp(
        0,
        totalMinutes,
      );
      if (targetMinutes > credited) {
        credited = targetMinutes;
        latestSlice = FocusSession(
          id: segId,
          subjectId: state.subjectId ?? '',
          startedAt: started,
          minutes: targetMinutes,
          ownerUid: ownerUid,
          partial: true,
          checkpoint: milestone,
        );
      }
    }

    if (cp != state.checkpointPercent || credited != state.creditedMinutes) {
      if (latestSlice != null) {
        _completionJournal[latestSlice.id] = latestSlice;
      }
      state = state.copyWith(checkpointPercent: cp, creditedMinutes: credited);
      if (latestSlice != null) {
        _scheduleRecovery();
      } else {
        unawaited(_persist());
      }
    }
  }

  Duration _clampedRemaining() {
    final target = state.targetEnd;
    if (target == null) return state.remaining;
    final diff = target.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  void _advance({required bool log}) {
    final finished = state.phase;
    final wasRunning = state.running;
    _ticker?.cancel();

    if (finished == TimerPhase.focus) {
      final started = state.segmentStartedAt ?? DateTime.now();
      // The block's real length, not the plan's: one the dock stretched or
      // trimmed is logged as it was actually run.
      final totalMinutes = state.plannedDuration(preset).inMinutes;
      if (log) {
        _completions.add(totalMinutes);
        final session = FocusSession(
          id: state.segmentId ?? 's-${started.microsecondsSinceEpoch}',
          subjectId: state.subjectId ?? '',
          startedAt: started,
          minutes: totalMinutes,
          ownerUid: state.segmentOwnerUid ?? ref.read(userProvider).uid,
        );
        _completionJournal[session.id] = session;
      }
    }

    final nextSegments = finished == TimerPhase.focus
        ? state.completedFocusSegments + 1
        : state.completedFocusSegments;

    final nextPhase = switch (finished) {
      TimerPhase.focus =>
        nextSegments % preset.segments == 0
            ? TimerPhase.longBreak
            : TimerPhase.shortBreak,
      TimerPhase.shortBreak || TimerPhase.longBreak => TimerPhase.focus,
    };

    final duration = _durationFor(nextPhase);
    // A block reached while paused has not begun; start() stamps it later.
    final nextStarted = nextPhase == TimerPhase.focus && wasRunning
        ? DateTime.now()
        : null;
    state = TimerState(
      phase: nextPhase,
      running: wasRunning,
      remaining: duration,
      targetEnd: wasRunning ? DateTime.now().add(duration) : null,
      completedFocusSegments: nextSegments,
      presetIndex: state.presetIndex,
      subjectId: state.subjectId,
      sampledFocusDuration:
          nextPhase == TimerPhase.focus && preset.isRandomFocus
          ? duration
          : null,
      segmentStartedAt: nextStarted,
      segmentId: nextStarted == null
          ? null
          : 's-${nextStarted.microsecondsSinceEpoch}',
      segmentOwnerUid: nextPhase == TimerPhase.focus
          ? ref.read(userProvider).uid
          : null,
    );
    if (_completionJournal.isEmpty) {
      unawaited(_persist());
    } else {
      _scheduleRecovery();
    }

    if (wasRunning) _startTicker();
  }
}

final timerProvider = NotifierProvider<TimerNotifier, TimerState>(
  TimerNotifier.new,
);

// -- Persisted-JSON readers --------------------------------------------------
//
// The timer snapshot is read during bootstrap, so a malformed value must
// degrade to a default rather than throw out of the launch path.

int _intOr(Object? value, int fallback) =>
    value is num && value.isFinite ? value.toInt() : fallback;

String? _stringOrNull(Object? value) => value is String ? value : null;

DateTime? _dateOrNull(Object? value) {
  // JSON reads 1e999 as infinity, which has no whole number to give.
  if (value is! num || !value.isFinite) return null;
  try {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  } on ArgumentError {
    // Outside the range DateTime can represent — treat it as unknown.
    return null;
  }
}

// -- Daily goal --------------------------------------------------------------

class DailyGoalsNotifier extends Notifier<DailyGoals> {
  @override
  DailyGoals build() =>
      const DailyGoals(defaultMinutes: SeedData.focusGoalMinutes);

  LocalStore get _store => ref.read(localStoreProvider);

  /// Restores the stored goal.
  ///
  /// Two keys, read separately because they were written separately: the one
  /// number onboarding sets, and the per-day overrides the goal editor adds.
  /// An install that has only ever set the one number keeps it.
  void hydrate(int? storedDefault, Map<String, dynamic>? storedDays) {
    state = DailyGoals(
      defaultMinutes: storedDefault != null && storedDefault > 0
          ? storedDefault
          : SeedData.focusGoalMinutes,
      byWeekday: DailyGoals.readOverrides(storedDays),
    );
  }

  /// Sets the goal for every day — the onboarding step's single number.
  ///
  /// Clears the per-day overrides: this is the "start over" write, and a
  /// Wednesday left over from a previous setup would be a target with no
  /// visible source.
  Future<void> set(int minutes) async {
    state = DailyGoals(defaultMinutes: minutes);
    await _store.setInt(StoreKeys.dailyGoal, minutes);
    await _store.setMap(StoreKeys.dailyGoalDays, const {});
  }

  /// Gives one weekday a target of its own.
  Future<void> setDay(int weekday, int minutes) async {
    state = state.copyWith(byWeekday: {...state.byWeekday, weekday: minutes});
    await _store.setMap(StoreKeys.dailyGoalDays, state.toJson());
  }
}

final dailyGoalProvider = NotifierProvider<DailyGoalsNotifier, DailyGoals>(
  DailyGoalsNotifier.new,
);

/// Today's target, in minutes.
///
/// Read through the clock rather than stored, so the number on screen is the
/// one for the day the user is actually in.
final todayGoalMinutesProvider = Provider<int>((ref) {
  final goals = ref.watch(dailyGoalProvider);
  return goals.forWeekday(ref.watch(focusCalendarDateProvider).weekday);
});

/// Seconds of focus logged today, including the block in flight.
///
/// The block in flight counts from the moment the timer is started and is
/// banked when the round finishes: the engine writes the session on
/// completion, so nothing here has to be remembered across a pause, a restart
/// or a cold launch. Seconds rather than minutes because the ring draws the
/// difference — a minute is a tenth of a degree on an eight-hour goal, and a
/// gauge that moves in visible steps reads as a fault.
final liveFocusSecondsTodayProvider = Provider<int>((ref) {
  final banked = ref.watch(focusMinutesTodayProvider) * 60;
  final timer = ref.watch(timerProvider);
  final started = timer.segmentStartedAt;
  // A block is logged on the day it started. One begun before midnight lands
  // in yesterday's total when it finishes, so counting it here would fill
  // today's ring and then take the time back.
  if (timer.phase != TimerPhase.focus ||
      started == null ||
      !_sameDay(started, ref.watch(focusCalendarDateProvider))) {
    return banked;
  }
  return banked + unbankedFocusSeconds(ref, timer, started);
});

/// The checkpoint row is already included in session totals. Only the
/// remainder of the active segment is new time for goals and to-dos.
int unbankedFocusSeconds(Ref ref, TimerState timer, DateTime started) {
  final presets = ref.watch(presetsProvider);
  final preset = presets[timer.presetIndex.clamp(0, presets.length - 1)];
  final elapsed = timer.plannedDuration(preset) - timer.remaining;
  if (elapsed.isNegative) return 0;
  final segId = timer.segmentId ?? 's-${started.microsecondsSinceEpoch}';
  final bankedForSegment = ref
      .watch(sessionsProvider)
      .where((s) => s.completed && s.id == segId)
      .fold(0, (sum, s) => sum + s.minutes);
  return (elapsed.inSeconds - bankedForSegment * 60).clamp(0, elapsed.inSeconds);
}

/// 0..1 progress toward today's goal.
final todayGoalProgressProvider = Provider<double>((ref) {
  final goal = ref.watch(todayGoalMinutesProvider);
  if (goal <= 0) return 0;
  return (ref.watch(liveFocusSecondsTodayProvider) / (goal * 60)).clamp(
    0.0,
    1.0,
  );
});

// -- Presets -----------------------------------------------------------------

/// Saved custom plans and stock presets the user chose to remove.
@immutable
class PlanLibrary {
  const PlanLibrary({this.plans = const [], this.hidden = const {}});

  final List<CustomPlan> plans;
  final Set<String> hidden;

  List<PomodoroPreset> get presets => [
    for (final preset in SeedData.presets)
      if (!hidden.contains(preset.key)) preset,
    for (final plan in plans) plan.toPreset(),
  ];

  Map<String, dynamic> toJson() => {
    'version': 1,
    'plans': [for (final plan in plans) plan.toJson()],
    'hidden': hidden.toList(),
  };
}

class PlanLibraryNotifier extends Notifier<PlanLibrary> {
  @override
  PlanLibrary build() => const PlanLibrary();

  void hydrate(Map<String, dynamic>? stored, {Map<String, dynamic>? legacy}) {
    if (stored == null) {
      final plan = legacy == null ? null : CustomPlan.fromJson(legacy);
      state = PlanLibrary(plans: plan == null ? const [] : [plan]);
      return;
    }
    final plans = <CustomPlan>[];
    final rawPlans = stored['plans'];
    if (rawPlans is List) {
      for (final raw in rawPlans) {
        if (raw is! Map<String, dynamic>) continue;
        final plan = CustomPlan.fromJson(raw);
        if (plan != null && !plans.any((item) => item.id == plan.id)) {
          plans.add(plan);
        }
      }
    }
    final stockKeys = SeedData.presets.map((preset) => preset.key).toSet();
    final rawHidden = stored['hidden'];
    final hidden = rawHidden is List
        ? rawHidden.whereType<String>().where(stockKeys.contains).toSet()
        : <String>{};
    var next = PlanLibrary(plans: List.unmodifiable(plans), hidden: hidden);
    // Corrupt or obsolete configuration must never leave a timer without a
    // plan. Restore one stock plan rather than dropping valid custom plans.
    if (next.presets.isEmpty) {
      hidden.remove(SeedData.presets.first.key);
      next = PlanLibrary(plans: List.unmodifiable(plans), hidden: hidden);
    }
    state = next;
  }

  Future<void> _apply(PlanLibrary next) async {
    final previous = state.presets;
    final timer = ref.read(timerProvider.notifier);
    state = next;
    timer.reconcilePresets(previous, next.presets);
    await ref
        .read(localStoreProvider)
        .setMap(StoreKeys.planLibrary, next.toJson());
  }

  Future<void> save(CustomPlan plan) async {
    // Normalize names and duration bounds through the same path as hydration.
    final normalized = CustomPlan.fromJson(plan.toJson());
    if (normalized == null) return;
    final plans = [...state.plans];
    final index = plans.indexWhere((item) => item.id == normalized.id);
    if (index < 0) {
      plans.add(normalized);
    } else {
      plans[index] = normalized;
    }
    await _apply(
      PlanLibrary(plans: List.unmodifiable(plans), hidden: state.hidden),
    );
  }

  /// Returns false when the requested removal would leave no usable plan.
  Future<bool> remove(String key) async {
    final next = PlanLibrary(
      plans: List.unmodifiable(
        state.plans.where((plan) => plan.toPreset().key != key),
      ),
      hidden: Set.unmodifiable({
        ...state.hidden,
        if (SeedData.presets.any((preset) => preset.key == key)) key,
      }),
    );
    if (next.presets.isEmpty) return false;
    await _apply(next);
    return true;
  }

  Future<void> restoreStock() => _apply(PlanLibrary(plans: state.plans));

  Future<void> clear() => _apply(const PlanLibrary());
}

final planLibraryProvider = NotifierProvider<PlanLibraryNotifier, PlanLibrary>(
  PlanLibraryNotifier.new,
);

/// Compatibility facade for the single-plan storage used by older versions.
class CustomPlanNotifier extends Notifier<CustomPlan?> {
  @override
  CustomPlan? build() => ref.watch(planLibraryProvider).plans.lastOrNull;

  /// Reads the stored plan. An unreadable one leaves the user on the shipped
  /// presets rather than opening the timer on a plan they cannot see.
  void hydrate(Map<String, dynamic>? stored) {
    ref
        .read(planLibraryProvider.notifier)
        .hydrate(
          ref.read(localStoreProvider).getMap(StoreKeys.planLibrary),
          legacy: stored,
        );
  }

  Future<void> set(CustomPlan plan) async {
    final store = ref.read(localStoreProvider);
    await ref.read(planLibraryProvider.notifier).save(plan);
    await store.setMap(StoreKeys.customPlan, plan.toJson());
  }
}

final customPlanProvider = NotifierProvider<CustomPlanNotifier, CustomPlan?>(
  CustomPlanNotifier.new,
);

/// Every preset on offer: the shipped ones, plus the user's own plan once they
/// have set one.
///
/// The custom plan is always last, which is what keeps its index stable for as
/// long as it exists — the timer stores an index, not a preset, so a plan that
/// moved around the list would be a plan the timer could come back to wearing
/// the wrong numbers.
final presetsProvider = Provider<List<PomodoroPreset>>((ref) {
  return ref.watch(planLibraryProvider).presets;
});
