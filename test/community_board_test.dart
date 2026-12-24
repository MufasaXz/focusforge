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

void main() {
  test('roster includes 20 Indian and international names with valid photos and level avatars', () {
    final rows = CommunityBoardRoster.rowsForWeek(
      '2026-12-07',
      DateTime(2026, 12, 7, 9, 0),
    );
    expect(rows.length, 20);
    expect(
      rows.map((r) => r.name),
      containsAll([
        'Shreya',
        'Harsh Singh',
        'Lucas',
        'Maya',
        'Prakhar',
        'Raj',
        'Sahil',
        'Kunal',
        'Ishaan',
      ]),
    );
    final byId = {for (final r in rows) r.uid: r};
    expect(byId['community-sahil']!.level, 10);
    expect(byId['community-sahil']!.avatarIcon, 'portrait_orbit');
    expect(byId['community-kunal']!.level, 20);
    expect(byId['community-kunal']!.avatarIcon, 'portrait_nova');
    expect(byId['community-ishaan']!.level, 30);
    expect(byId['community-ishaan']!.avatarIcon, 'portrait_frost');

    var photoCount = 0;
    for (final row in rows) {
      expect(row.level, inInclusiveRange(10, 30));
      expect(row.minutes, lessThanOrEqualTo(CommunityBoardRoster.maxWeeklyMinutes));
      if (row.avatarPhoto != null) {
        expect(ProfilePhoto.valid(row.avatarPhoto), isNotNull, reason: row.uid);
        photoCount++;
      } else if (row.avatarIcon != null) {
        final valid = StudyAvatar.fromId(row.avatarIcon) != null ||
            AppIcons.names.contains(row.avatarIcon);
        expect(valid, isTrue, reason: row.avatarIcon);
      } else {
        expect(row.avatarColor, isNotNull);
      }
    }
    expect(photoCount, 8);
  });

  test('hours grow every hour at varied paces and shift leaders across and within weeks', () {
    final mondayMorning = DateTime(2026, 12, 7, 1, 0);
    final fourHoursLater = DateTime(2026, 12, 7, 5, 0);
    final midWeek = DateTime(2026, 12, 10, 14, 0);
    final sundayNight = DateTime(2026, 12, 13, 23, 0);

    final start = CommunityBoardRoster.rowsForWeek('2026-12-07', mondayMorning);
    final after4h = CommunityBoardRoster.rowsForWeek('2026-12-07', fourHoursLater);
    final mid = CommunityBoardRoster.rowsForWeek('2026-12-07', midWeek);
    final end = CommunityBoardRoster.rowsForWeek('2026-12-07', sundayNight);

    final startById = {for (final r in start) r.uid: r.minutes};
    final after4hById = {for (final r in after4h) r.uid: r.minutes};
    final midById = {for (final r in mid) r.uid: r.minutes};
    final endById = {for (final r in end) r.uid: r.minutes};

    final gains4h = <int>[];
    for (final id in startById.keys) {
      expect(startById[id]!, lessThan(after4hById[id]!));
      expect(after4hById[id]!, lessThanOrEqualTo(midById[id]!));
      expect(midById[id]!, lessThanOrEqualTo(endById[id]!));
      expect(endById[id]!, lessThanOrEqualTo(CommunityBoardRoster.maxWeeklyMinutes));
      gains4h.add(after4hById[id]! - startById[id]!);
    }
    // Over 4 hours, different profiles advance slowly at distinct paces (~10m .. ~58m).
    gains4h.sort();
    expect(gains4h.first, inInclusiveRange(6, 24));
    expect(gains4h.last, inInclusiveRange(35, 65));
    expect(gains4h.toSet().length, greaterThanOrEqualTo(10));

    // Current mid-week snapshot (Thu 2026-12-24 02:21) stays at or under ~16h 30m.
    final thuNow = CommunityBoardRoster.rowsForWeek(
      '2026-12-21',
      DateTime(2026, 12, 24, 2, 21),
    );
    expect(thuNow.first.minutes, lessThanOrEqualTo(16 * 60 + 30));

    // Leaders vary across consecutive weeks.
    final weeklyLeaders = <String>{};
    for (var w = 0; w < 8; w++) {
      final mon = DateTime(2026, 10, 5).add(Duration(days: 7 * w));
      final wk = weekKey(mon);
      final sun = mon.add(const Duration(days: 6, hours: 22));
      weeklyLeaders.add(CommunityBoardRoster.rowsForWeek(wk, sun).first.uid);
    }
    expect(weeklyLeaders.length, greaterThanOrEqualTo(4));

    // At least one week exhibits a mid-week lead change between Monday and Sunday.
    var sawLeadChange = false;
    for (var w = 0; w < 8; w++) {
      final mon = DateTime(2026, 10, 5).add(Duration(days: 7 * w));
      final wk = weekKey(mon);
      final monLeader = CommunityBoardRoster.rowsForWeek(
        wk,
        mon.add(const Duration(hours: 1)),
      ).first.uid;
      final sunLeader = CommunityBoardRoster.rowsForWeek(
        wk,
        mon.add(const Duration(days: 6, hours: 22)),
      ).first.uid;
      if (monLeader != sunLeader) sawLeadChange = true;
    }
    expect(sawLeadChange, isTrue);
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
    expect(entries.length, 21);
    expect(entries.where((e) => e.isMe).single.name, 'Sudeep');
    for (var i = 1; i < entries.length; i++) {
      expect(entries[i - 1].hours, greaterThanOrEqualTo(entries[i].hours));
    }
  });
}
