import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/core/models/social.dart';
import 'package:focusforge/core/services/leaderboard_service.dart';
import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/models/profile_moderation.dart';
import 'package:focusforge/core/models/study_avatar.dart';
import 'package:focusforge/core/models/user.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/features/profile/widgets/avatar_sheet.dart';
import 'package:focusforge/features/profile/widgets/edit_profile_sheet.dart';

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

  test('inappropriate names and length limits are rejected while safe names pass', () {
    expect(ProfileModeration.validateDisplayName('A'), isNotNull);
    expect(ProfileModeration.validateDisplayName('fuck'), isNotNull);
    expect(ProfileModeration.validateDisplayName('f.u.c.k 123'), isNotNull);
    expect(ProfileModeration.validateDisplayName('sh1tface'), isNotNull);
    expect(ProfileModeration.validateDisplayName('b1tch'), isNotNull);
    expect(ProfileModeration.validateDisplayName('a' * 61), isNotNull);

    expect(ProfileModeration.validateDisplayName('Sam Rivera'), isNull);
    expect(ProfileModeration.validateDisplayName('Hassan Ali'), isNull);
    expect(ProfileModeration.validateDisplayName('Cassidy'), isNull);
    expect(ProfileModeration.validateDisplayName('a' * 60), isNull);
  });

  test('name and avatar changes allow 2 changes then enforce a 14-day cooldown', () async {
    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    container.read(statsProvider.notifier).hydrate(
      const GamificationStats(level: 20),
    );
    await container.read(userProvider.notifier).save(
      const UserProfile(
        uid: 'u1',
        displayName: 'Initial Name',
        onboardingComplete: true,
        avatarIcon: 'portrait_scout',
      ),
    );

    final notifier = container.read(userProvider.notifier);

    // Same name is a no-op and does not spend a change.
    await notifier.setDisplayName('Initial Name');
    expect(container.read(userProvider).nameChangeHistory, isEmpty);

    // 2 allowed changes.
    await notifier.setDisplayName('Second Name');
    await notifier.setDisplayName('Third Name');
    expect(container.read(userProvider).nameChangeHistory, hasLength(2));

    // 3rd change within 14 days is blocked.
    await expectLater(
      notifier.setDisplayName('Fourth Name'),
      throwsA(
        isA<ProfileRestrictionException>()
            .having((e) => e.isCooldown, 'isCooldown', isTrue)
            .having((e) => e.daysLeft, 'daysLeft', 14),
      ),
    );

    // Same 2-change / 14-day rule for avatar.
    await notifier.setStudyAvatar(StudyAvatar.ember);
    await notifier.setStudyAvatar(StudyAvatar.orbit);
    expect(container.read(userProvider).avatarChangeHistory, hasLength(2));

    await expectLater(
      notifier.setStudyAvatar(StudyAvatar.sage),
      throwsA(
        isA<ProfileRestrictionException>()
            .having((e) => e.isCooldown, 'isCooldown', isTrue)
            .having((e) => e.daysLeft, 'daysLeft', 14),
      ),
    );

    // Once the oldest change is older than 14 days, changing unlocks again.
    final fifteenDaysAgo =
        DateTime.now().subtract(const Duration(days: 15)).millisecondsSinceEpoch;
    await notifier.save(
      container.read(userProvider).copyWith(
        nameChangeHistory: [fifteenDaysAgo, DateTime.now().millisecondsSinceEpoch],
        avatarChangeHistory: [fifteenDaysAgo, DateTime.now().millisecondsSinceEpoch],
      ),
    );
    await notifier.setDisplayName('Unlocked Name');
    await notifier.setStudyAvatar(StudyAvatar.sage);
    expect(container.read(userProvider).displayName, 'Unlocked Name');
    expect(container.read(userProvider).avatarIcon, StudyAvatar.sage.id);
  });

  testWidgets('EditProfileSheet shows counter, cooldown, and blocks profanity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(userProvider.notifier).save(
      const UserProfile(
        uid: 'u1',
        displayName: 'Alex',
        onboardingComplete: true,
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showEditProfileSheet(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('4/60'), findsOneWidget);
    expect(find.text('2 of 2 changes left (14-day cooldown)'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'f.u.c.k');
    await tester.pump();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(
      find.text('Please choose an appropriate display name.'),
      findsOneWidget,
    );
    expect(container.read(userProvider).displayName, 'Alex');
  });

  testWidgets('AvatarSheet shows remaining avatar changes and enforces cooldown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await container.read(userProvider.notifier).save(
      UserProfile(
        uid: 'u1',
        displayName: 'Alex',
        onboardingComplete: true,
        avatarIcon: StudyAvatar.scout.id,
        avatarChangeHistory: [nowMs, nowMs],
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: AvatarSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Avatar locked · 14d until next change'), findsOneWidget);
  });

  test('a name from another phone is made safe before it is drawn', () {
    String? safe(Object? raw) => ProfileModeration.fromSharedRow(raw);
    expect(safe('  Priya   Sharma '), 'Priya Sharma');
    // A direction override would flip the hours printed beside the name.
    expect(safe('Alex\u202E'), 'Alex');
    expect(safe('Line\nbreak'), 'Line break');
    // Hindi and Persian names need their joiners.
    expect(safe('क्\u200Dष'), 'क्\u200Dष');
    expect(safe('fuck'), isNull);
    expect(safe('\u202E\n'), isNull);
    expect(safe(7), isNull);
    expect(safe('a' * 200)!.length, 60);
  });

  test('board and group rows bound what another phone wrote', () {
    final row = BoardRow.fromJson('x', {
      'name': 'fuck',
      'minutes': 99999999,
      'level': 123456789,
    })!;
    expect(row.name, 'A student');
    expect(row.minutes, 10080);
    expect(row.level, 999);
    final member = GroupMember.fromJson('x', {
      'name': 'Alex\u202E',
      'week': 7,
      'minutes': -5,
    });
    expect(member.name, 'Alex');
    expect(member.week, '');
    expect(member.minutes, 0);
  });
}
