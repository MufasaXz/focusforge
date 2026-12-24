import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/models/user.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/shield_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/services/shield_service.dart';
import 'package:focusforge/features/profile/profile_screen.dart';
import 'package:focusforge/shared/widgets/icon_badge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final dark in [false, true]) {
    testWidgets(
      'profile choices fit a narrow phone with large text, dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await LocalStore.open();
        await store.clearAll();
        final engine = RecordingShieldService();
        final container = ProviderContainer(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            shieldServiceProvider.overrideWithValue(engine),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(engine.dispose);
        container
            .read(userProvider.notifier)
            .hydrate(
              const UserProfile(displayName: 'Alexandria Morgan Rivera'),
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
              home: const Scaffold(body: ProfileScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Alexandria Morgan Rivera'), findsOneWidget);
        expect(find.byKey(const ValueKey('profile-hero')), findsOneWidget);
        expect(find.byKey(const ValueKey('profile-scroll')), findsOneWidget);
        expect(find.text('Shield'), findsNothing);
        expect(find.text('Focus'), findsNothing);
        expect(find.text('YOUR WEEK IN FOCUS'), findsNothing);
        expect(find.text('Weekly study goals'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                (w.properties.label?.startsWith('Level ') ?? false),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        final leaderboard = find.byKey(
          const ValueKey('profile-leaderboard-tile'),
        );
        final groups = find.byKey(const ValueKey('profile-groups-tile'));
        await tester.scrollUntilVisible(
          leaderboard,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final left = tester.getRect(leaderboard);
        final right = tester.getRect(groups);
        expect(right.top, greaterThan(left.bottom));
        expect(left.left, right.left);
        expect(left.width, right.width);
        for (final tile in [leaderboard, groups]) {
          final material = tester.widget<Material>(
            find.descendant(of: tile, matching: find.byType(Material)),
          );
          expect(material.shape, isA<StadiumBorder>());
          final outer = tester.getRect(tile);
          final badge = tester.getRect(
            find.descendant(of: tile, matching: find.byType(IconBadge)),
          );
          expect(badge.left - outer.left, closeTo(8, .01));
          expect(badge.top - outer.top, closeTo(8, .01));
          expect(outer.bottom - badge.bottom, closeTo(8, .01));
          expect(badge.width, closeTo(badge.height, .01));
        }
        expect(left.left, greaterThanOrEqualTo(0));
        expect(right.right, lessThanOrEqualTo(320));
        expect(left.height, greaterThanOrEqualTo(48));
        expect(find.text('Leaderboard'), findsOneWidget);
        expect(find.text('Study Groups'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Tide'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tide'));
        await tester.pumpAndSettle();
        expect(container.read(themeSettingsProvider).palette, AppPalette.tide);
        await tester.scrollUntilVisible(
          find.text('About FocusForge'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('About FocusForge').hitTestable(), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Account'),
          -160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Account'));
        await tester.pumpAndSettle();
        expect(find.text('Account').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
