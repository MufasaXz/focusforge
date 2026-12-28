import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusforge/core/utils/format.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/models/social.dart';
import 'package:focusforge/core/models/user.dart';
import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/providers/goal_planner_providers.dart';
import 'package:focusforge/core/providers/study_providers.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/social_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/services/leaderboard_service.dart';
import 'package:focusforge/features/settings/leaderboard_screen.dart';
import 'package:focusforge/shared/widgets/glass_surface.dart';

import 'dart:math' as math;

class _Board implements LeaderboardService {
  final publishedLevels = <int>[];
  final publishedNames = <String>[];
  final publishedMinutes = <int>[];
  final publishedIcons = <String?>[];
  final publishedColors = <int?>[];
  final withdrawn = <String>[];
  @override
  bool get available => true;
  @override
  String? get uid => 'me';
  @override
  Stream<List<BoardRow>> watch(String week, {int limit = 100}) =>
      Stream.value(const []);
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
    publishedLevels.add(level);
    publishedNames.add(name);
    publishedMinutes.add(minutes);
    publishedIcons.add(avatarIcon);
    publishedColors.add(avatarColor);
  }

  @override
  Future<void> withdraw(String week, String uid) async {
    withdrawn.add(uid);
  }

  @override
  void dispose() {}
}

class _PendingWithdrawalBoard extends _Board {
  final began = Completer<void>();
  final result = Completer<void>();

  @override
  Future<void> withdraw(String week, String uid) {
    withdrawn.add(uid);
    began.complete();
    return result.future;
  }
}

class _RetryBoard extends _Board {
  var attempts = 0;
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
    attempts++;
    if (attempts <= 2) throw StateError('Offline');
    publishedLevels.add(level);
  }
}

class _RecoveringReadBoard extends _Board {
  int subscriptions = 0;
  @override
  Stream<List<BoardRow>> watch(String week, {int limit = 100}) async* {
    subscriptions++;
    if (subscriptions == 1) throw StateError('Credential not ready');
    yield const [BoardRow(uid: 'fresh', name: 'New student', minutes: 150)];
  }
}

class _LiveBoard extends _Board {
  String latestName = 'Saved student';
  bool emitOnConnect = true;
  int cancelled = 0;
  final streams = <StreamController<List<BoardRow>>>[];

  @override
  Stream<List<BoardRow>> watch(String week, {int limit = 100}) {
    final stream = StreamController<List<BoardRow>>(
      onCancel: () {
        cancelled++;
      },
    );
    streams.add(stream);
    if (emitOnConnect) {
      stream.add([BoardRow(uid: 'fresh', name: latestName, minutes: 150)]);
    }
    return stream.stream;
  }

  @override
  void dispose() {
    for (final stream in streams) {
      unawaited(stream.close());
    }
  }
}

void main() {
  testWidgets(
    'replacement account clears successful old rows before its read completes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final board = _LiveBoard();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(board),
        ],
      );
      container
          .read(userProvider.notifier)
          .hydrate(const UserProfile(uid: 'alice', isAnonymous: false));
      final sub = container.listen(weekBoardProvider, (_, _) {});
      await tester.pump();
      expect(container.read(leaderboardProvider).single.name, 'Saved student');
      board.emitOnConnect = false;
      container
          .read(userProvider.notifier)
          .hydrate(const UserProfile(uid: 'bob', isAnonymous: false));
      expect(container.read(weekBoardProvider).isLoading, isTrue);
      expect(container.read(leaderboardProvider), isEmpty);
      board.streams.last.addError(StateError('Still connecting'));
      await tester.pump();
      expect(container.read(leaderboardProvider), isEmpty);
      sub.close();
      container.dispose();
      board.dispose();
      await tester.pump(const Duration(milliseconds: 1));
    },
  );
  testWidgets('opening and resuming the board refreshes cached standings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final board = _LiveBoard();
    addTearDown(board.dispose);
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(board),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(userProvider.notifier)
        .hydrate(const UserProfile(uid: 'me', isAnonymous: false));
    final sub = container.listen(weekBoardProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.pump();
    expect(container.read(leaderboardProvider).single.name, 'Saved student');
    board.latestName = 'New student';
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const LeaderboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New student'), findsOneWidget);
    board.latestName = 'Latest student';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Latest student'), findsOneWidget);
    expect(board.cancelled, greaterThanOrEqualTo(2));
    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    board.latestName = 'Pulled student';
    final pending = refresh.onRefresh();
    await tester.pumpAndSettle();
    await pending;
    expect(find.text('Pulled student'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('changing accounts cancels a pending board retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final board = _RecoveringReadBoard();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(board),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(userProvider.notifier)
        .hydrate(const UserProfile(uid: 'alice', isAnonymous: false));
    final sub = container.listen(weekBoardProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.pump();
    expect(container.read(weekBoardProvider).hasError, isTrue);
    container
        .read(userProvider.notifier)
        .hydrate(const UserProfile(uid: 'bob', isAnonymous: false));
    container.read(weekBoardProvider);
    await tester.pump();
    await tester.pump();
    expect(container.read(leaderboardProvider).single.name, 'New student');
    await tester.pump(const Duration(seconds: 4));
    expect(board.subscriptions, 2);
    container.read(userProvider.notifier).hydrate(const UserProfile());
    container.read(weekBoardProvider);
    await tester.pump();
    expect(container.read(leaderboardProvider), isEmpty);
    sub.close();
    container.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });
  testWidgets('a failed board reconnects without reopening the app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final service = _RecoveringReadBoard();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        accountUidProvider.overrideWithValue('me'),
        leaderboardServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(weekBoardProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.pump();
    expect(container.read(weekBoardProvider).hasError, isTrue);
    await tester.pump(const Duration(seconds: 3));
    expect(container.read(leaderboardProvider).single.name, 'New student');
    expect(service.subscriptions, 2);
  });
  testWidgets(
    'sharing card disappears after opt-in and member menus are absent',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          accountUidProvider.overrideWithValue('me'),
          leaderboardServiceProvider.overrideWithValue(_Board()),
          leaderboardProvider.overrideWithValue(const [
            LeaderboardEntry(
              uid: 'other',
              name: 'Riley',
              hours: 2,
              isMe: false,
              level: 3,
            ),
          ]),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(userProvider.notifier)
          .hydrate(const UserProfile(uid: 'me', isAnonymous: false));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LeaderboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Share my weekly score'), findsOneWidget);
      await container.read(boardOptInProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Share my weekly score'), findsNothing);
      await tester.tap(find.byTooltip('Sharing options'));
      await tester.pumpAndSettle();
      expect(find.text('Turn off sharing'), findsOneWidget);
      expect(find.textContaining('Hide member'), findsNothing);
      expect(find.textContaining('Report member'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'pending board progress retries without another edit and stops after opt-out',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      await store.clearAll();
      final board = _RetryBoard();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(board),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(userProvider.notifier)
          .save(const UserProfile(uid: 'me', isAnonymous: false));
      container.read(sessionsProvider.notifier).hydrate([
        FocusSession(
          id: 'saved',
          ownerUid: 'me',
          subjectId: '',
          startedAt: DateTime.now(),
          minutes: 300,
        ).toJson(),
      ]);
      await container.read(boardOptInProvider.notifier).set(true);
      container.read(leaderboardPublisherProvider);
      await tester.pump();
      expect(board.attempts, 1);
      await tester.pump(const Duration(seconds: 30));
      expect(board.attempts, 2);
      await tester.pump(const Duration(seconds: 30));
      expect(board.publishedLevels, [1]);
      await tester.pump(const Duration(seconds: 30));
      expect(board.attempts, 3);
      await container.read(boardOptInProvider.notifier).set(false);
      await tester.pump(const Duration(seconds: 60));
      expect(board.attempts, 3);
    },
  );
  test(
    'a failed previous-account opt-out never enables the next account',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      await store.clearAll();
      final board = _PendingWithdrawalBoard();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(board),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(userProvider.notifier)
          .save(const UserProfile(uid: 'alice', isAnonymous: false));
      await container.read(boardOptInProvider.notifier).set(true);
      final pending = container.read(boardOptInProvider.notifier).set(false);
      final failure = expectLater(pending, throwsStateError);
      await board.began.future;
      await container
          .read(userProvider.notifier)
          .save(const UserProfile(uid: 'bob', isAnonymous: false));
      expect(container.read(boardOptInProvider), isFalse);
      board.result.completeError(StateError('Credential changed'));
      await failure;
      expect(container.read(boardOptInProvider), isFalse);
      expect(store.getBool(StoreKeys.boardOptIn), isFalse);
      expect(store.getBool('leaderboard.consent.bob'), isNot(isTrue));
      expect(store.getBool('leaderboard.consent.alice'), isTrue);
    },
  );
  test('signout retains a shared row and same-account login republishes existing time', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    await store.clearAll();
    final board = _Board();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(board),
      ],
    );
    addTearDown(container.dispose);
    const me = UserProfile(uid: 'me', isAnonymous: false, displayName: 'Alex');
    await container.read(userProvider.notifier).save(me);
    container.read(sessionsProvider.notifier).hydrate([
      FocusSession(
        id: 's',
        subjectId: 'math',
        ownerUid: 'me',
        startedAt: DateTime.now(),
        minutes: 300,
      ).toJson(),
    ]);
    container.read(leaderboardPublisherProvider);
    await container.read(boardOptInProvider.notifier).set(true);
    await container.pump();
    final count = board.publishedLevels.length;
    expect(count, greaterThan(0));
    await container
        .read(userProvider.notifier)
        .save(me.copyWith(isAnonymous: true));
    await container.pump();
    expect(board.withdrawn, isEmpty);
    await container.read(userProvider.notifier).save(me);
    await container.pump();
    await container.read(boardPublishQueueProvider).run(() async {});
    expect(board.publishedLevels.length, greaterThan(count));
    await container.read(boardOptInProvider.notifier).set(false);
    expect(board.withdrawn, ['me']);
  });
  testWidgets('a failed board offers retry instead of claiming nobody joined', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        accountUidProvider.overrideWithValue('me'),
        leaderboardServiceProvider.overrideWithValue(_Board()),
        weekBoardProvider.overrideWith(
          (ref) => Stream.error(StateError('offline')),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(userProvider.notifier)
        .hydrate(const UserProfile(uid: 'me', isAnonymous: false));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const LeaderboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load this week’s standings.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('Nobody'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('board preserves a shared level and keeps legacy levels unknown', () {
    final current = BoardRow.fromJson('alex', {
      'name': 'Alex',
      'minutes': 60,
      'level': 7,
    });
    expect(current!.toJson()['level'], 7);
    final legacy = BoardRow.fromJson('old', {
      'name': 'Older app',
      'minutes': 60,
    });
    expect(legacy!.toJson().containsKey('level'), isFalse);
    for (final invalid in [0, -1, 1.5, '7']) {
      final row = BoardRow.fromJson('bad', {
        'name': 'Alex',
        'minutes': 60,
        'level': invalid,
      });
      expect(row!.toJson().containsKey('level'), isFalse);
    }
  });

  test('a board row keeps a chosen avatar mark and colour, and only those', () {
    final row = BoardRow.fromJson('alex', {
      'name': 'Alex',
      'minutes': 60,
      'avatarIcon': 'chemistry',
      'avatarColor': 0xFF2196F3,
    })!;
    expect(row.avatarIcon, 'chemistry');
    expect(row.avatarColor, 0xFF2196F3);
    expect(row.toJson()['avatarIcon'], 'chemistry');
    expect(row.toJson()['avatarColor'], 0xFF2196F3);

    // An older row shares neither.
    final legacy = BoardRow.fromJson('old', {'name': 'Old', 'minutes': 60})!;
    expect(legacy.avatarIcon, isNull);
    expect(legacy.avatarColor, isNull);

    // Another phone wrote the row: an unknown glyph or a value that is not
    // a colour is dropped, and a see-through colour is made solid.
    for (final icon in ['not_an_icon', '', 7, null]) {
      expect(BoardRow.validIcon(icon), isNull, reason: '$icon');
    }
    for (final color in [-1, 0x100000000, 1.5, '0xFF000000', null]) {
      expect(BoardRow.validColor(color), isNull, reason: '$color');
    }
    expect(BoardRow.validColor(0x002196F3), 0xFF2196F3);
  });

  test('changing the avatar mark or colour republishes the row with it', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final service = _Board();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(service),
        accountUidProvider.overrideWithValue('me'),
      ],
    );
    addTearDown(container.dispose);
    container.read(sessionsProvider.notifier).hydrate([
      FocusSession(
        id: 'week-session',
        subjectId: 'math',
        startedAt: DateTime.now(),
        minutes: 60,
      ).toJson(),
    ]);
    container.read(leaderboardPublisherProvider);
    await container.read(boardOptInProvider.notifier).set(true);
    await container.pump();
    // Nothing chosen yet: initials on the board's own colour.
    expect(service.publishedIcons.last, isNull);
    expect(service.publishedColors.last, isNull);

    await container
        .read(userProvider.notifier)
        .setAvatar(icon: 'chemistry', color: 0xFF2196F3);
    await container.pump();
    expect(service.publishedIcons.last, 'chemistry');
    expect(service.publishedColors.last, 0xFF2196F3);

    await container.read(userProvider.notifier).setAvatarColor(0xFFE53935);
    await container.pump();
    expect(service.publishedIcons.last, 'chemistry');
    expect(service.publishedColors.last, 0xFFE53935);

    // Back to initials: the mark goes, the colour stays.
    await container.read(userProvider.notifier).setAvatar(color: 0xFFE53935);
    await container.pump();
    expect(service.publishedIcons.last, isNull);
    expect(service.publishedColors.last, 0xFFE53935);
  });

  testWidgets('the board draws each person’s chosen mark on their colour', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(_Board()),
        accountUidProvider.overrideWithValue('me'),
        weekBoardProvider.overrideWith(
          (ref) => Stream.value(const [
            BoardRow(
              uid: 'sam',
              name: 'Sam Lee',
              minutes: 300,
              avatarIcon: 'chemistry',
              avatarColor: 0xFF2196F3,
            ),
            BoardRow(uid: 'kim', name: 'Kim Park', minutes: 240),
            BoardRow(
              uid: 'me',
              name: 'Alex Morgan',
              minutes: 180,
              avatarColor: 0xFFFFEB3B,
            ),
            BoardRow(
              uid: 'ravi',
              name: 'Ravi Rao',
              minutes: 120,
              avatarIcon: 'math',
              avatarColor: 0xFF4CAF50,
            ),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(userProvider.notifier)
        .hydrate(
          const UserProfile(
            uid: 'me',
            displayName: 'Alex Morgan',
            isAnonymous: false,
          ),
        );
    await container.read(boardOptInProvider.notifier).set(true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const LeaderboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    CircleAvatar avatarWith(Finder mark) => tester.widget<CircleAvatar>(
      find.ancestor(of: mark, matching: find.byType(CircleAvatar)).first,
    );
    // On the podium: a chosen mark on its colour, in ink that reads on it.
    final sam = avatarWith(find.byIcon(Icons.science_rounded).first);
    expect(sam.backgroundColor, const Color(0xFF2196F3));
    expect(find.text('SL'), findsNothing);
    // A light colour with initials gets dark ink.
    final me = avatarWith(find.text('AM').first);
    expect(me.backgroundColor, const Color(0xFFFFEB3B));
    expect(me.foregroundColor, Colors.black87);
    // No choice made: initials on the board's own surface, as before.
    final kim = avatarWith(find.text('KP').first);
    expect(
      kim.backgroundColor,
      AppTheme.light().colorScheme.surfaceContainerHighest,
    );
    // Below the podium, in the list.
    final ravi = avatarWith(find.byIcon(Icons.square_foot_rounded).first);
    expect(ravi.backgroundColor, const Color(0xFF4CAF50));
    expect(tester.takeException(), isNull);
  });

  test('publisher shares the real level, updates on level-up, and respects opt-out', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final service = _Board();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(service),
        accountUidProvider.overrideWithValue('me'),
      ],
    );
    addTearDown(container.dispose);
    container.read(sessionsProvider.notifier).hydrate([
      FocusSession(
        id: 'week-session',
        subjectId: 'math',
        startedAt: DateTime.now(),
        minutes: 60,
      ).toJson(),
    ]);
    container
        .read(statsProvider.notifier)
        .hydrate(
          GamificationStats(
            level: 7,
            xp: const GamificationStats(level: 7).xpForNext - 10,
          ),
        );
    container.read(leaderboardPublisherProvider);
    await container.pump();
    expect(service.publishedLevels, isEmpty);
    await container.read(boardOptInProvider.notifier).set(true);
    await container.pump();
    expect(service.publishedLevels.last, 7);
    await container.read(statsProvider.notifier).award(10);
    await container.pump();
    expect(service.publishedLevels.last, 8);
    await container.read(boardOptInProvider.notifier).set(false);
    final count = service.publishedLevels.length;
    await container.read(statsProvider.notifier).award(100);
    await container.pump();
    expect(service.publishedLevels.length, count);
  });

  test('publisher keeps a long provider name and a long week within the rules', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final service = _Board();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        leaderboardServiceProvider.overrideWithValue(service),
        accountUidProvider.overrideWithValue('me'),
      ],
    );
    addTearDown(container.dispose);
    // A name filled in from a Google account or an email address never
    // passed through the 60-character field; the emoji straddles the limit.
    final long = '${'N' * 59}\u{1F600} and the rest of a very long name';
    container
        .read(userProvider.notifier)
        .hydrate(UserProfile(uid: 'me', displayName: long, isAnonymous: false));
    final monday = DateTime.now().subtract(
      Duration(days: DateTime.now().weekday - 1),
    );
    container.read(sessionsProvider.notifier).hydrate([
      // More than a week of minutes in one week, as overlapping rows can be.
      for (var i = 0; i < 8; i++)
        FocusSession(
          id: 'long-$i',
          subjectId: 'math',
          startedAt: DateTime(monday.year, monday.month, monday.day, 0, i),
          minutes: 1440,
        ).toJson(),
    ]);
    container.read(leaderboardPublisherProvider);
    await container.read(boardOptInProvider.notifier).set(true);
    await container.pump();

    expect(service.publishedNames, isNotEmpty);
    expect(service.publishedNames.last, 'N' * 59);
    expect(service.publishedNames.last.length, lessThanOrEqualTo(60));
    expect(service.publishedMinutes.last, lessThanOrEqualTo(10080));
  });

  test('a shared name is cut between characters and a short one is kept', () {
    expect(cappedDisplayName('  Asha  '), 'Asha');
    expect(cappedDisplayName('a' * 60), 'a' * 60);
    expect(cappedDisplayName('a' * 61), 'a' * 60);
    expect(cappedDisplayName('${'a' * 58} \u{1F600}x'), 'a' * 58);
  });

  test('board entries carry the shared level into the screen model', () async {
    final container = ProviderContainer(
      overrides: [
        accountUidProvider.overrideWithValue('me'),
        weekBoardProvider.overrideWith(
          (ref) => Stream.value(const [
            BoardRow(uid: 'me', name: 'Alex', minutes: 60, level: 7),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(weekBoardProvider.future);
    final entry = container.read(leaderboardProvider).single;
    expect(entry.level, 7);
    expect(entry.isMe, isTrue);
  });

  // A large display size makes the phone narrow, not the text large.
  for (final (width, scale, beside, pictured) in [
    (412.0, 1.0, true, true),
    (349.0, .9, true, true),
    (320.0, .86, true, true),
    (349.0, 1.25, false, true),
    (349.0, 1.6, false, false),
  ]) {
    testWidgets('a row at ${width}dp and ${scale}x keeps what fits', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(_Board()),
          leaderboardProvider.overrideWithValue(const [
            LeaderboardEntry(uid: 'a', name: 'Ann', hours: 40, level: 9),
            LeaderboardEntry(uid: 'b', name: 'Ben', hours: 30, level: 9),
            LeaderboardEntry(uid: 'c', name: 'Cy', hours: 20, level: 9),
            LeaderboardEntry(uid: 'd', name: 'Dee', hours: 10.5, level: 9),
          ]),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(userProvider.notifier)
          .hydrate(
            const UserProfile(
              uid: 'me',
              displayName: 'Alex',
              isAnonymous: false,
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const LeaderboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text('Dee'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: row, matching: find.byType(CircleAvatar)),
        pictured ? findsOneWidget : findsNothing,
      );
      final hours = find.descendant(
        of: row,
        matching: find.text(formatHours(10.5)),
      );
      expect(hours, findsOneWidget);
      expect(tester.widget<ListTile>(row).trailing != null, beside);
      expect(
        tester.getTopLeft(hours).dx > tester.getTopRight(find.text('Dee')).dx,
        beside,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final dark in [false, true]) {
    testWidgets('weekly summary and standings fit 320dp at 2x, dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          leaderboardServiceProvider.overrideWithValue(_Board()),
          leaderboardWeekHoursProvider.overrideWithValue(2),
          previousWeekHoursProvider.overrideWithValue(4),
          weekSessionCountProvider.overrideWithValue(3),
          leaderboardProvider.overrideWithValue(const [
            LeaderboardEntry(
              uid: 'riley',
              name: 'Alexandria Morgan Rivera',
              hours: 6,
            ),
            LeaderboardEntry(name: 'Alex', hours: 2, level: 7, isMe: true),
          ]),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(userProvider.notifier)
          .hydrate(
            const UserProfile(
              uid: 'me',
              displayName: 'Alex',
              isAnonymous: false,
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: dark ? AppTheme.dark(amoled: true) : AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const LeaderboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('leaderboard-week')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('leaderboard-week')),
          matching: find.text('2h'),
        ),
        findsOneWidget,
      );
      expect(find.text('−2h'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == 'This week against last week' &&
              w.properties.value == '50 percent',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Alex'), 160);
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Level 7'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('Level unavailable'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(
              find.ancestor(
                of: find.text('Alex'),
                matching: find.byType(ListTile),
              ),
            )
            .tileColor,
        (dark ? AppTheme.dark(amoled: true) : AppTheme.light())
            .colorScheme
            .surfaceContainerLow,
      );
      final selfTile = tester.widget<ListTile>(
        find.ancestor(of: find.text('Alex'), matching: find.byType(ListTile)),
      );
      expect((selfTile.shape! as RoundedRectangleBorder).side.width, 1.5);
      final selfFinder = find.ancestor(
        of: find.text('Alex'),
        matching: find.byType(ListTile),
      );
      final cardFinder = find.ancestor(
        of: selfFinder,
        matching: find.byType(ContentCard),
      );
      final cardMaterial = tester.widget<Material>(
        find.descendant(of: cardFinder, matching: find.byType(Material)).first,
      );
      final cardRect = tester.getRect(cardFinder);
      final rowRect = tester.getRect(selfFinder).shift(-cardRect.topLeft);
      final clip = cardMaterial.shape!.getOuterPath(
        Offset.zero & cardRect.size,
      );
      final radius = (selfTile.shape! as RoundedRectangleBorder).borderRadius
          .resolve(TextDirection.ltr)
          .bottomRight
          .x;
      for (var step = 1; step < 10; step++) {
        final angle = math.pi / 2 * step / 10;
        final bottomRight = Offset(
          rowRect.right - radius + radius * math.cos(angle),
          rowRect.bottom - radius + radius * math.sin(angle),
        );
        final bottomLeft = Offset(
          rowRect.left + rowRect.right - bottomRight.dx,
          bottomRight.dy,
        );
        expect(
          clip.contains(bottomRight),
          isTrue,
          reason: 'bottom-right outline must stay inside the card clip',
        );
        expect(
          clip.contains(bottomLeft),
          isTrue,
          reason: 'bottom-left outline must stay inside the card clip',
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('a new week moves every weekly figure on together', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    await store.clearAll();
    final sunday = DateTime(2026, 10, 25);
    final calendar = _TurningCalendar(sunday);
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        focusCalendarDateProvider.overrideWith(() => calendar),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(userProvider.notifier)
        .save(const UserProfile(uid: 'me', isAnonymous: false));
    container.read(sessionsProvider.notifier).hydrate([
      FocusSession(
        id: 'sunday',
        ownerUid: 'me',
        subjectId: '',
        startedAt: DateTime(2026, 10, 25, 10),
        minutes: 60,
      ).toJson(),
    ]);
    List<num> figures() => [
      container.read(leaderboardWeekHoursProvider),
      container.read(previousWeekHoursProvider),
      container.read(weekSessionCountProvider),
    ];
    expect(figures(), [1, 0, 1]);
    calendar.turnTo(DateTime(2026, 10, 26));
    expect(figures(), [0, 1, 0]);
  });
}

/// A calendar the test turns over to the next day.
class _TurningCalendar extends FocusCalendarDateNotifier {
  _TurningCalendar(this.start);
  final DateTime start;
  @override
  DateTime build() => start;
  void turnTo(DateTime day) => state = day;
}
