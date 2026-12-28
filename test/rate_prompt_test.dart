import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/core/models/user.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/rate_prompt_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/services/rate_prompt_service.dart';
import 'package:focusforge/core/services/support_prompt_service.dart';
import 'package:focusforge/shared/widgets/rate_app_gate.dart';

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
    'prompts after 90 minutes, backs off 2 days per close, and stops after 3 dismissals',
    () async {
      var clock = DateTime(2026, 12, 1, 10, 0);
      var launches = 0;
      final service = RatePromptService(
        store,
        enabled: true,
        now: () => clock,
        openStore: () async {
          launches++;
          return true;
        },
      );

      // Install launch records baseline and stays silent.
      expect(await service.shouldPrompt(), isFalse);
      clock = clock.add(const Duration(minutes: 89));
      expect(await service.shouldPrompt(), isFalse);

      // After 90 minutes (1.5 hours), first prompt is due.
      clock = clock.add(const Duration(minutes: 1));
      expect(await service.shouldPrompt(), isTrue);

      // Dismiss 1 -> waits 2 days before reminding.
      await service.markDismissed();
      expect(await service.shouldPrompt(), isFalse);
      clock = clock.add(const Duration(days: 1, hours: 23));
      expect(await service.shouldPrompt(), isFalse);
      clock = clock.add(const Duration(hours: 1));
      expect(await service.shouldPrompt(), isTrue);

      // Dismiss 2 -> waits another 2 days.
      await service.markDismissed();
      expect(await service.shouldPrompt(), isFalse);
      clock = clock.add(const Duration(days: 2));
      expect(await service.shouldPrompt(), isTrue);

      // Dismiss 3 -> permanently suppressed.
      await service.markDismissed();
      clock = clock.add(const Duration(days: 30));
      expect(await service.shouldPrompt(), isFalse);
      expect(launches, 0);
    },
  );

  test('rating once opens store and never prompts again', () async {
    var clock = DateTime(2026, 12, 1, 10, 0);
    var launches = 0;
    final service = RatePromptService(
      store,
      enabled: true,
      now: () => clock,
      openStore: () async {
        launches++;
        return true;
      },
    );

    await service.ensureInstalledRecorded();
    clock = clock.add(const Duration(hours: 2));
    expect(await service.shouldPrompt(), isTrue);

    expect(await service.markRatedAndOpenStore(), isTrue);
    expect(launches, 1);
    clock = clock.add(const Duration(days: 365));
    expect(await service.shouldPrompt(), isFalse);
  });

  test('a store that never opened is not counted as a rating', () async {
    var clock = DateTime(2026, 12, 1, 10, 0);
    final service = RatePromptService(
      store,
      enabled: true,
      now: () => clock,
      openStore: () async => false,
    );
    await service.ensureInstalledRecorded();
    clock = clock.add(const Duration(hours: 2));
    expect(await service.markRatedAndOpenStore(), isFalse);
    expect(await service.shouldPrompt(), isTrue);
  });

  test('the review and support prompts stay a day apart', () async {
    var clock = DateTime(2026, 12, 1, 10, 0);
    final rate = RatePromptService(store, enabled: true, now: () => clock);
    final support = SupportPromptService(
      store,
      enabled: true,
      now: () => clock,
    );
    await rate.ensureInstalledRecorded();
    clock = clock.add(const Duration(hours: 2));
    expect(await rate.shouldPrompt(), isTrue);

    // Closing the support dialog does not open the review one behind it.
    await support.markDismissed();
    expect(await rate.shouldPrompt(), isFalse);
    clock = clock.add(const Duration(days: 1));
    expect(await rate.shouldPrompt(), isTrue);

    // Nor the other way round, though support is due again by then.
    await rate.markDismissed();
    clock = clock.add(const Duration(hours: 23));
    expect(await support.shouldPrompt(), isFalse);
    clock = clock.add(const Duration(hours: 1));
    expect(await support.shouldPrompt(), isTrue);
  });

  testWidgets('a phone with no Play Store is told so, in the dialog', (
    tester,
  ) async {
    final service = RatePromptService(
      store,
      enabled: true,
      openStore: () async => false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showRateAppDialog(context, service),
              child: const Text('Ask'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rate on Play Store'));
    await tester.pumpAndSettle();
    expect(find.text('Google Play is unavailable.'), findsOneWidget);
    expect(store.getMap(StoreKeys.ratePrompt)?['rated'], isNull);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Enjoying FocusForge?'), findsNothing);
  });

  testWidgets(
    'RateAppGate displays RateAppDialog when due and handles close vs Rate actions',
    (tester) async {
      var clock = DateTime(2026, 12, 1, 10, 0);
      var launches = 0;
      final service = RatePromptService(
        store,
        enabled: true,
        now: () => clock,
        openStore: () async {
          launches++;
          return true;
        },
      );
      await service.ensureInstalledRecorded();
      clock = clock.add(const Duration(hours: 2));

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          ratePromptServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(userProvider.notifier)
          .hydrate(
            const UserProfile(
              uid: 'u1',
              displayName: 'Alex',
              onboardingComplete: true,
            ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: RateAppGate(child: Scaffold(body: Text('Home'))),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Enjoying FocusForge?'), findsOneWidget);

      // Tap the X close button -> dismisses and records 1st dismissal.
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Enjoying FocusForge?'), findsNothing);
      expect(store.getMap(StoreKeys.ratePrompt)?['dismissCount'], 1);

      // Advance 2 days and simulate app resume -> dialog re-opens, then tap Rate.
      clock = clock.add(const Duration(days: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Enjoying FocusForge?'), findsOneWidget);

      await tester.tap(find.text('Rate on Play Store'));
      await tester.pumpAndSettle();
      expect(launches, 1);
      expect(store.getMap(StoreKeys.ratePrompt)?['rated'], isTrue);
      expect(await service.shouldPrompt(), isFalse);
    },
  );
}
