import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/seed.dart';
import '../services/community_board_roster.dart';
import '../services/leaderboard_service.dart';
import '../services/study_group_service.dart';
import '../services/local_store.dart';
import '../services/achievement_service.dart';
import 'app_providers.dart';
import 'shield_providers.dart';
import 'study_providers.dart';
import 'goal_planner_providers.dart';

// -- Achievements ------------------------------------------------------------

/// Catalogue ids whose progress can be measured from state the app really
/// keeps.
///
/// The seed catalogue also carries aspirational badges — shields blocked,
/// groups joined, challenges won, strict four-hour blocks, account age — and
/// nothing records any of that yet. They are left out rather than shown: a
/// locked tile no user action can ever move is a goal in name only, and the
/// whole point of the cabinet is that its numbers are true.
const _measurableBadgeIds = achievementIds;

/// Marks an unlock restored from a store written before timestamps were
/// persisted. The cabinet renders it as "Earned earlier" rather than inventing
/// a date.
final _unknownUnlockTime = DateTime.fromMillisecondsSinceEpoch(0);

/// True when [at] is the unknown-time sentinel above.
bool isUnknownUnlockTime(DateTime? at) => at == _unknownUnlockTime;

class AchievementsNotifier extends Notifier<List<Achievement>> {
  String _uid = '';
  String _historyOwner = '';
  Map<String, dynamic> _accounts = {};
  Map<String, bool> _linkedOwners = {};
  Map<String, dynamic> _aliases = {};
  Future<void> _writes = Future.value();
  bool _suspended = false;

  /// Unlock timestamps live under their own key: [StoreKeys.achievements] is
  /// the bool map bootstrap already reads, and widening it to epoch millis
  /// would silently break that read. The dotted name follows the convention of
  /// every other store key and should move into [StoreKeys] with the next
  /// store change.
  static const _unlockedAtKey = 'achievements.unlockedAt';

  void _reloadStoredCabinet() {
    _historyOwner = _store.getString(StoreKeys.achievementHistoryOwner) ?? _uid;
    _accounts = _store.getMap(StoreKeys.achievementAccounts) ?? {};
    _linkedOwners = _store.getBoolMap(StoreKeys.achievementLinkedOwners);
    _aliases = _store.getMap(StoreKeys.achievementAliases) ?? {};
  }

  @override
  List<Achievement> build() {
    _suspended = false;
    _uid = ref.read(userProvider).uid;
    _reloadStoredCabinet();
    if (!ref.read(userProvider).isAnonymous) {
      _linkedOwners = {..._linkedOwners, _uid: true};
    }
    ref.listen(userProvider, (previous, profile) {
      final uid = profile.uid;
      if (_suspended) {
        _uid = uid;
        state = _catalogue();
        return;
      }
      if (uid == _uid) {
        if (!profile.isAnonymous && _linkedOwners[uid] != true) {
          _linkedOwners = {..._linkedOwners, uid: true};
          unawaited(_persist());
        }
        return;
      }
      // Refresh restored per-account unlock snapshots from disk before
      // switching identities (e.g. sign-out then sign-in on the same device).
      _reloadStoredCabinet();
      // A never-linked guest may carry its own earns into its first account.
      // Signed-out registered accounts remain separate, even though the UI
      // describes both signed-out and guest profiles as anonymous.
      final firstLink =
          previous?.isAnonymous == true &&
          (_linkedOwners[_uid] == false ||
              _store.getBool('achievements.linked.$_uid') == false) &&
          !profile.isAnonymous;
      if ((_uid.isEmpty && _historyOwner.isEmpty) || firstLink) {
        _aliases = {..._aliases, _uid: uid};
        _accounts = {
          ..._accounts,
          uid: mergeAchievementTimes(
            readAchievementTimes(_accounts[uid]),
            earnedTimes,
          ),
        }..remove(_uid);
        if (_historyOwner == _uid) _historyOwner = uid;
      }
      if (!profile.isAnonymous) _linkedOwners = {..._linkedOwners, uid: true};
      // Switch synchronously, before any cloud result or session event can
      // present the previous account's cabinet.
      _uid = uid;
      state = _restoreLocal(
        _catalogue(),
        _store.getBoolMap(StoreKeys.achievements),
      );
      _recompute();
      unawaited(_persist());
    });
    // Every session-derived badge is measured from the session log, not the
    // stats aggregate (see [_recompute]), so the log's own event is the only
    // signal needed for it; subjects and breath events feed the rest. Keeping
    // the wiring here means the timer never has to know badges exist.
    ref.listen(sessionsProvider, (_, _) => refresh());
    ref.listen(subjectsProvider, (_, _) => refresh());
    ref.listen(breathEventsProvider, (_, _) => refresh());

    return _catalogue();
  }

  List<Achievement> _restoreLocal(
    List<Achievement> base,
    Map<String, bool> unlocked,
  ) {
    final savedTimes = readAchievementTimes(_accounts[_uid]);
    if (savedTimes.isNotEmpty) {
      return [
        for (final badge in base)
          if (savedTimes.containsKey(badge.id))
            badge.copyWith(
              progress: badge.target,
              unlockedAt: DateTime.fromMillisecondsSinceEpoch(
                savedTimes[badge.id]!,
              ),
            )
          else
            badge,
      ];
    }
    if (_accounts.isEmpty && unlocked.isNotEmpty) {
      final times = _store.getMap(_unlockedAtKey);
      return [
        for (final a in base)
          if (unlocked[a.id] == true && !a.unlocked)
            a.copyWith(
              progress: a.target,
              unlockedAt: _restoredTime(times, a.id),
            )
          else
            a,
      ];
    }
    return base;
  }

  static List<Achievement> _catalogue() => [
    for (final badge in SeedData.badges)
      if (_measurableBadgeIds.contains(badge.id)) badge,
  ];

  LocalStore get _store => ref.read(localStoreProvider);

  /// Restores persisted unlocks, then re-measures immediately: bootstrap calls
  /// this after the stats, subjects and session log are in, so the first frame
  /// already shows measured progress rather than zeros.
  void hydrate(Map<String, bool> unlocked) {
    _suspended = false;
    _reloadStoredCabinet();
    state = _restoreLocal(state, unlocked);
    _recompute();
    // Migrate the old device cabinet once, including its original dates.
    unawaited(_persist());
  }

  Map<String, int> _timesFor(List<Achievement> list) => {
    for (final badge in list)
      if (badge.unlocked) badge.id: badge.unlockedAt!.millisecondsSinceEpoch,
  };

  Map<String, int> get earnedTimes => _timesFor(state);

  void _applyTimes(Map<String, int> times) {
    state = [
      for (final badge in state)
        if (times.containsKey(badge.id))
          badge.copyWith(
            progress: badge.target,
            unlockedAt: DateTime.fromMillisecondsSinceEpoch(times[badge.id]!),
          )
        else
          badge,
    ];
  }

  Future<void> restoreBackup(String uid, Map<String, int> remote) async {
    if (_suspended || uid != _uid) return;
    final merged = mergeAchievementTimes(earnedTimes, remote);
    if (_sameAchievementTimes(earnedTimes, merged)) return;
    _applyTimes(merged);
    await _persist();
  }

  static DateTime _restoredTime(Map<String, dynamic>? times, String id) {
    final millis = readAchievementTimes(times)[id];
    return DateTime.fromMillisecondsSinceEpoch(millis ?? 0);
  }

  bool _owns(String owner) =>
      owner == _uid ||
      _aliases[owner] == _uid ||
      (owner.isEmpty && _historyOwner == _uid);

  /// Re-measures every badge from live state, moves the progress bars and
  /// permanently unlocks whatever is genuinely earned.
  ///
  /// Unlocks are one-way — a badge earned with a 30-day streak stays earned
  /// when the streak later lapses — which is why only the unlock and its
  /// timestamp are persisted and progress is recomputed from state instead.
  Future<void> refresh() async {
    if (_suspended) return;
    if (_recompute()) {
      await _persist();
    } else {
      // A write that failed earlier is retried rather than reported again.
      await _writes.catchError((Object _) => _persist());
    }
  }

  /// The synchronous half of [refresh]; true when something was newly unlocked
  /// and therefore needs persisting.
  bool _recompute() {
    final measured = _measureList(state);
    if (measured.changed) state = measured.list;
    return measured.unlockedNew;
  }

  ({List<Achievement> list, bool changed, bool unlockedNew}) _measureList(
    List<Achievement> current,
  ) {
    // Measured from the session log, never from the stats aggregate: a badge
    // is a claim about the user, and the aggregate is a running total that a
    // cleared log would leave behind.
    final sessions = ref
        .read(sessionsProvider)
        .where((session) => _owns(session.ownerUid))
        .toList(growable: false);
    final subjects = ref.read(subjectsProvider);
    final walkedAway = ref
        .read(breathEventsProvider)
        .where((e) => e.walkedAway && _owns(e.ownerUid))
        .length;
    final now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
    );

    var changed = false;
    var unlockedNew = false;
    final next = <Achievement>[];
    for (final badge in current) {
      if (badge.unlocked) {
        next.add(badge);
        continue;
      }
      final progress = _measure(badge.id, sessions, subjects, walkedAway);
      if (progress == null) {
        next.add(badge);
      } else if (progress >= badge.target) {
        next.add(badge.copyWith(progress: badge.target, unlockedAt: now));
        changed = true;
        unlockedNew = true;
      } else if (progress != badge.progress) {
        next.add(badge.copyWith(progress: progress));
        changed = true;
      } else {
        next.add(badge);
      }
    }

    return (list: next, changed: changed, unlockedNew: unlockedNew);
  }

  Future<void> _persist() => _persistTimes(earnedTimes);

  Future<void> _persistTimes(Object listOrTimes) {
    if (_suspended) return _writes;
    final times = listOrTimes is List<Achievement>
        ? _timesFor(listOrTimes)
        : listOrTimes as Map<String, int>;
    _accounts = {..._accounts, _uid: times};
    final accounts = Map<String, dynamic>.of(_accounts);
    final historyOwner = _historyOwner;
    final linkedOwners = Map<String, bool>.of(_linkedOwners);
    final aliases = Map<String, dynamic>.of(_aliases);
    final store = _store;
    // Chained after the previous write settles, failed or not: one failed
    // write must not stop every later one.
    _writes = _writes.catchError((Object _) {}).then((_) async {
      await store.setString(StoreKeys.achievementHistoryOwner, historyOwner);
      await store.setMap(StoreKeys.achievementAccounts, accounts);
      await store.setBoolMap(StoreKeys.achievementLinkedOwners, linkedOwners);
      await store.setMap(StoreKeys.achievementAliases, aliases);
      // Keep the legacy read path compatible with old exports/bootstrap.
      await store.setBoolMap(StoreKeys.achievements, {
        for (final id in times.keys) id: true,
      });
      await store.setMap(_unlockedAtKey, times);
    });
    return _writes;
  }

  /// Waits for pending writes, retrying once when the last one failed.
  Future<void> flushLocal() => _writes.catchError((Object _) => _persist());

  /// Stops writes before deletion wipes the store. A write that failed
  /// earlier does not block deletion: everything it held is removed anyway.
  Future<void> suspendForDeletion() {
    _suspended = true;
    return _writes.catchError((Object _) {});
  }

  void resumeAfterFailedDeletion() {
    _suspended = false;
    unawaited(refresh());
  }

  List<Achievement> get unlockedList =>
      state.where((a) => a.unlocked).toList(growable: false);
}

final achievementsProvider =
    NotifierProvider<AchievementsNotifier, List<Achievement>>(
      AchievementsNotifier.new,
    );

final unlockedCountProvider = Provider<int>(
  (ref) => ref.watch(achievementsProvider).where((a) => a.unlocked).length,
);

enum AchievementBackupStatus { localOnly, syncing, saved, pending }

final achievementBackupStatusProvider = StateProvider<AchievementBackupStatus>((
  ref,
) {
  ref.watch(userProvider.select((user) => (user.uid, user.isAnonymous)));
  return AchievementBackupStatus.localOnly;
});

final achievementServiceProvider = Provider<AchievementService>(
  (ref) =>
      ref.watch(authServiceProvider).usesRemoteCredentials &&
          FirebaseLeaderboardService.isSupported
      ? FirebaseAchievementService()
      : const UnavailableAchievementService(),
);

final achievementAccountProvider = Provider<String?>((ref) {
  final profile = ref.watch(userProvider);
  if (profile.isAnonymous ||
      profile.uid.isEmpty ||
      !ref.read(authServiceProvider).signedIn) {
    return null;
  }
  return profile.uid;
});

final achievementCloudProvider = StreamProvider<Map<String, int>>((ref) {
  ref.state = const AsyncData({});
  final uid = ref.watch(achievementAccountProvider);
  final service = ref.watch(achievementServiceProvider);
  if (uid == null || !service.available) return Stream.value(const {});
  return service.watch(uid);
});

bool _sameAchievementTimes(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length &&
    a.entries.every((entry) => b[entry.key] == entry.value);

/// Retries locally retained unlocks after connectivity/rules are repaired.
/// An account change disposes the old publisher; late results cannot hydrate
/// or mark the next account as backed up.
final achievementSyncProvider = Provider<Future<void> Function()>((ref) {
  final uid = ref.watch(achievementAccountProvider);
  final service = ref.watch(achievementServiceProvider);
  var disposed = false;
  Future<void>? sending;
  Map<String, int>? confirmed;
  ref.onDispose(() => disposed = true);

  void status(AchievementBackupStatus value) {
    if (!disposed) {
      ref.read(achievementBackupStatusProvider.notifier).state = value;
    }
  }

  Future<void> publish() async {
    if (disposed || ref.read(accountMutationProvider)) return;
    final profile = ref.read(userProvider);
    if (uid != null && (profile.uid != uid || profile.isAnonymous)) return;
    if (uid == null || !service.available) {
      status(AchievementBackupStatus.localOnly);
      return;
    }
    if (sending != null) {
      await sending;
      if (!disposed) await publish();
      return;
    }
    final earned = ref.read(achievementsProvider.notifier).earnedTimes;
    if (confirmed != null && _sameAchievementTimes(confirmed!, earned)) {
      status(AchievementBackupStatus.saved);
      return;
    }
    if (earned.isEmpty) return;
    status(AchievementBackupStatus.syncing);
    sending = (() async {
      try {
        await service.save(uid, earned).timeout(const Duration(seconds: 12));
        confirmed = earned;
        status(AchievementBackupStatus.saved);
      } catch (_) {
        status(AchievementBackupStatus.pending);
      }
    })();
    await sending;
    sending = null;
    if (!disposed &&
        !_sameAchievementTimes(
          earned,
          ref.read(achievementsProvider.notifier).earnedTimes,
        )) {
      unawaited(publish());
    }
  }

  ref.listen(achievementCloudProvider, (_, remote) {
    unawaited(
      Future<void>.microtask(() async {
        if (disposed || uid == null || ref.read(accountMutationProvider)) {
          return;
        }
        if (remote.hasError) {
          status(AchievementBackupStatus.pending);
          return;
        }
        if (remote.isLoading) {
          status(AchievementBackupStatus.syncing);
          return;
        }
        final times = remote.asData?.value;
        if (times == null) return;
        confirmed = times;
        await ref.read(achievementsProvider.notifier).restoreBackup(uid, times);
        if (!disposed) await publish();
      }),
    );
  }, fireImmediately: true);
  ref.listen(achievementsProvider, (_, _) => unawaited(publish()));
  if (uid != null && service.available) {
    final retry = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(publish()),
    );
    ref.onDispose(retry.cancel);
  }
  // Provider listeners cannot modify another provider during construction.
  unawaited(Future<void>.microtask(publish));
  return publish;
});

/// Progress toward the badge with [id], measured from the user's own session
/// log and the state the app really keeps. Returns null for an id nothing can
/// measure — the catalogue only contains [_measurableBadgeIds], so null is a
/// contract violation rather than a case the UI has to handle.
double? _measure(
  String id,
  List<FocusSession> sessions,
  List<Subject> subjects,
  int walkedAway,
) {
  final done = sessions.where((s) => s.completed).toList(growable: false);
  final finished = done.where((s) => !s.partial).toList(growable: false);
  return switch (id) {
    // Every session-derived number comes from the log — totals, streaks,
    // times of day and per-subject splits. The stats aggregate is deliberately
    // not read: it is a running total that a cleared log would leave behind,
    // and a badge unlocked by those would be credit the user never earned.
    'first_focus' => finished.isEmpty ? 0.0 : 1.0,
    // The streak is the longest run of consecutive days carrying a completed
    // session. That is the only definition the app can actually keep: nothing
    // in the session path updates the aggregate's streak fields, so pointing
    // these two badges at `stats.longestStreak` made them unreachable goals.
    'three_day_streak' ||
    'week_warrior' ||
    'month_king' => _longestStreak(finished).toDouble(),
    'five_hours' ||
    'ten_hours' ||
    'century_club' ||
    'hundred_hours' => _completedHours(done),
    'five_sessions' || 'steady_hand' => finished.length.toDouble(),
    'night_owl' => finished.any((s) => s.startedAt.hour >= 23) ? 1.0 : 0.0,
    'early_bird' => finished.any((s) => s.startedAt.hour < 6) ? 1.0 : 0.0,
    'deep_diver' => finished.any((s) => s.minutes >= 90) ? 1.0 : 0.0,
    'night_shift' =>
      finished.where((s) => s.startedAt.hour >= 23).length.toDouble(),
    'marathon' => _bestDayHours(done),
    'perfectionist' => _subjectTargetFraction(subjects, done),
    'subject_master' => _bestSubjectHours(done),
    'breath_master' => walkedAway.toDouble(),
    _ => null,
  };
}

/// Total hours across [sessions], which the caller has already filtered to
/// completed rows.
double _completedHours(List<FocusSession> sessions) =>
    sessions.fold(0, (sum, s) => sum + s.minutes) / 60;

/// Longest run of consecutive calendar days carrying at least one completed
/// session.
///
/// Derived from the log rather than read from the stats aggregate: the
/// aggregate's streak fields have no writer in the session path, and on a
/// first run they hold the seeder's demo numbers.
int _longestStreak(List<FocusSession> sessions) {
  final days = <DateTime>{
    for (final s in sessions)
      DateTime(s.startedAt.year, s.startedAt.month, s.startedAt.day),
  }.toList()..sort();

  var best = 0;
  var run = 0;
  DateTime? previous;
  for (final day in days) {
    // Compared as calendar dates, not instants: a 23-hour DST day would make
    // `difference().inDays` read as 0 and break the run.
    final consecutive =
        previous != null &&
        day == DateTime(previous.year, previous.month, previous.day + 1);
    run = consecutive ? run + 1 : 1;
    if (run > best) best = run;
    previous = day;
  }
  return best;
}

/// Hours on the user's best single day. Day-level facts can only come from the
/// session log — the stats aggregate does not carry dates.
double _bestDayHours(List<FocusSession> sessions) {
  final byDay = <int, int>{};
  for (final s in sessions) {
    final key =
        s.startedAt.year * 10000 + s.startedAt.month * 100 + s.startedAt.day;
    byDay[key] = (byDay[key] ?? 0) + s.minutes;
  }
  return byDay.values.fold(0, (a, b) => a > b ? a : b) / 60;
}

/// Hours logged in the user's strongest subject, across the whole log.
double _bestSubjectHours(List<FocusSession> sessions) {
  final bySubject = <String, int>{};
  for (final s in sessions) {
    if (s.subjectId.isEmpty) continue;
    bySubject[s.subjectId] = (bySubject[s.subjectId] ?? 0) + s.minutes;
  }
  return bySubject.values.fold(0, (a, b) => a > b ? a : b) / 60;
}

/// Share of this week's subject targets that have been met.
///
/// The week's minutes are summed from [sessions] rather than read from
/// [Subject.weekDone]: the subject counters are a lifetime total, not a weekly
/// one, so trusting them would credit this week with last term's work. The
/// targets themselves are real user settings.
double _subjectTargetFraction(
  List<Subject> subjects,
  List<FocusSession> sessions,
) {
  final tracked = subjects
      .where((s) => s.weekTarget > 0)
      .toList(growable: false);
  if (tracked.isEmpty) return 0;

  // Monday-aligned, matching the subject counters in study_providers.dart.
  final now = DateTime.now();
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final bySubject = <String, int>{};
  for (final s in sessions) {
    if (s.subjectId.isEmpty || s.startedAt.isBefore(monday)) continue;
    bySubject[s.subjectId] = (bySubject[s.subjectId] ?? 0) + s.minutes;
  }

  final met = tracked
      .where((s) => (bySubject[s.id] ?? 0) / 60 >= s.weekTarget)
      .length;
  return met / tracked.length;
}

// -- Study groups ------------------------------------------------------------

/// The user's own groups.
///
/// A group lives on this device: it holds a name, an icon, a weekly target and
/// a code to share. The hours are the user's real logged time, recomputed from
/// the session log so the bar moves when a session ends rather than on the
/// next launch.
///
/// There is no seeded group. A group nobody joined, with members nobody
/// invited, is not a feature — it is a screenshot.
final studyGroupServiceProvider = Provider<StudyGroupService>(
  (ref) =>
      ref.watch(authServiceProvider).usesRemoteCredentials &&
          FirebaseLeaderboardService.isSupported
      ? FirebaseStudyGroupService()
      : const UnavailableStudyGroupService(),
);
final cloudGroupsProvider = StreamProvider<List<StudyGroup>>((ref) {
  if (ref.state.hasValue) ref.state = const AsyncData([]);
  final service = ref.watch(studyGroupServiceProvider);
  final uid = ref.watch(accountUidProvider);
  if (!service.available || uid == null || !ref.watch(canUseGroupsProvider)) {
    return Stream.value([]);
  }
  return service.watchGroups(uid);
});
final groupsProvider = Provider<List<StudyGroup>>((ref) {
  final groups = ref.watch(cloudGroupsProvider);
  if (groups.isLoading || groups.hasError) return [];
  return groups.asData?.value ?? [];
});
final groupMembersProvider = StreamProvider.autoDispose
    .family<List<GroupMember>, String>((ref, id) {
      ref.state = const AsyncData([]);
      final uid = ref.watch(accountUidProvider);
      final allowed = ref.watch(canUseGroupsProvider);
      final groups = ref.watch(groupsProvider);
      if (uid == null ||
          !allowed ||
          !groups.any((g) => g.id == id && g.memberIds.contains(uid))) {
        return Stream.value(const <GroupMember>[]);
      }
      return ref.watch(studyGroupServiceProvider).watchMembers(id);
    });
final canUseGroupsProvider = Provider<bool>(
  (ref) => !ref.watch(userProvider).isAnonymous,
);
final groupClockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 30), (_) => DateTime.now());
});
final groupWeekProvider = Provider<String>(
  (ref) => weekKey(
    (ref.watch(groupClockProvider).valueOrNull ?? DateTime.now()).toUtc(),
  ),
);
final groupWeekMinutesProvider = Provider<int>((ref) {
  final now = ref.watch(groupClockProvider).valueOrNull ?? DateTime.now();
  final utc = now.toUtc();
  final start = DateTime.utc(utc.year, utc.month, utc.day - utc.weekday + 1);
  return ref
      .watch(sessionsProvider)
      .where(
        (s) =>
            s.completed &&
            _ownsBoardTime(ref, s.ownerUid) &&
            !s.startedAt.isBefore(start) &&
            !s.startedAt.isAfter(now),
      )
      .fold(0, (sum, s) => sum + s.minutes);
});
final groupSyncErrorProvider = StateProvider<String?>((ref) => null);
final groupPublisherProvider = Provider<void>((ref) {
  var disposed = false;
  var sending = false;
  var queued = false;
  Object? lastPublished;
  ref.onDispose(() => disposed = true);
  Future<void> publish() async {
    if (disposed || ref.read(accountMutationProvider)) return;
    if (sending) {
      queued = true;
      return;
    }
    final service = ref.read(studyGroupServiceProvider);
    if (!service.available || !ref.read(canUseGroupsProvider)) return;
    final groups = ref.read(groupsProvider);
    final timer = ref.read(timerProvider);
    final preset = ref.read(presetsProvider)[timer.presetIndex];
    final end =
        timer.running &&
            timer.phase == TimerPhase.focus &&
            !timer.hidesDuration(preset)
        ? timer.targetEnd
        : null;
    final week = ref.read(groupWeekProvider);
    final minutes = ref.read(groupWeekMinutesProvider).clamp(0, 10080);
    final name = ref.read(userProvider).displayName;
    final payload = (
      ref.read(accountUidProvider),
      groups.map((g) => g.id).join(','),
      week,
      minutes,
      name,
      end,
    );
    if (payload == lastPublished) return;
    sending = true;
    try {
      await Future.wait([
        for (final group in groups)
          service.publish(group.id, week, minutes, name, end),
      ]);
      lastPublished = payload;
      if (!disposed) ref.read(groupSyncErrorProvider.notifier).state = null;
    } catch (_) {
      if (!disposed) {
        ref.read(groupSyncErrorProvider.notifier).state =
            'Your latest progress has not synced. We will retry shortly.';
      }
    } finally {
      sending = false;
      if (queued && !disposed) {
        queued = false;
        unawaited(publish());
      }
    }
  }

  ref.listen(groupsProvider, (_, _) => unawaited(publish()));
  ref.listen(groupWeekMinutesProvider, (_, _) => unawaited(publish()));
  ref.listen(userProvider, (_, _) => unawaited(publish()));
  ref.listen(
    timerProvider.select((t) => (t.running, t.phase, t.targetEnd)),
    (_, _) => unawaited(publish()),
  );
  ref.listen(groupClockProvider, (_, _) => unawaited(publish()));
  unawaited(publish());
});

// -- Leaderboard -------------------------------------------------------------
bool _ownsBoardTime(Ref ref, String owner, {String? account}) {
  final uid = account ?? ref.watch(userProvider.select((user) => user.uid));
  final store = ref.read(localStoreProvider);
  final historyOwner =
      store.getString(StoreKeys.achievementHistoryOwner) ?? uid;
  final aliases = store.getMap(StoreKeys.achievementAliases) ?? const {};
  return owner == uid ||
      aliases[owner] == uid ||
      (owner.isEmpty && historyOwner == uid);
}

/// Hours of completed focus logged since Monday 00:00 local — the span the
/// subject rings and the heatmap call "this week".
///
/// Deliberately not [weekTotalHoursProvider]: that one is a rolling
/// last-seven-days window, so reading it under a "This week" label put the
/// board and the rest of the app on different weeks.
/// The Monday that starts this week, from the calendar date the app keeps.
///
/// Every weekly figure counts from here and watches that date, so when a new
/// week begins under a running app they all move to it together.
DateTime _boardMonday(Ref ref) {
  final day = ref.watch(focusCalendarDateProvider);
  return DateTime(day.year, day.month, day.day - (day.weekday - 1));
}

final leaderboardWeekHoursProvider = Provider<double>((ref) {
  final now = DateTime.now();
  final monday = _boardMonday(ref);
  var minutes = 0;
  for (final session in ref.watch(sessionsProvider)) {
    if (!session.completed) continue;
    if (!_ownsBoardTime(ref, session.ownerUid) ||
        session.startedAt.isAfter(now)) {
      continue;
    }
    if (session.startedAt.isBefore(monday)) continue;
    minutes += session.minutes;
  }
  return minutes / 60;
});

/// The same window, one week earlier — the only honest comparison the app can
/// draw without a server, because it is against the user's own history.
final previousWeekHoursProvider = Provider<double>((ref) {
  final thisMonday = _boardMonday(ref);
  final lastMonday = DateTime(
    thisMonday.year,
    thisMonday.month,
    thisMonday.day - 7,
  );

  var minutes = 0;
  for (final session in ref.watch(sessionsProvider)) {
    if (!session.completed) continue;
    if (!_ownsBoardTime(ref, session.ownerUid)) continue;
    final at = session.startedAt;
    if (at.isBefore(lastMonday) || !at.isBefore(thisMonday)) continue;
    minutes += session.minutes;
  }
  return minutes / 60;
});

/// Completed sessions logged this week.
final weekSessionCountProvider = Provider<int>((ref) {
  final now = DateTime.now();
  final monday = _boardMonday(ref);
  return ref
      .watch(sessionsProvider)
      .where(
        (s) =>
            s.completed &&
            !s.partial &&
            _ownsBoardTime(ref, s.ownerUid) &&
            !s.startedAt.isBefore(monday) &&
            !s.startedAt.isAfter(now),
      )
      .length;
});

/// Clock timestamp for weekly leaderboard progression; refreshed when the
/// board opens, resumes, or pulls to refresh without spawning background timers.
final boardClockProvider = StateProvider<DateTime>((ref) => DateTime.now());

/// Whether deterministic community starter rows are merged into the live board.
final communityBoardEnabledProvider = Provider<bool>(
  (ref) => FirebaseLeaderboardService.isSupported,
);

/// The board for the selected scope.
final leaderboardProvider = Provider<List<LeaderboardEntry>>((ref) {
  final boardAsync = ref.watch(weekBoardProvider);
  final rows = boardAsync.valueOrNull ?? const <BoardRow>[];
  final myUid = ref.watch(accountUidProvider);
  final profile = ref.watch(userProvider);
  final communityEnabled = ref.watch(communityBoardEnabledProvider);

  final combined =
      communityEnabled && boardAsync.hasValue && !boardAsync.hasError
      ? _mergeWithCommunity(
          rows,
          CommunityBoardRoster.rowsForWeek(
            ref.watch(currentWeekKeyProvider),
            ref.watch(boardClockProvider),
          ),
        )
      : rows;

  return [
    for (final row in combined)
      LeaderboardEntry(
        uid: row.uid,
        name:
            row.uid == myUid &&
                profile.uid == myUid &&
                profile.displayName.trim().isNotEmpty
            ? cappedDisplayName(profile.displayName)
            : row.name,
        hours: row.minutes / 60,
        level: row.level,
        avatarPhoto: row.avatarPhoto,
        avatarIcon: row.avatarIcon,
        avatarColor: row.avatarColor,
        isMe: myUid != null && row.uid == myUid,
      ),
  ];
});

List<BoardRow> _mergeWithCommunity(
  List<BoardRow> remote,
  List<BoardRow> community,
) {
  final byUid = <String, BoardRow>{
    for (final row in community) row.uid: row,
    for (final row in remote) row.uid: row,
  };
  final merged = byUid.values.toList(growable: false)
    ..sort((a, b) {
      final byMinutes = b.minutes.compareTo(a.minutes);
      return byMinutes != 0 ? byMinutes : a.name.compareTo(b.name);
    });
  return merged;
}

/// The signed-in user's row, wherever they are in the list.
final myRankProvider = Provider<LeaderboardEntry?>(
  (ref) => ref.watch(leaderboardProvider).where((e) => e.isMe).firstOrNull,
);

/// The backend the board is read from and written to.
final leaderboardServiceProvider = Provider<LeaderboardService>((ref) {
  final service =
      ref.watch(authServiceProvider).usesRemoteCredentials &&
          FirebaseLeaderboardService.isSupported
      ? FirebaseLeaderboardService(
          localMinutesBefore: (timestamp) {
            final account = ref.read(userProvider).uid;
            final day = ref.read(focusCalendarDateProvider);
            final start = DateTime(
              day.year,
              day.month,
              day.day - day.weekday + 1,
            );
            return ref
                .read(sessionsProvider)
                .where(
                  (s) =>
                      s.completed &&
                      _ownsBoardTime(ref, s.ownerUid, account: account) &&
                      !s.startedAt.isBefore(start) &&
                      s.startedAt.millisecondsSinceEpoch <= timestamp,
                )
                .fold<int>(0, (sum, s) => sum + s.minutes);
          },
        )
      : const UnavailableLeaderboardService();
  ref.onDispose(service.dispose);
  return service;
});

/// Whether the user has chosen to appear on the board.
///
/// Off by default, and off means nothing is written: publishing a study
/// record under someone's name is not something to opt out of afterwards.
class BoardOptInNotifier extends Notifier<bool> {
  final _requests = <String, int>{};
  bool _disposed = false;

  @override
  bool build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return false;
  }

  LocalStore get _store => ref.read(localStoreProvider);

  void hydrate(bool? stored) => state = stored ?? false;

  Future<void> set(bool value) async {
    final uid = ref.read(accountUidProvider) ?? ref.read(userProvider).uid;
    final week = ref.read(currentWeekKeyProvider);
    final service = ref.read(leaderboardServiceProvider);
    final linked = ref.read(accountUidProvider) == uid;
    final request = (_requests[uid] ?? 0) + 1;
    _requests[uid] = request;
    bool ownsRequest() => !_disposed && _requests[uid] == request;
    bool isCurrent() => ownsRequest() && ref.read(userProvider).uid == uid;
    state = value;
    await _store.setBool('leaderboard.consent.$uid', value);
    if (isCurrent()) await _store.setBool(StoreKeys.boardOptIn, value);
    if (!ownsRequest()) return;
    if (!value && uid.isNotEmpty && linked) {
      try {
        await ref.read(boardPublishQueueProvider).run(() {
          if (!ownsRequest()) return Future<void>.value();
          if (ref.read(accountUidProvider) != uid) {
            throw StateError('Account changed before sharing was withdrawn');
          }
          return service.withdraw(week, uid);
        });
      } catch (_) {
        if (ownsRequest()) {
          await _store.setBool('leaderboard.consent.$uid', true);
          if (isCurrent()) {
            state = true;
            await _store.setBool(StoreKeys.boardOptIn, true);
          }
        }
        rethrow;
      }
    }
  }
}

final boardOptInProvider = NotifierProvider<BoardOptInNotifier, bool>(
  BoardOptInNotifier.new,
);

/// This week's board key, refreshed with the calendar on foreground return.
final currentWeekKeyProvider = Provider<String>(
  (ref) => weekKey(ref.watch(focusCalendarDateProvider)),
);

class BoardPublishQueue {
  Future<void> _pending = Future.value();
  Future<void> run(Future<void> Function() action) {
    final next = _pending.catchError((Object _) {}).then((_) => action());
    _pending = next;
    return next;
  }
}

final boardPublishQueueProvider = Provider((ref) => BoardPublishQueue());

/// This week's rows, best first.
final weekBoardProvider = StreamProvider<List<BoardRow>>((ref) {
  final uid = ref.watch(accountUidProvider);
  final service = ref.watch(leaderboardServiceProvider);
  if (!service.available || uid == null) {
    ref.state = const AsyncData([]);
    return Stream.value(const <BoardRow>[]);
  }
  // Clear a previous account's rows while its replacement is connecting.
  // Riverpod retains previous data for loading, so replace the value first.
  ref.state = const AsyncData([]);
  ref.state = const AsyncLoading();
  final week = ref.watch(currentWeekKeyProvider);
  final controller = StreamController<List<BoardRow>>();
  StreamSubscription<List<BoardRow>>? subscription;
  Timer? retry;
  var disposed = false;
  var failures = 0;
  late void Function() connect;
  void reconnect(Object error, StackTrace stack) {
    if (disposed) return;
    controller.addError(error, stack);
    retry?.cancel();
    final seconds = failures++ == 0
        ? 2
        : failures < 4
        ? 5
        : 15;
    retry = Timer(Duration(seconds: seconds), connect);
  }

  connect = () {
    if (disposed) return;
    try {
      subscription = service
          .watch(week)
          .listen(
            (rows) {
              if (disposed) return;
              failures = 0;
              controller.add(rows);
            },
            onError: reconnect,
            cancelOnError: true,
          );
    } catch (error, stack) {
      reconnect(error, stack);
    }
  };

  ref.onDispose(() {
    disposed = true;
    retry?.cancel();
    unawaited(subscription?.cancel());
    unawaited(controller.close());
  });
  connect();
  return controller.stream;
});

/// Keeps this device's row in step with the week it has actually studied.
///
/// Publishing is not a one-off: the row is rewritten as sessions land, and
/// withdrawn the moment the switch goes off, so leaving the board is
/// immediate rather than at the end of the week.
final leaderboardPublisherProvider = Provider<Future<void> Function()>((ref) {
  Timer? retry;
  var disposed = false;
  var generation = 0;
  ref.onDispose(() {
    disposed = true;
    retry?.cancel();
  });

  Future<void> publish() async {
    if (disposed || ref.read(accountMutationProvider)) return;
    final service = ref.read(leaderboardServiceProvider);
    final uid = ref.read(accountUidProvider);
    if (!service.available || uid == null) return;
    if (!ref.read(boardOptInProvider)) return;

    // Bounded as the rules bound them: a row over either limit is refused
    // whole, and would be retried every thirty seconds for good.
    final minutes = (ref.read(leaderboardWeekHoursProvider) * 60).round().clamp(
      0,
      10080,
    );
    // A row reading 0m is not a standing; it is an absence with a name on it.
    if (minutes <= 0 && service is! FirebaseLeaderboardService) return;

    final name = cappedDisplayName(ref.read(userProvider).displayName);
    final week = ref.read(currentWeekKeyProvider);
    final level = ref.read(statsProvider).level;
    final user = ref.read(userProvider);
    await ref.read(boardPublishQueueProvider).run(() async {
      if (disposed ||
          ref.read(accountUidProvider) != uid ||
          !ref.read(boardOptInProvider) ||
          ref.read(currentWeekKeyProvider) != week ||
          ref.read(accountMutationProvider)) {
        return;
      }
      await service.publish(
        week: week,
        uid: uid,
        name: name.isEmpty ? 'A student' : name,
        minutes: minutes,
        level: level,
        avatarPhoto: user.avatarPhoto,
        // The mark and colour chosen in the profile, checked the same way
        // a reader checks them, so a row is never refused for its avatar.
        avatarIcon: BoardRow.validIcon(user.avatarIcon),
        avatarColor: BoardRow.validColor(user.avatarColor),
      );
    });
  }

  void schedule() {
    if (disposed) return;
    final request = ++generation;
    retry?.cancel();
    final uid = ref.read(accountUidProvider);
    unawaited(
      Future<void>.microtask(() {
        if (disposed || request != generation) return Future<void>.value();
        return publish();
      }).catchError((Object _) {
        if (disposed ||
            request != generation ||
            uid == null ||
            ref.read(accountUidProvider) != uid ||
            !ref.read(boardOptInProvider) ||
            ref.read(accountMutationProvider)) {
          return;
        }
        retry = Timer(const Duration(seconds: 30), schedule);
      }),
    );
  }

  ref.listen(sessionsProvider, (previous, next) => schedule());
  ref.listen(leaderboardWeekHoursProvider, (previous, next) => schedule());
  ref.listen(
    statsProvider.select((stats) => stats.level),
    (_, _) => schedule(),
  );
  ref.listen(userProvider, (_, _) => schedule());
  ref.listen(boardOptInProvider, (previous, next) {
    schedule();
  });
  ref.listen(currentWeekKeyProvider, (_, _) => schedule());
  ref.listen(accountUidProvider, (_, _) => schedule());
  schedule();
  return publish;
});

// -- Notifications -----------------------------------------------------------

class NotificationsNotifier extends Notifier<NotificationPrefs> {
  @override
  NotificationPrefs build() => SeedData.notifications;

  LocalStore get _store => ref.read(localStoreProvider);

  void hydrate(Map<String, dynamic>? stored) {
    if (stored != null) state = NotificationPrefs.fromJson(stored);
  }

  Future<void> _persist() =>
      _store.setMap(StoreKeys.notifications, state.toJson());

  Future<void> update(NotificationPrefs next) async {
    state = next;
    await _persist();
  }
}

final notificationsProvider =
    NotifierProvider<NotificationsNotifier, NotificationPrefs>(
      NotificationsNotifier.new,
    );
