import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart' as mcu;

import '../../core/models/user.dart';
import 'typography.dart';

/// The app's Material 3 theme.
///
/// Accent palettes share cream surfaces by day and charcoal at night.
/// Solid content surfaces and restrained floating glass share scheme roles.
class AppTheme {
  const AppTheme._();

  static const _cream = Color(0xFFF3EEE3);
  static const _ink = Color(0xFF111111);
  static const _deepOrange = Color(0xFFA23713);

  static ThemeData light({AppPalette palette = AppPalette.parchment}) =>
      _build(Brightness.light, palette, false);

  static ThemeData dark({
    AppPalette palette = AppPalette.parchment,
    bool amoled = false,
  }) => _build(Brightness.dark, palette, amoled);

  static ThemeData _build(
    Brightness brightness,
    AppPalette palette,
    bool amoled,
  ) {
    final day = brightness == Brightness.light;
    final seed = palette.seedFor(brightness);
    final burntOrange = day && palette == AppPalette.parchment ? seed : null;
    var cs = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    cs = day ? _daylightSurfaces(cs) : _studioSurfaces(cs);
    if (burntOrange != null) {
      // The deeper orange reaches 4.5:1 on the cream surfaces used for text.
      // The reference orange has enough contrast with ink on opaque fills.
      cs = cs.copyWith(
        primary: _deepOrange,
        primaryContainer: const Color(0xFFF8D9C6),
        onPrimaryContainer: const Color(0xFF481C0D),
        secondaryContainer: const Color(0xFFF4DEC9),
        onSecondaryContainer: const Color(0xFF48271B),
      );
    }
    if (amoled && brightness == Brightness.dark) cs = _trueBlack(cs);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: cs,
      fontFamily: 'Inter',
      textTheme: AppType.build(cs),
      scaffoldBackgroundColor: cs.surface,
      canvasColor: cs.surface,
      iconTheme: IconThemeData(color: cs.onSurfaceVariant, size: 22),

      // The indicator is a stadium, per M3 Expressive. The bar is 80 so a
      // destination's label never clips at the larger Inter sizes.
      navigationBarTheme: NavigationBarThemeData(
        indicatorShape: const StadiumBorder(),
        height: 80,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        backgroundColor: cs.surfaceContainer,
        indicatorColor: burntOrange,
        iconTheme: burntOrange == null
            ? null
            : WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? const IconThemeData(color: _ink)
                    : null,
              ),
        elevation: 0,
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: burntOrange,
        selectedIconTheme: burntOrange == null
            ? null
            : const IconThemeData(color: _ink),
      ),

      // Flat, hairline-ruled cards.
      //
      // A zero-elevation card and a quiet outline remain legible when cards
      // nest inside sheets and pages in either brightness.
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.4)),
        ),
        color: day ? cs.surfaceContainerLow : cs.surface,
        surfaceTintColor: Colors.transparent,
      ),

      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        backgroundColor: cs.surfaceContainerHigh,
        selectedColor: cs.secondaryContainer,
        labelStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: cs.onSurface,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.hero)),
        ),
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerHigh.withValues(alpha: 0.94),
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shadowColor: Colors.black.withValues(
          alpha: brightness == Brightness.dark ? 0.35 : 0.14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.hero),
          side: BorderSide(
            color: brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.18)
                : Colors.black.withValues(alpha: 0.06),
            width: 0.75,
          ),
        ),
      ),

      // The check inside the thumb is M3 Expressive's selected-state tell.
      switchTheme: SwitchThemeData(
        thumbIcon: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const Icon(Icons.check, size: 16);
          }
          return null;
        }),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        shape: const CircleBorder(),
        elevation: 1,
      ),

      // Premium controls: a confident filled action, a hairline outline and a
      // quiet text action. One radius family, one height, every screen. The
      // minimum width stays finite (M3's 64dp) so a button inside a Row —
      // the coach-mark "Got it", a dialog action — measures instead of
      // forcing an infinite width. Full-width actions opt in with a
      // SizedBox/Expanded around them, as PrimaryAction already does.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: burntOrange,
          foregroundColor: burntOrange == null ? null : _ink,
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.item),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.item),
          ),
          side: BorderSide(color: cs.outlineVariant),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.tile),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.lg,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.item),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.item),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.item),
          borderSide: BorderSide(color: cs.primary, width: 1.5),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: cs.surfaceContainerHighest,
        circularTrackColor: cs.surfaceContainerHighest,
      ),

      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: cs.primary,
        inactiveTrackColor: cs.surfaceContainerHighest,
        thumbColor: cs.primary,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),

      // One row language everywhere: a row that names its own styles and a
      // plain `ListTile` used to disagree (14 semibold beside 16 regular), so
      // the same list could hold two kinds of title.
      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: AppType.build(cs).titleSmall,
        subtitleTextStyle: AppType.build(cs).bodySmall
            ?.copyWith(color: cs.onSurfaceVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.tile),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.tile),
        ),
      ),

      dividerTheme: DividerThemeData(color: cs.outlineVariant, space: 1),

      // One transition for every platform. The app is a single visual language
      // and a platform-swapped page transition was the only place that was not
      // true — and it dragged `flutter/cupertino.dart` in for one line.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: ZoomPageTransitionsBuilder(),
          TargetPlatform.linux: ZoomPageTransitionsBuilder(),
          TargetPlatform.macOS: ZoomPageTransitionsBuilder(),
          TargetPlatform.windows: ZoomPageTransitionsBuilder(),
        },
      ),
    );
  }

  // Warm charcoal at night, shared by every accent palette.
  static ColorScheme _studioSurfaces(ColorScheme cs) => cs.copyWith(
    surface: const Color(0xFF131110),
    surfaceContainerLowest: const Color(0xFF0F0E0D),
    surfaceContainerLow: const Color(0xFF1D1B19),
    surfaceContainer: const Color(0xFF242220),
    surfaceContainerHigh: const Color(0xFF2C2926),
    surfaceContainerHighest: const Color(0xFF383431),
    onSurface: const Color(0xFFF3EFE7),
    onSurfaceVariant: const Color(0xFFBFB8AC),
    outline: const Color(0xFF7D766B),
    outlineVariant: const Color(0xFF423D36),
  );

  // Lighter creams lift cards and sheets. Deeper tones define controls and dividers.
  static ColorScheme _daylightSurfaces(ColorScheme cs) => cs.copyWith(
    surface: _cream,
    surfaceDim: const Color(0xFFE3DACB),
    surfaceBright: const Color(0xFFFFFCF5),
    surfaceContainerLowest: const Color(0xFFFFFCF5),
    surfaceContainerLow: const Color(0xFFFAF6ED),
    surfaceContainer: const Color(0xFFEFE7D9),
    surfaceContainerHigh: const Color(0xFFEAE1D2),
    surfaceContainerHighest: const Color(0xFFE3DACB),
    onSurface: _ink,
    onSurfaceVariant: const Color(0xFF625649),
    outline: const Color(0xFF817264),
    outlineVariant: const Color(0xFFCFC1AD),
    inverseSurface: _ink,
    onInverseSurface: _cream,
  );

  /// True black for OLED panels.
  ///
  /// A dark M3 scheme is a very dark *grey* — `surface` lands near #141218 —
  /// so on an OLED panel the whole display stays lit and the battery win of
  /// black pixels never arrives. The override is deliberately limited to the
  /// surface family: every accent, container and on-colour keeps the value
  /// the generator chose, so contrast is preserved and only the background
  /// moves. The tonal ladder is kept, compressed into 0–#1A1A1A, so a card
  /// still separates from the page it sits on.
  static ColorScheme _trueBlack(ColorScheme cs) => cs.copyWith(
    surface: const Color(0xFF000000),
    surfaceContainerLowest: const Color(0xFF000000),
    surfaceContainerLow: const Color(0xFF060606),
    surfaceContainer: const Color(0xFF0C0C0C),
    surfaceContainerHigh: const Color(0xFF131313),
    surfaceContainerHighest: const Color(0xFF1A1A1A),
  );
}

/// Corner radii. Named by role rather than by size, so a card and a hero can
/// move independently of whatever number they happen to share today.
class Radii {
  const Radii._();

  /// Nested corners share a center when their radii differ by the inset.
  /// Keep small controls rounded; callers should reduce excessive insets.
  static double concentric(double outer, double inset) =>
      (outer - inset).clamp(8.0, double.infinity);

  static const double hero = 26;
  static const double card = 22;
  static const double item = 16;
  static const double tile = 12;
  static const double pill = 999;
}

/// The spacing scale. Every gap in the app is one of these — a stray literal
/// is how a layout drifts out of rhythm.
class Gap {
  const Gap._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Widths that keep a large screen from being filled just because it is there.
///
/// A tablet is the same app with more room, not a different one: the extra
/// width is worth spending on a second column, and worth refusing when there
/// is no second column to spend it on.
class Layout {
  const Layout._();

  /// Past this, a single column of content starts to read as a stretched
  /// phone layout — a label and its trailing value a head-turn apart, a line
  /// of body text the eye cannot track back from.
  static const double readable = 760;

  /// Where a screen that has a second column starts using it.
  ///
  /// Above Material's compact/medium breakpoint, so a tablet in portrait
  /// still gets the single column it has room for.
  static const double wide = 900;
}

/// How the app moves.
///
/// Named by intent rather than by number so a screen asks for "the emphasised
/// entrance" instead of guessing at 400ms and 0.2/0/0/1 for the fortieth time.
/// Two curves cover everything: [standard] for anything the user caused
/// directly, [emphasized] for anything that changes what is on screen — a
/// section appearing, a state flipping, a value committing. The spring is for
/// the things that should feel physical: a bar growing, a tile settling, a
/// press releasing.
class Motion {
  const Motion._();

  /// Material 3's emphasised easing. Slow out, slow in, decisive through the
  /// middle — the curve that makes a transition read as deliberate rather than
  /// as a jump cut with a fade on it.
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  /// For direct manipulation: a tap, a hover, a toggle. Symmetric, so the
  /// return trip looks like the outbound one.
  static const Curve standard = Curves.easeInOutCubic;

  /// A bar that grows, a ring that fills — anything with momentum.
  static const Curve decelerate = Curves.easeOutCubic;

  /// A tile settling into place. Damped enough to stop, loose enough that the
  /// overshoot is visible.
  ///
  /// Written as a damping *ratio* rather than a raw coefficient on purpose:
  /// `damping` is the coefficient, and 0.7 against a stiffness of 350 is a
  /// ratio of about 0.02 — a spring that rings for seconds instead of settling.
  /// The ratio is the number that describes what this should feel like, so the
  /// ratio is the number to state.
  static final SpringDescription settle = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 350,
    ratio: 0.7,
  );

  /// How far a pressable shrinks under a finger. Small: a control that visibly
  /// collapses reads as broken, not as responsive.
  static const double pressScale = 0.94;

  /// The quickest motion in the app — a state that has to acknowledge a tap
  /// inside a frame budget.
  static const Duration quick = Duration(milliseconds: 150);

  /// The default for anything that changes content in place.
  static const Duration base = Duration(milliseconds: 220);

  /// For a screen-level change: a section appearing, a sheet settling.
  static const Duration emphasizedDuration = Duration(milliseconds: 400);

  /// For the one or two moments that should be noticed — a chart drawing
  /// itself for the first time.
  static const Duration deliberate = Duration(milliseconds: 550);
}

/// Rotates a categorical colour into the live theme's temperature.
///
/// Some colours in the app are *data*, not chrome: a subject's hue, a
/// whitelist tier's green/amber/red, a persona's tint. Those need to stay
/// distinguishable from each other, so they cannot simply become scheme roles —
/// but left raw they are six saturated hues from a palette that no longer
/// exists, sitting next to a generated ember scheme. Harmonising keeps the
/// distinction and drops the clash.
Color harmonize(Color design, Color primary) =>
    Color(mcu.Blend.harmonize(design.toARGB32(), primary.toARGB32()));

/// Subject colours, pulled toward the seed's hue.
///
/// The raw values are exposed as `const` so they can sit in a constant seed
/// table; anything that *renders* them should go through [harmonized] so the
/// chart matches the live theme.
class SubjectPalette {
  const SubjectPalette._();

  static const math = Color(0xFF4285F4);
  static const physics = Color(0xFF9C27B0);
  static const english = Color(0xFF4CAF50);
  static const history = Color(0xFFFF9800);
  static const chemistry = Color(0xFFE91E63);
  static const biology = Color(0xFF009688);

  static const all = <Color>[
    math,
    physics,
    english,
    history,
    chemistry,
    biology,
  ];

  static int get count => all.length;

  /// The name of each colour in [all], in the same order, for screen
  /// readers and tooltips. English source text, translated where shown.
  static const names = <String>[
    'Blue',
    'Purple',
    'Green',
    'Orange',
    'Pink',
    'Teal',
  ];

  /// [primary] is the live scheme's primary, so the set re-harmonises with the
  /// theme rather than being frozen at import time.
  static List<Color> harmonized(Color primary) => [
    for (final c in all) harmonize(c, primary),
  ];
}

/// The daily-goal ring's own gradient.
///
/// The one gradient in the app that is not generated from the scheme. The ring
/// is the product's mark — the icon is a ring, and the app's own art draws it
/// in mint and teal — so it keeps that colour in every palette rather than
/// turning ember or iris along with the rest of the screen. Light and dark are
/// a pair for the same reason every seed pair is: the luminous mint that reads
/// on a black surface washes out to nothing on a white one.
class GoalRingPalette {
  const GoalRingPalette._();

  /// Sweep order, clockwise from twelve: green, teal, pale mint at the tail.
  static const dark = <Color>[
    Color(0xFF5AF0A8),
    Color(0xFF3DEBD0),
    Color(0xFF8FEFC6),
  ];

  static const light = <Color>[
    Color(0xFF12A96B),
    Color(0xFF0E9E92),
    Color(0xFF3FBE93),
  ];

  static List<Color> forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// The sprout drawn above the readout.
  static const darkLeaf = Color(0xFF63F0AE);
  static const lightLeaf = Color(0xFF0F9E63);

  static Color leaf(Brightness brightness) =>
      brightness == Brightness.dark ? darkLeaf : lightLeaf;
}
