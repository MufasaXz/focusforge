import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/core/models/icon_registry.dart';
import 'package:focusforge/core/models/study_avatar.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/social_providers.dart';
import 'package:focusforge/core/services/community_board_roster.dart';
import 'package:focusforge/core/services/leaderboard_service.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/services/profile_photo.dart';

class _EmptyLiveBoard implements LeaderboardService {
  @override
  bool get available => true;
  @override
  String? get uid => 'me';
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
  }) async {}
  @override
  Stream<List<BoardRow>> watch(String week, {int limit = 100}) =>
      Stream.value(const [
        BoardRow(uid: 'me', name: 'Sudeep', minutes: 310, level: 5),
      ]);
  @override
  Future<void> withdraw(String week, String uid) async {}
  @override
  void dispose() {}
}

/// Generated rows of week [w] after 2026-12-07, [day] days and [hour] in.
List<BoardRow> _at(int w, int day, int hour, [int minute = 0]) {
  final monday = DateTime(2026, 12, 7 + 7 * w);
  return CommunityBoardRoster.rowsForWeek(
    weekKey(monday),
    DateTime(monday.year, monday.month, monday.day + day, hour, minute),
  );
}

void main() {
  test('every profile can be drawn: valid photo, mark or colour', () {
    final seen = <String, BoardRow>{};
    for (var w = 0; w < 20; w++) {
      for (final row in _at(w, 6, 23, 59)) {
        seen[row.uid] = row;
      }
    }
    expect(seen.length, 40);
    expect(seen.values.map((r) => r.name).toSet().length, 40);
    for (final row in seen.values) {
      expect(row.level, inInclusiveRange(10, 60), reason: row.name);
      if (row.avatarPhoto != null) {
        expect(ProfilePhoto.valid(row.avatarPhoto), isNotNull, reason: row.uid);
      } else if (row.avatarIcon != null) {
        final portrait = StudyAvatar.fromId(row.avatarIcon);
        expect(
          portrait?.unlockedAt(row.level!) ??
              AppIcons.names.contains(row.avatarIcon),
          isTrue,
          reason: '${row.name}: ${row.avatarIcon}',
        );
      } else {
        expect(row.avatarColor, isNotNull);
      }
    }
  });

  test('a week opens with three or four and fills up over the days', () {
    final sizes = <int>{};
    for (var w = 0; w < 30; w++) {
      expect(_at(w, 0, 2).length, 3, reason: 'week $w, early Monday');
      expect(_at(w, 0, 7).length, inInclusiveRange(3, 5));
      expect(_at(w, 0, 23).length, inInclusiveRange(6, 12));
      final byNight = [for (var d = 0; d < 7; d++) _at(w, d, 23, 59).length];
      for (var d = 1; d < 6; d++) {
        expect(byNight[d], greaterThan(byNight[d - 1]), reason: 'week $w');
      }
      expect(byNight.last, inInclusiveRange(18, 30));
      sizes.add(byNight.last);
    }
    expect(sizes.where((s) => s >= 23), isNotEmpty);
    expect(sizes.length, greaterThan(5), reason: 'weeks differ in size');
  });

  test('time only grows, in blocks, and never past what a person can do', () {
    for (var w = 0; w < 6; w++) {
      var before = <String, int>{};
      for (var hour = 0; hour < 7 * 24; hour++) {
        final now = {
          for (final row in _at(w, hour ~/ 24, hour % 24)) row.uid: row.minutes,
        };
        for (final MapEntry(key: id, value: minutes) in before.entries) {
          expect(now[id], isNotNull, reason: '$id left the board');
          final gained = now[id]! - minutes;
          expect(gained, inInclusiveRange(0, 120), reason: '$id at $hour h');
        }
        before = now;
      }
      for (final minutes in before.values) {
        expect(
          minutes,
          inInclusiveRange(1, CommunityBoardRoster.maxWeeklyMinutes),
        );
      }
    }
  });

  test('nobody owns the top or the bottom', () {
    final first = <String, int>{};
    final last = <String, int>{};
    final both = <String, Set<bool>>{};
    var leadChanges = 0;
    var hugeWeeks = 0;
    for (var w = 0; w < 40; w++) {
      final rows = _at(w, 6, 23, 59);
      first.update(rows.first.uid, (n) => n + 1, ifAbsent: () => 1);
      last.update(rows.last.uid, (n) => n + 1, ifAbsent: () => 1);
      for (final (i, row) in rows.indexed) {
        (both[row.uid] ??= {}).add(i < rows.length / 2);
      }
      if (_at(w, 1, 22).first.uid != rows.first.uid) leadChanges++;
      if (rows.first.minutes >= 40 * 60) hugeWeeks++;
    }
    expect(first.length, greaterThanOrEqualTo(15));
    expect(first.values.every((n) => n <= 6), isTrue, reason: '$first');
    expect(last.length, greaterThanOrEqualTo(15));
    expect(both.values.where((halves) => halves.length == 2).length, 40);
    expect(leadChanges, greaterThan(12), reason: 'leads change mid-week');
    expect(hugeWeeks, inInclusiveRange(5, 30), reason: 'some huge weeks');
  });

  test('every phone works out the same board', () {
    final once = _at(3, 4, 15, 20);
    final again = _at(3, 4, 15, 20);
    expect(
      [for (final r in once) (r.uid, r.minutes, r.level)],
      [for (final r in again) (r.uid, r.minutes, r.level)],
    );
    // A clock from before the week, or after it, stays inside the week.
    expect(
      CommunityBoardRoster.rowsForWeek('2026-12-07', DateTime(2026, 12, 1)),
      isEmpty,
    );
    expect(
      CommunityBoardRoster.rowsForWeek('2026-12-07', DateTime(2027))
          .map((r) => r.minutes),
      _at(0, 6, 23, 59).map((r) => r.minutes),
    );
  });

  test('leaderboardProvider merges community rows sorted with real user row', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final now = DateTime(2026, 12, 9, 18, 0);
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        accountUidProvider.overrideWithValue('me'),
        leaderboardServiceProvider.overrideWithValue(_EmptyLiveBoard()),
        communityBoardEnabledProvider.overrideWithValue(true),
        currentWeekKeyProvider.overrideWithValue('2026-12-07'),
        boardClockProvider.overrideWith((ref) => now),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(weekBoardProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(weekBoardProvider.future);

    final entries = container.read(leaderboardProvider);
    expect(
      entries.length,
      CommunityBoardRoster.rowsForWeek('2026-12-07', now).length + 1,
    );
    expect(entries.where((e) => e.isMe).single.name, 'Sudeep');
    for (var i = 1; i < entries.length; i++) {
      expect(entries[i - 1].hours, greaterThanOrEqualTo(entries[i].hours));
    }
  });
}
