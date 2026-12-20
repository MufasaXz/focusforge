import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusforge/core/providers/app_update_providers.dart';
import 'package:focusforge/features/settings/about_screen.dart';
import 'package:focusforge/shared/widgets/app_update_gate.dart';

void main() {
  testWidgets(
    'the Play edition hides GitHub updates and skips release checks',
    (tester) async {
      const play = bool.fromEnvironment('FOCUSFORGE_PLAY');
      var opened = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdatePromptAllowedProvider.overrideWithValue(true),
            appUpdateServiceProvider.overrideWith((ref) {
              opened = true;
              throw StateError('No network in edition test');
            }),
          ],
          child: const MaterialApp(home: AppUpdateGate(child: AboutScreen())),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened, !play);
      expect(
        find.byType(CheckForUpdatesTile),
        play ? findsNothing : findsOneWidget,
      );
    },
  );
}
