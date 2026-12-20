import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/models/focus_goal.dart';
import 'package:focusforge/core/providers/goal_planner_providers.dart';
import 'package:focusforge/core/models/user.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/social_providers.dart';
import 'package:focusforge/core/providers/study_providers.dart';
import 'package:focusforge/core/services/leaderboard_service.dart';
import 'package:focusforge/core/services/local_store.dart';

class _RecordingLeaderboard implements LeaderboardService {
  final List<int> publishedMinutes = [];

  @override
  bool get available => true;

  @override
  String? get uid => 'user-1';

  @override
  Future<void> publish({
    required String week,
    required String uid,
    required String name,
    required int minutes,
    required int level,
    String? avatarPhoto,
    String? avatarIcon,
    int? avatarColor,
  }) async {
    publishedMinutes.add(minutes);
  }

  @override
  Stream<List<BoardRow>> watch(String week, {int limit = 100}) =>
      Stream.value(const []);

  @override
  Future<void> withdraw(String week, String uid) async {}

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStore store;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    store = await LocalStore.open();
  });

  setUp(() async {
    await store.clearAll();
  });

  test(
    '25% and 50% timer checkpoints credit subject and leaderboard without double counting on completion',
    () async {
      final board = _RecordingLeaderboard();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(board),
        ],
      );
      addTearDown(container.dispose);

      await container.read(userProvider.notifier).save(
        const UserProfile(
          uid: 'user-1',
          displayName: 'Alex',
          isAnonymous: false,
          onboardingComplete: true,
        ),
      );
      container.listen(leaderboardPublisherProvider, (_, _) {});
      await container.read(boardOptInProvider.notifier).set(true);
      await container.read(subjectsProvider.notifier).add(
        const Subject(
          id: 'math',
          name: 'Mathematics',
          icon: Icons.calculate_rounded,
          color: Colors.blue,
        ),
      );

      // Start a 25-minute block (25%=6m, 50%=12m, total=25m).
      final timer = container.read(timerProvider.notifier);
      timer.setSubject('math');

      // Advance wall clock past 25% (e.g. 7 minutes elapsed on 25m block).
      final started = DateTime.now().subtract(const Duration(minutes: 7));
      final targetAt25 = started.add(const Duration(minutes: 25));
      timer.hydrate({
        'presetIndex': 0,
        'presetKey': container.read(presetsProvider)[0].key,
        'subjectId': 'math',
        'phase': 'focus',
        'running': true,
        'targetEnd': targetAt25.millisecondsSinceEpoch,
        'segmentStartedAt': started.millisecondsSinceEpoch,
        'segmentOwnerUid': 'user-1',
        'segmentId': 's-${started.microsecondsSinceEpoch}',
      });
      await container.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await container.read(boardPublishQueueProvider).run(() async {});

      expect(container.read(timerProvider).checkpointPercent, 25);
      expect(container.read(timerProvider).creditedMinutes, 6);
      expect(
        container.read(subjectsProvider).single.minutesToday,
        6,
        reason: '25% slice immediately credits tagged subject',
      );
      expect(container.read(leaderboardWeekHoursProvider), closeTo(6 / 60, 0.001));
      expect(container.read(weekSessionCountProvider), 0);
      expect(container.read(statsProvider).totalSessions, 0);
      expect(board.publishedMinutes, contains(6));

      // Advance past 50% (13 minutes elapsed).
      final started50 = DateTime.now().subtract(const Duration(minutes: 13));
      final targetAt50 = started50.add(const Duration(minutes: 25));
      container.read(timerProvider.notifier).hydrate({
        'presetIndex': 0,
        'presetKey': container.read(presetsProvider)[0].key,
        'subjectId': 'math',
        'phase': 'focus',
        'running': true,
        'targetEnd': targetAt50.millisecondsSinceEpoch,
        'segmentStartedAt': started50.millisecondsSinceEpoch,
        'segmentOwnerUid': 'user-1',
        'segmentId': 's-${started.microsecondsSinceEpoch}',
        'checkpointPercent': 25,
        'creditedMinutes': 6,
      });
      await container.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await container.read(boardPublishQueueProvider).run(() async {});

      expect(container.read(timerProvider).checkpointPercent, 50);
      expect(container.read(timerProvider).creditedMinutes, 12);
      expect(container.read(subjectsProvider).single.minutesToday, 12);
      expect(
        container.read(leaderboardWeekHoursProvider),
        closeTo(12 / 60, 0.001),
      );
      expect(board.publishedMinutes, contains(12));

      // Live today seconds should equal elapsed (~13m = 780s), NOT 12m + 13m.
      final live = container.read(liveFocusSecondsTodayProvider);
      expect(live, inInclusiveRange(12 * 60, 14 * 60));

      await container.read(focusGoalPlannerProvider.notifier).save(
        FocusGoalPlan(
          scope: FocusGoalScope.day,
          date: DateTime.now(),
          totalMinutes: 20,
          subjectMinutes: const {},
        ),
      );
      expect(container.read(activeFocusGoalSecondsProvider), live);
      expect(container.read(todaySubjectMinutesProvider)['math'], live ~/ 60);

      // Finish the block while away.
      final finishedStart = DateTime.now().subtract(const Duration(minutes: 26));
      final finishedEnd = finishedStart.add(const Duration(minutes: 25));
      container.read(timerProvider.notifier).hydrate({
        'presetIndex': 0,
        'presetKey': container.read(presetsProvider)[0].key,
        'subjectId': 'math',
        'phase': 'focus',
        'running': true,
        'targetEnd': finishedEnd.millisecondsSinceEpoch,
        'segmentStartedAt': finishedStart.millisecondsSinceEpoch,
        'segmentOwnerUid': 'user-1',
        'segmentId': 's-${started.microsecondsSinceEpoch}',
        'checkpointPercent': 50,
        'creditedMinutes': 12,
      });
      await container.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await container.read(boardPublishQueueProvider).run(() async {});

      expect(
        container.read(subjectsProvider).single.minutesToday,
        25,
        reason: 'completion logs only remaining 13m so total is exact 25m',
      );
      expect(
        container.read(leaderboardWeekHoursProvider),
        closeTo(25 / 60, 0.001),
      );
      expect(container.read(weekSessionCountProvider), 1);
      expect(container.read(statsProvider).totalSessions, 1);
      expect(container.read(statsProvider).level, 2);
      expect(container.read(statsProvider).xp, 0);
      expect(board.publishedMinutes.last, 25);
    },
  );

  test(
    'resetting after 50% checkpoint retains partial subject and leaderboard credit',
    () async {
      final board = _RecordingLeaderboard();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(board),
        ],
      );
      addTearDown(container.dispose);

      await container.read(userProvider.notifier).save(
        const UserProfile(
          uid: 'user-1',
          displayName: 'Alex',
          isAnonymous: false,
          onboardingComplete: true,
        ),
      );
      container.listen(leaderboardPublisherProvider, (_, _) {});
      await container.read(boardOptInProvider.notifier).set(true);
      await container.read(subjectsProvider.notifier).add(
        const Subject(
          id: 'math',
          name: 'Mathematics',
          icon: Icons.calculate_rounded,
          color: Colors.blue,
        ),
      );

      final timer = container.read(timerProvider.notifier);
      timer.setSubject('math');

      final started = DateTime.now().subtract(const Duration(minutes: 13));
      final target = started.add(const Duration(minutes: 25));
      timer.hydrate({
        'presetIndex': 0,
        'presetKey': container.read(presetsProvider)[0].key,
        'subjectId': 'math',
        'phase': 'focus',
        'running': true,
        'targetEnd': target.millisecondsSinceEpoch,
        'segmentStartedAt': started.millisecondsSinceEpoch,
        'segmentOwnerUid': 'user-1',
        'segmentId': 's-${started.microsecondsSinceEpoch}',
      });
      await container.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await container.read(boardPublishQueueProvider).run(() async {});

      expect(container.read(timerProvider).checkpointPercent, 50);
      expect(container.read(subjectsProvider).single.minutesToday, 12);

      timer.reset();
      await container.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await container.read(boardPublishQueueProvider).run(() async {});

      expect(container.read(timerProvider).checkpointPercent, 0);
      expect(container.read(timerProvider).creditedMinutes, 0);
      expect(container.read(subjectsProvider).single.minutesToday, 12);
      expect(
        container.read(leaderboardWeekHoursProvider),
        closeTo(12 / 60, 0.001),
      );
      expect(container.read(weekSessionCountProvider), 0);
      expect(container.read(statsProvider).totalSessions, 0);
      expect(board.publishedMinutes.last, 12);
    },
  );
}
