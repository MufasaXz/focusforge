import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:focusforge/core/models/user.dart';
import 'package:focusforge/core/providers/app_providers.dart';
import 'package:focusforge/core/providers/support_prompt_providers.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:focusforge/core/services/support_prompt_service.dart';
import 'package:focusforge/shared/widgets/support_developer_gate.dart';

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

  test('escalating cooldown follows 0 -> 2d -> 6d -> 14d -> 28d -> 56d -> 90d', () async {
    var clock = DateTime(2026, 12, 24, 10, 0);
    final service = SupportPromptService(
      store,
      enabled: true,
      now: () => clock,
    );

    expect(await service.shouldPrompt(), isTrue);

    for (final expectedDays in [2, 6, 14, 28, 56, 90, 90]) {
      await service.markDismissed();
      clock = clock.add(Duration(days: expectedDays - 1, hours: 23));
      expect(await service.shouldPrompt(), isFalse);
      clock = clock.add(const Duration(hours: 1));
      expect(await service.shouldPrompt(), isTrue);
    }

    await service.markInteracted();
    clock = clock.add(const Duration(days: 29));
    expect(await service.shouldPrompt(), isFalse);
    clock = clock.add(const Duration(days: 1));
    expect(await service.shouldPrompt(), isTrue);
  });

  testWidgets('SupportDeveloperGate opens on launch, shows all 4 payment methods, and backs off on Maybe later', (tester) async {
    var clock = DateTime(2026, 12, 24, 10, 0);
    final service = SupportPromptService(
      store,
      enabled: true,
      now: () => clock,
    );
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        supportPromptServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    container.read(userProvider.notifier).hydrate(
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
          home: SupportDeveloperGate(child: Scaffold(body: Text('Home'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Support the developer'), findsOneWidget);
    expect(find.text('UPI'), findsOneWidget);
    expect(find.text('PayPal'), findsOneWidget);
    expect(find.text('Ko-fi'), findsOneWidget);
    expect(find.text('Binance Pay'), findsOneWidget);
    expect(find.text('sudeepyadav7272@okicici'), findsOneWidget);
    expect(find.text('ID: 1288746648'), findsOneWidget);

    await tester.ensureVisible(find.text('Maybe later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();
    expect(find.text('Support the developer'), findsNothing);
    expect(store.getMap(StoreKeys.supportPrompt)?['dismissCount'], 1);

    // 1 day later: not yet due.
    clock = clock.add(const Duration(days: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Support the developer'), findsNothing);

    // 2 days after dismissal: shown again.
    clock = clock.add(const Duration(days: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Support the developer'), findsOneWidget);

    // Second dismissal backs off for 6 days.
    await tester.ensureVisible(find.text('Maybe later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();
    expect(store.getMap(StoreKeys.supportPrompt)?['dismissCount'], 2);

    clock = clock.add(const Duration(days: 5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Support the developer'), findsNothing);

    clock = clock.add(const Duration(days: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Support the developer'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('copying an ID says so on its own row at ${scale}x on 320dp', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSupportDeveloperDialog(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('Copy UPI'));
      expect(
        tester
            .getSize(
              find.ancestor(
                of: find.byTooltip('Copy UPI'),
                matching: find.byType(IconButton),
              ),
            )
            .height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.byTooltip('Copy UPI'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(copied, [SupportPromptService.upiId]);
      expect(find.text('UPI copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(SupportPromptService.upiId), findsOneWidget);
    });
  }
}
