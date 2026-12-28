// Layout tests for the large-screen shapes: the shell's rail, the measure a
// pushed page keeps, and the badge grid's column count.
//
// WHAT INVARIANT: the app changes shape at the width it says it does — a
// tablet gets the rail and the phone gets the bar — and content that has no
// second column to fill the extra width is capped rather than stretched.
//
// WHY IT MATTERS: a wide layout is invisible to every other test in this
// suite, because the default test window is 800x600 and none of the widget
// tests resize it. A regression here would ship as "the tablet build looks
// wrong" and nothing would fail.
//
// The widths are the ones the constants name rather than round numbers: the
// test is about the rule, so it should break when the rule does.

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/app/app.dart';
import 'package:focusforge/app/shell/app_shell.dart';
import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/goal_planner_providers.dart';
import 'package:focusforge/core/providers/shield_providers.dart';
import 'package:focusforge/core/providers/usage_providers.dart';
import 'package:focusforge/core/providers/usage_stats_providers.dart';
import 'package:focusforge/core/providers/study_providers.dart';
import 'package:focusforge/core/models/study.dart';
import 'package:focusforge/core/services/app_catalog.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/providers/support_prompt_providers.dart';
import 'package:focusforge/core/services/support_prompt_service.dart';
import 'package:focusforge/core/services/shield_service.dart';
import 'package:focusforge/features/profile/profile_screen.dart';
import 'package:focusforge/features/settings/achievements_screen.dart';
import 'package:focusforge/shared/widgets/app_page.dart';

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

  /// A container with the platform reads pinned.
  ///
  /// Same reasoning as the screen smoke tests: the usage providers and the
  /// shield engine both sit behind platform channels that never answer under
  /// the test binding, so a screen behind them would render a spinner for the
  /// rest of the test rather than the layout under test.
  ProviderContainer freshContainer({
    FocusCalendarDateNotifier Function()? calendar,
    Map<String, int> Function()? screenTime,
  }) {
    final engine = RecordingShieldService();
    addTearDown(engine.dispose);

    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        // The voluntary support dialog has its own tests; here it would cover
        // the shell these tests measure.
        supportPromptServiceProvider.overrideWithValue(
          SupportPromptService(store, enabled: false),
        ),
        if (calendar != null) focusCalendarDateProvider.overrideWith(calendar),
        shieldServiceProvider.overrideWithValue(engine),
        installedAppsProvider.overrideWith(
          (ref) async => [
            if (screenTime != null)
              const InstalledApp(
                packageId: 'com.example.video',
                name: 'Video',
                isSystem: false,
              ),
          ],
        ),
        appUsageTodayProvider.overrideWith((ref) async => const {}),
        usageAccessProvider.overrideWith((ref) async => screenTime != null),
        if (screenTime != null)
          dayUsageProvider.overrideWith((ref, day) async => screenTime()),
        shieldEnabledProvider.overrideWith((ref) async => false),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Resizes the test window and puts it back afterwards.
  void useViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// A tablet in landscape: wider than [AppShell.railBreakpoint] and than
  /// [Layout.wide], so both the rail and the second columns are in play.
  void useTablet(WidgetTester tester) =>
      useViewport(tester, const Size(1280, 900));

  /// A phone: narrower than every breakpoint in the app.
  void usePhone(WidgetTester tester) =>
      useViewport(tester, const Size(420, 1600));

  /// Pumps past the stagger entrance and the branch fade.
  ///
  /// [Stagger] schedules its entrance with a bare `Future.delayed`, which
  /// schedules no frame — `pumpAndSettle` alone returns with the timer still
  /// pending and the framework then fails the test on teardown.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  /// Pumps the whole app with the user already through onboarding.
  ///
  /// The shell is only reachable through the router, and the router is only
  /// reachable with an onboarded profile — so the flag is flipped on the
  /// container rather than the shell being pumped on its own.
  ///
  /// The first-run tips are marked seen for the same reason a real user's
  /// second launch has them gone: their scrim covers the whole screen and
  /// absorbs pointers, so a tap meant for the rail would land on the tips.
  Future<void> pumpApp(WidgetTester tester, ProviderContainer container) async {
    await container.read(userProvider.notifier).completeOnboarding();
    await store.setBool(StoreKeys.coachSeen, true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FocusForgeApp(),
      ),
    );
    await settle(tester);
  }

  group('Shell', () {
    testWidgets(
      'returning from background refreshes the goal calendar immediately',
      (tester) async {
        usePhone(tester);
        final yesterday = DateTime.now().subtract(const Duration(days: 1));
        final container = freshContainer(
          calendar: () => _StaleCalendar(yesterday),
        );
        await pumpApp(tester, container);
        expect(container.read(focusCalendarDateProvider).day, yesterday.day);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
        final now = DateTime.now();
        expect(
          container.read(focusCalendarDateProvider),
          DateTime(now.year, now.month, now.day),
        );
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('returning to the app reads Home\'s screen time again', (
      tester,
    ) async {
      usePhone(tester);
      var minutes = 30;
      final container = freshContainer(
        screenTime: () => {'com.example.video': minutes},
      );
      container.read(appListConsentProvider.notifier).hydrate(true);
      await pumpApp(tester, container);
      expect(find.text('30m'), findsOneWidget);

      minutes = 90;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.text('1h 30m'), findsOneWidget);
    });
    testWidgets('a tablet gets the rail, not the bar', (tester) async {
      useTablet(tester);
      await pumpApp(tester, freshContainer());

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(
        find.byType(NavigationBar),
        findsNothing,
        reason: 'a bar stretched across a tablet is a phone control on a desk',
      );
      expect(tester.takeException(), isNull);
    });

    for (final viewport in const [Size(1280, 800), Size(800, 1280)]) {
      testWidgets('tablet navigation floats mid-left at $viewport', (
        tester,
      ) async {
        useViewport(tester, viewport);
        tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
        await pumpApp(tester, freshContainer());
        final rail = tester.getRect(find.byType(NavigationRail));
        expect(rail.left, greaterThanOrEqualTo(16));
        expect(rail.height, lessThan(500));
        expect(rail.center.dy, closeTo((28 + viewport.height - 24) / 2, 1));
        expect(rail.top, greaterThan(28));
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets(
      'tablet controls stay reachable in a short window with large text',
      (tester) async {
        useViewport(tester, const Size(1000, 420));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(tester, freshContainer());
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Focus').last);
        await settle(tester);
        expect(
          find.bySemanticsLabel('Start focus timer').hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.text('You').last);
        await settle(tester);
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'tablet focus keeps the mixer beside the timer and clear of controls',
      (tester) async {
        useViewport(tester, const Size(1280, 800));
        await pumpApp(tester, freshContainer());
        await tester.tap(find.text('Focus').last);
        await settle(tester);
        final timer = tester.getRect(find.text('25:00').first);
        final ambient = tester.getRect(find.text('Ambient mix'));
        final start = tester.getRect(
          find.bySemanticsLabel('Start focus timer'),
        );
        expect(ambient.left, greaterThan(timer.right));
        expect(ambient.top, lessThan(timer.bottom));
        expect(start.right, lessThan(ambient.left));
        expect(start.bottom, lessThanOrEqualTo(784));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('phone pill keeps frosted glass shape during branch fades', (
      tester,
    ) async {
      usePhone(tester);
      await pumpApp(tester, freshContainer());
      for (final index in [3, 0, 2, 1, 3]) {
        final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        bar.onDestinationSelected!(index);
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final pill = tester.widget<DecoratedBox>(
            find.byKey(const ValueKey('nav-pill')),
          );
          final decoration = pill.decoration as ShapeDecoration;
          expect(decoration.shape, isA<StadiumBorder>());
          expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
        }
        await settle(tester);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a phone keeps the bar', (tester) async {
      usePhone(tester);
      await pumpApp(tester, freshContainer());

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        find.byType(NavigationRail),
        findsNothing,
        reason: 'the rail is for screens with room beside the content',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('every rail destination is reachable without sight', (
      tester,
    ) async {
      useTablet(tester);
      // Disposed inside the test rather than in a tear-down: the binding
      // verifies the handles are gone before tear-downs run.
      final handle = tester.ensureSemantics();
      await pumpApp(tester, freshContainer());

      final nodes = _semanticsNodes(tester)
          .map((n) => n.getSemanticsData())
          .toList();

      for (final label in const ['Home', 'Shield', 'Focus', 'You']) {
        // The label the rail gives is the destination name followed by its
        // position — "Home\nTab 1 of 4" — the same shape the bar produces.
        final named = nodes.where((d) => d.label.startsWith(label));
        expect(
          named,
          isNotEmpty,
          reason:
              'a destination a screen reader cannot name is a dead end; '
              'the tree held ${nodes.map((d) => d.label).toList()}',
        );
        expect(
          named.any((d) => d.hasAction(SemanticsAction.tap)),
          isTrue,
          reason: 'the named node has to be the one that can be operated',
        );
      }

      handle.dispose();
    });

    testWidgets('the rail switches tabs like the bar does', (tester) async {
      useTablet(tester);
      await pumpApp(tester, freshContainer());

      expect(
        tester
            .widget<NavigationRail>(find.byType(NavigationRail))
            .selectedIndex,
        0,
        reason: 'the app opens on the dashboard',
      );

      await tester.tap(find.text('You'));
      await settle(tester);

      expect(
        tester
            .widget<NavigationRail>(find.byType(NavigationRail))
            .selectedIndex,
        3,
      );
      expect(
        find.byType(ProfileScreen),
        findsOneWidget,
        reason: 'the branch the rail selected is the one on screen',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Content measure', () {
    for (final hasOldSessions in [false, true]) {
      testWidgets(
        'Home centers an inactive week, older sessions=$hasOldSessions',
        (tester) async {
          useTablet(tester);
          final container = freshContainer();
          if (hasOldSessions) {
            container.read(sessionsProvider.notifier).hydrate([
              FocusSession(
                id: 'old',
                subjectId: 'math',
                startedAt: DateTime.now().subtract(const Duration(days: 20)),
                minutes: 60,
              ).toJson(),
            ]);
          }
          await pumpApp(tester, container);
          final body = tester.getRect(find.byType(ListView).first);
          expect(body.width, lessThanOrEqualTo(Layout.readable));
          expect(body.center.dx, greaterThan(640));
          expect(tester.takeException(), isNull);
        },
      );
    }

    /// A router with one route on it.
    ///
    /// Pushed pages read the router for their back button, so the page cannot
    /// be pumped on its own. The route is scaffolding; the page is the subject.
    Widget pageHarness(Widget Function() page) {
      final router = GoRouter(
        initialLocation: '/page',
        routes: [GoRoute(path: '/page', builder: (context, state) => page())],
      );
      addTearDown(router.dispose);
      return UncontrolledProviderScope(
        container: freshContainer(),
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      );
    }

    /// A page whose whole content is one full-width block.
    Widget pageWithBlock() => pageHarness(
      () => const AppPage(
        title: 'A pushed page',
        child: SizedBox(height: 40, width: double.infinity),
      ),
    );

    testWidgets('a pushed page is capped, and centred', (tester) async {
      useTablet(tester);
      await tester.pumpWidget(pageWithBlock());
      await tester.pumpAndSettle();

      final list = tester.getRect(find.byType(ListView));
      expect(list.width, Layout.readable);
      expect(
        list.center.dx,
        tester.getRect(find.byType(Scaffold)).center.dx,
        reason: 'a capped column sits in the middle, not against one edge',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a phone is left alone', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(pageWithBlock());
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byType(ListView)).width,
        420,
        reason: 'the cap only binds when there is more room than content',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the badge grid spends the extra width on more columns', (
      tester,
    ) async {
      useTablet(tester);
      await tester.pumpWidget(pageHarness(() => const AchievementsScreen()));
      await tester.pumpAndSettle();

      expect(_columnsOf(tester), greaterThan(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the badge grid keeps readable two-column tiles on a phone', (
      tester,
    ) async {
      usePhone(tester);
      await tester.pumpWidget(pageHarness(() => const AchievementsScreen()));
      await tester.pumpAndSettle();

      expect(_columnsOf(tester), 2);
      expect(tester.takeException(), isNull);
    });

    /// The profile tab as the shell actually gives it to a tablet: the branch
    /// body, capped at the shell's own maximum.
    Widget profileHarness() => pageHarness(
      () => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppShell.maxWideContentWidth,
          ),
          child: const ProfileScreen(),
        ),
      ),
    );

    testWidgets('the profile splits into two columns on a tablet', (
      tester,
    ) async {
      useTablet(tester);
      await tester.pumpWidget(profileHarness());
      await tester.pumpAndSettle();

      final goals = tester.getRect(find.byKey(const ValueKey('profile-hero')));
      final appearance = tester.getRect(
        find.descendant(
          of: find.byType(SectionHeader),
          matching: find.text('Appearance'),
        ),
      );

      expect(
        appearance.left,
        greaterThan(goals.right),
        reason:
            'the settings column sits beside the identity column, not '
            'under it',
      );
      expect(
        appearance.top,
        lessThanOrEqualTo(goals.top),
        reason: 'both columns start at the top of the page',
      );
      final leaderboard = tester.getRect(
        find.byKey(const ValueKey('profile-leaderboard-tile')),
      );
      final groups = tester.getRect(
        find.byKey(const ValueKey('profile-groups-tile')),
      );
      expect(leaderboard.left, goals.left);
      expect(groups.right, goals.right);
      expect(leaderboard.top, greaterThan(goals.bottom));
      expect(leaderboard.top, groups.top);
      expect(leaderboard.width, groups.width);
      expect(leaderboard.right, lessThan(groups.left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the profile stays one column on a phone', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(profileHarness());
      await tester.pumpAndSettle();

      final goals = tester.getRect(find.byKey(const ValueKey('profile-hero')));
      final appearance = tester.getRect(
        find.descendant(
          of: find.byType(SectionHeader),
          matching: find.text('Appearance'),
        ),
      );

      expect(
        appearance.top,
        greaterThan(goals.bottom),
        reason: 'there is no room to put the two columns side by side',
      );
      expect(tester.takeException(), isNull);
    });
  });
}

/// Every node in the live semantics tree, root first.
///
/// Read from the tree rather than from a widget, because the question these
/// tests ask is what a screen reader is offered — and that is a property of
/// the node a widget ends up merged into, not of the widget itself.
List<SemanticsNode> _semanticsNodes(WidgetTester tester) {
  // The legacy single-view owner holds this tree. Its replacement,
  // `rootPipelineOwner`, is the root of a *tree* of owners and carries no
  // semantics of its own in a widget test, so reading through it finds
  // nothing.
  // ignore: deprecated_member_use
  final root = tester.binding.pipelineOwner.semanticsOwner?.rootSemanticsNode;
  if (root == null) return const [];

  final out = <SemanticsNode>[];
  void walk(SemanticsNode node) {
    out.add(node);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  return out;
}

/// The column count the first badge grid is actually laid out with.
int _columnsOf(WidgetTester tester) {
  final grid = tester.widget<GridView>(find.byType(GridView).first);
  final delegate =
      grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
  return delegate.crossAxisCount;
}

class _StaleCalendar extends FocusCalendarDateNotifier {
  _StaleCalendar(this.date);
  final DateTime date;
  @override
  DateTime build() => DateTime(date.year, date.month, date.day);
}
