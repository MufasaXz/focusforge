// The appearance settings: the palette table, the theme it generates, and the
// value that carries all three choices.
//
// WHAT INVARIANT: a missing or unknown stored value falls back to what the app
// shipped with; every palette carries a distinct seed per brightness; true
// black moves the surface family and nothing else; and the light theme stays
// light whatever the palette.
//
// WHY IT MATTERS: these three settings are read once, before the first frame,
// and then never validated again. A palette that resolved to a null or an
// empty string would take the whole scheme with it — every colour in the app
// is generated from that one value — and an AMOLED override that touched the
// accents would silently break contrast on the cards and chips that sit on the
// black.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:focusforge/app/theme/app_theme.dart';
import 'package:focusforge/core/models/user.dart';

void main() {
  group('AppPalette', () {
    test('a missing or unknown name falls back to the shipped palette', () {
      expect(AppPalette.fromName(null), AppPalette.parchment);
      expect(AppPalette.fromName(''), AppPalette.parchment);
      expect(AppPalette.fromName('chartreuse'), AppPalette.parchment);
    });

    test('round-trips the offered palettes by name', () {
      for (final palette in AppPalette.choices) {
        expect(AppPalette.fromName(palette.name), palette);
      }
    });

    test('only Parchment, Tide, Grove and Rose are offered', () {
      expect(AppPalette.choices, [
        AppPalette.parchment,
        AppPalette.tide,
        AppPalette.grove,
        AppPalette.rose,
      ]);
      // A retired choice stored by an older build falls back to the default.
      for (final retired in ['ember', 'iris', 'slate']) {
        expect(AppPalette.fromName(retired), AppPalette.parchment);
      }
    });

    test('every palette has its own seed in each brightness', () {
      final light = {for (final p in AppPalette.values) p.lightSeed};
      final dark = {for (final p in AppPalette.values) p.darkSeed};

      expect(light.length, AppPalette.values.length);
      expect(dark.length, AppPalette.values.length);
    });

    test('the dark seed is the one dark mode uses', () {
      expect(
        AppPalette.iris.seedFor(Brightness.dark),
        AppPalette.iris.darkSeed,
      );
      expect(
        AppPalette.iris.seedFor(Brightness.light),
        AppPalette.iris.lightSeed,
      );
    });
  });

  group('AppTheme', () {
    test('the palette moves the scheme', () {
      final parchment = AppTheme.light().colorScheme.primary;
      final tide = AppTheme.light(palette: AppPalette.tide).colorScheme.primary;

      expect(tide, isNot(parchment));
    });

    test('Day uses cream and ink, with readable Parchment orange controls', () {
      const cream = Color(0xFFF3EEE3);
      const ink = Color(0xFF111111);
      const orange = Color(0xFFD9541E);
      final day = AppTheme.light();
      final scheme = day.colorScheme;
      final button = day.filledButtonTheme.style!;

      expect(day.scaffoldBackgroundColor, cream);
      expect(scheme.onSurface, ink);
      expect(day.navigationBarTheme.indicatorColor, orange);
      expect(day.navigationRailTheme.indicatorColor, orange);
      expect(button.backgroundColor!.resolve({}), orange);
      expect(button.foregroundColor!.resolve({}), ink);
      expect(
        (orange.computeLuminance() + .05) / (ink.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        (scheme.surfaceContainerHighest.computeLuminance() + .05) /
            (scheme.primary.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );

      final tide = AppTheme.light(palette: AppPalette.tide);
      expect(tide.scaffoldBackgroundColor, cream);
      expect(tide.navigationBarTheme.indicatorColor, isNull);
      expect(AppTheme.dark().navigationBarTheme.indicatorColor, isNull);
    });

    test('true black moves the surface family and nothing else', () {
      final normal = AppTheme.dark().colorScheme;
      final amoled = AppTheme.dark(amoled: true).colorScheme;

      expect(amoled.surface, const Color(0xFF000000));
      expect(normal.surface, isNot(const Color(0xFF000000)));

      // The override is a background change, not a second theme: every accent
      // and every on-colour keeps the value the generator chose.
      expect(amoled.primary, normal.primary);
      expect(amoled.secondary, normal.secondary);
      expect(amoled.error, normal.error);
      expect(amoled.onSurface, normal.onSurface);
      expect(amoled.onSurfaceVariant, normal.onSurfaceVariant);
    });

    test('the surface ladder survives true black, so cards still separate', () {
      final cs = AppTheme.dark(amoled: true).colorScheme;

      expect(cs.surfaceContainerLowest, const Color(0xFF000000));
      expect(cs.surfaceContainer, isNot(cs.surface));
      expect(cs.surfaceContainerHighest, isNot(cs.surfaceContainer));
    });

    test('the light theme stays light, whatever the palette', () {
      for (final palette in AppPalette.values) {
        final surface = AppTheme.light(palette: palette).colorScheme.surface;
        expect(
          surface.computeLuminance(),
          greaterThan(0.8),
          reason: '${palette.name} light surface',
        );
      }
    });

    test('the palette reaches the whole scheme, not just the primary', () {
      final ember = AppTheme.dark().colorScheme;
      final grove = AppTheme.dark(palette: AppPalette.grove).colorScheme;

      expect(grove.primaryContainer, isNot(ember.primaryContainer));
      expect(grove.secondaryContainer, isNot(ember.secondaryContainer));
    });
  });

  group('ThemeSettings', () {
    test('the defaults are the ones the app ships with', () {
      const settings = ThemeSettings();

      expect(settings.mode, ThemePreference.dark);
      expect(settings.palette, AppPalette.parchment);
      expect(settings.amoled, isTrue, reason: 'dark is always true black');
    });

    test('only Day and Dark are offered; an old System reads as Dark', () {
      expect(ThemePreference.choices, [
        ThemePreference.light,
        ThemePreference.dark,
      ]);
      expect(ThemePreference.fromName('system'), ThemePreference.dark);
      expect(ThemePreference.fromName(null), ThemePreference.dark);
      expect(ThemePreference.fromName('light'), ThemePreference.light);
    });

    test('copyWith keeps the fields it is not given', () {
      const base = ThemeSettings(
        mode: ThemePreference.dark,
        palette: AppPalette.tide,
        amoled: true,
      );

      final next = base.copyWith(palette: AppPalette.grove);

      expect(next.palette, AppPalette.grove);
      expect(next.mode, ThemePreference.dark);
      expect(next.amoled, isTrue);
    });

    test('copyWith can turn a flag off, not only on', () {
      const base = ThemeSettings(amoled: true);

      expect(base.copyWith(amoled: false).amoled, isFalse);
    });
  });
}
