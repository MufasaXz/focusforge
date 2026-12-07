import 'package:flutter/material.dart';

import '../services/profile_photo.dart';

/// How the app decides between the light and dark glass themes.
///
/// `system` follows the platform; the other two pin it. Stored by name so the
/// persisted value survives reordering of this enum.
enum ThemePreference {
  light('Day', Icons.light_mode_rounded, ThemeMode.light),
  system('System', Icons.brightness_auto_rounded, ThemeMode.system),
  dark('Dark', Icons.dark_mode_rounded, ThemeMode.dark);

  const ThemePreference(this.label, this.icon, this.mode);

  final String label;
  final IconData icon;
  final ThemeMode mode;

  /// The two the picker offers. `system` is kept only so an old stored value
  /// still parses; it now reads as [dark].
  static const choices = [light, dark];

  /// The stored preference, or [ThemePreference.dark] when there is none.
  ///
  /// Dark (true black) is the app's look by default. A stored `system` from
  /// an older build, or an unreadable value, lands there too; a stored `light`
  /// keeps the user's choice.
  static ThemePreference fromName(String? name) =>
      name == ThemePreference.light.name ? light : dark;
}

/// A named seed pair the whole palette derives from.
///
/// One seed generates the palette — but not the *same* seed in both
/// brightnesses. A colour that reads as a confident brand hue on white turns
/// muddy on a near-black surface, because M3 has to desaturate it to keep
/// contrast; a second, brighter seed for dark is the fix, rather than a second
/// hand-tuned palette. Each theme therefore uses its own seed in the pair.
///
/// The values live here rather than in the theme file because a palette is a
/// *preference* — it is stored by name and rebuilt on launch — and the theme
/// file should stay a pure function of what it is handed.
enum AppPalette {
  parchment('Parchment', Color(0xFFD9541E), Color(0xFFD9B98A)),
  ember('Ember', Color(0xFFE8672A), Color(0xFFFF8A50)),
  tide('Tide', Color(0xFF1B6FD6), Color(0xFF6FA8FF)),
  grove('Grove', Color(0xFF2E7D4F), Color(0xFF6FD39A)),
  iris('Iris', Color(0xFF6A4BC7), Color(0xFFB49BFF)),
  rose('Rose', Color(0xFFC2185B), Color(0xFFFF8FB1)),
  slate('Slate', Color(0xFF4A5568), Color(0xFF9AA7BD));

  const AppPalette(this.label, this.lightSeed, this.darkSeed);

  final String label;
  final Color lightSeed;
  final Color darkSeed;

  Color seedFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkSeed : lightSeed;

  /// The palettes the picker offers. Ember stays defined because Pip's own
  /// orange is derived from it; Ember, Iris and Slate are no longer choices.
  static const choices = [parchment, tide, grove, rose];

  /// The stored palette, or [AppPalette.parchment] when there is none or it is
  /// no longer offered — the same fallback a cold install gets.
  static AppPalette fromName(String? name) => choices.firstWhere(
    (v) => v.name == name,
    orElse: () => AppPalette.parchment,
  );
}

/// The longest display name the weekly board and a group row accept; the
/// Firestore rules refuse a longer one.
const maxSharedNameLength = 60;

/// [name] trimmed and cut to [maxSharedNameLength].
///
/// A name the user types is already capped by its field, but one filled in
/// from a Google account or an email address is not, and the rules refuse
/// the whole row for it. The cut falls between characters, never inside a
/// surrogate pair, so an emoji at the limit is dropped rather than halved.
String cappedDisplayName(String name) {
  final trimmed = name.trim();
  if (trimmed.length <= maxSharedNameLength) return trimmed;
  final kept = StringBuffer();
  for (final rune in trimmed.runes) {
    final next = String.fromCharCode(rune);
    if (kept.length + next.length > maxSharedNameLength) break;
    kept.write(next);
  }
  return kept.toString().trim();
}

/// How the focus timer draws the time that is left.
///
/// A display preference, not a theme: it changes one widget on one screen, and
/// it is stored by name for the same reason the palette is — the value has to
/// survive reordering of this enum. `retro` is the fallback for a stored
/// value this build cannot read, including a face that has since been retired.
enum ClockFace {
  retro(
    'Retro',
    'A studio dial with a live countdown',
    Icons.timelapse_rounded,
  ),
  flip('Flip', 'Split-flap cards', Icons.view_agenda_rounded),
  segments('Segments', 'Seven-segment display', Icons.bar_chart_rounded),
  minimal('Minimal', 'Thin figures and a rule', Icons.remove_rounded),
  analog('Analog', 'Hour, minute and second hands', Icons.access_time_rounded),
  serif(
    'Serif',
    'Typeset figures in the dial serif',
    Icons.text_fields_rounded,
  );

  const ClockFace(this.label, this.blurb, this.icon);

  final String label;
  final String blurb;
  final IconData icon;

  static ClockFace fromName(String? name) =>
      values.firstWhere((v) => v.name == name, orElse: () => ClockFace.retro);
}

/// Everything the appearance section can change, in one value.
///
/// The three settings travel together — the root widget needs all of them to
/// build a theme, and the appearance card edits all of them — so they are one
/// notifier rather than three that would each have to be read at the root.
class ThemeSettings {
  const ThemeSettings({
    this.mode = ThemePreference.dark,
    this.palette = AppPalette.parchment,
    this.amoled = defaultAmoled,
  });

  /// Dark is always true black; there is no longer a switch for it.
  static const defaultAmoled = true;

  final ThemePreference mode;
  final AppPalette palette;

  /// True black in dark mode. No effect while the app is light: it is a
  /// property of the dark scheme, not a third theme.
  final bool amoled;

  ThemeSettings copyWith({
    ThemePreference? mode,
    AppPalette? palette,
    bool? amoled,
  }) => ThemeSettings(
    mode: mode ?? this.mode,
    palette: palette ?? this.palette,
    amoled: amoled ?? this.amoled,
  );
}

/// A starting preference; it never enables blocking or changes a running timer.
enum FocusIntention {
  consistency(
    'Build a habit',
    'Start with manageable blocks and a daily goal you can repeat.',
    Icons.eco_outlined,
    25,
    'Try one focused block first. Every completed session counts toward your goal.',
  ),
  distractions(
    'Fewer distractions',
    'Keep useful apps close and give distracting feeds a pause.',
    Icons.notifications_off_outlined,
    25,
    'Choose apps or Shorts to block in Shield. Accessibility is requested only when you enable blocking.',
  ),
  deepWork(
    'Go deeper',
    'Make room for longer stretches of study or uninterrupted work.',
    Icons.psychology_outlined,
    50,
    'Give one subject your full attention, then take the break in your plan.',
  );

  const FocusIntention(
    this.label,
    this.description,
    this.icon,
    this.blockMinutes,
    this.tip,
  );
  final String label;
  final String description;
  final IconData icon;
  final int blockMinutes;
  final String tip;

  static FocusIntention fromName(Object? name) => values.firstWhere(
    (value) => value.name == name,
    orElse: () => FocusIntention.consistency,
  );
}

/// The signed-in (or local-only) account.
@immutable
class UserProfile {
  const UserProfile({
    this.uid = '',
    this.displayName = '',
    this.focusIntention = FocusIntention.consistency,
    this.timezone = 'UTC',
    this.onboardingComplete = false,
    this.isAnonymous = true,
    this.avatarIcon,
    this.avatarColor,
    this.avatarPhoto,
    this.dailyGoalMinutes = 180,
    this.createdAt,
    this.nameChangeHistory = const <int>[],
    this.avatarChangeHistory = const <int>[],
  });

  final String uid;
  final String displayName;
  final FocusIntention focusIntention;
  final String timezone;
  final bool onboardingComplete;

  /// True while the user has not linked a real account. Anonymous users get
  /// everything except study groups and the leaderboard.
  final bool isAnonymous;

  /// The glyph on the avatar, as an `AppIcons` name, or null for initials.
  ///
  final String? avatarIcon;
  final String? avatarPhoto;

  /// The avatar's colour as ARGB, or null to follow the theme's primary
  /// container. Stored as an int rather than a palette name so a colour the
  /// user picked once does not move when they change palette.
  final int? avatarColor;

  final int dailyGoalMinutes;
  final DateTime? createdAt;

  /// Epoch-millisecond timestamps of recent display-name and avatar edits
  /// used to enforce the 2-change / 14-day cooldown.
  final List<int> nameChangeHistory;
  final List<int> avatarChangeHistory;

  /// The name to greet the user by, or `''` when they never set one.
  ///
  /// Empty rather than a stand-in like "there": the caller decides whether to
  /// drop the name or substitute something, and only it knows the sentence.
  String get firstName {
    final n = displayName.trim();
    if (n.isEmpty) return '';
    final space = n.indexOf(' ');
    return space > 0 ? n.substring(0, space) : n;
  }

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    // Empty, not a placeholder: the avatar draws a person icon instead.
    if (displayName.trim().isEmpty) return '';
    if (parts.length == 1) {
      return parts.first.characters.take(1).toString().toUpperCase();
    }
    return (parts.first.characters.take(1).toString() +
            parts.last.characters.take(1).toString())
        .toUpperCase();
  }

  UserProfile copyWith({
    String? uid,
    String? displayName,
    FocusIntention? focusIntention,
    String? timezone,
    bool? onboardingComplete,
    bool? isAnonymous,
    String? avatarIcon,
    int? avatarColor,
    String? avatarPhoto,
    bool clearPhoto = false,
    int? dailyGoalMinutes,
    bool clearAvatar = false,
    bool clearAvatarColor = false,
    DateTime? createdAt,
    List<int>? nameChangeHistory,
    List<int>? avatarChangeHistory,
  }) => UserProfile(
    uid: uid ?? this.uid,
    displayName: displayName ?? this.displayName,
    focusIntention: focusIntention ?? this.focusIntention,
    timezone: timezone ?? this.timezone,
    onboardingComplete: onboardingComplete ?? this.onboardingComplete,
    isAnonymous: isAnonymous ?? this.isAnonymous,
    // A null icon means "use my initials", which is a real choice rather
    // than a missing value — so clearing it has to be asked for
    // explicitly, or `copyWith` could never take the glyph away.
    avatarIcon: clearAvatar ? null : (avatarIcon ?? this.avatarIcon),
    avatarColor: clearAvatarColor ? null : avatarColor ?? this.avatarColor,
    avatarPhoto: clearPhoto ? null : avatarPhoto ?? this.avatarPhoto,
    dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
    createdAt: createdAt ?? this.createdAt,
    nameChangeHistory: nameChangeHistory ?? this.nameChangeHistory,
    avatarChangeHistory: avatarChangeHistory ?? this.avatarChangeHistory,
  );

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'displayName': displayName,
    'focusIntention': focusIntention.name,
    'timezone': timezone,
    'onboardingComplete': onboardingComplete,
    'isAnonymous': isAnonymous,
    'avatarIcon': avatarIcon,
    'avatarColor': avatarColor,
    if (avatarPhoto != null) 'avatarPhoto': avatarPhoto,
    'dailyGoalMinutes': dailyGoalMinutes,
    'createdAt': createdAt?.millisecondsSinceEpoch,
    if (nameChangeHistory.isNotEmpty) 'nameChangeHistory': nameChangeHistory,
    if (avatarChangeHistory.isNotEmpty)
      'avatarChangeHistory': avatarChangeHistory,
  };

  // Every field is guarded rather than cast: this runs inside bootstrap, where
  // one malformed entry must not abort the launch.
  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
    uid: _stringOr(j['uid'], ''),
    displayName: _stringOr(j['displayName'], ''),
    focusIntention: FocusIntention.fromName(j['focusIntention']),
    timezone: _stringOr(j['timezone'], 'UTC'),
    onboardingComplete: _boolOr(j['onboardingComplete'], false),
    isAnonymous: _boolOr(j['isAnonymous'], true),
    avatarIcon: j['avatarIcon'] is String ? j['avatarIcon'] as String : null,
    avatarColor: j['avatarColor'] is int ? j['avatarColor'] as int : null,
    avatarPhoto: ProfilePhoto.valid(j['avatarPhoto']),
    dailyGoalMinutes: _intOr(j['dailyGoalMinutes'], 180),
    createdAt: _dateOrNull(j['createdAt']),
    nameChangeHistory: _intList(j['nameChangeHistory']),
    avatarChangeHistory: _intList(j['avatarChangeHistory']),
  );
}

// -- Persisted-JSON readers --------------------------------------------------
//
// The profile and the stats are decoded during bootstrap, before the first
// frame, and the stats also arrive from a cloud backup. These read one field
// without ever throwing. `jsonDecode('1e999')` yields infinity, and `toInt`
// throws on a non-finite double, so finiteness is part of "readable".

int _intOr(Object? value, int fallback) =>
    value is num && value.isFinite ? value.toInt() : fallback;

String _stringOr(Object? value, String fallback) =>
    value is String ? value : fallback;

bool _boolOr(Object? value, bool fallback) => value is bool ? value : fallback;

List<String> _strings(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

List<int> _intList(Object? value) => value is List
    ? value
          .whereType<num>()
          .where((n) => n.isFinite && n > 0)
          .map((n) => n.toInt())
          .toList(growable: false)
    : const [];

DateTime? _dateOrNull(Object? value) {
  if (value is! num || !value.isFinite) return null;
  try {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  } on ArgumentError {
    // Outside the range DateTime can represent: treat it as unknown.
    return null;
  }
}

/// Totals and level — everything the Profile hero card needs.
///
/// There is no streak field here on purpose. A streak is a fact about dates,
/// and this aggregate carries none; it is derived from the session log by
/// `currentStreakProvider` instead. The fields that used to sit here had no
/// writer in the session path, so they read as a permanent zero.
@immutable
class GamificationStats {
  const GamificationStats({
    this.xp = 0,
    this.level = 1,
    this.totalFocusHours = 0,
    this.totalSessions = 0,
    this.badges = const <String>[],
    this.creditedSessionIds = const <String>[],
  });

  final int xp;
  final int level;
  final double totalFocusHours;
  final int totalSessions;
  final List<String> badges;
  final List<String> creditedSessionIds;

  static const maxLevel = 50;

  bool get isMaxLevel => level >= maxLevel;

  /// One XP is one focused minute: quick starts, then a growing commitment.
  int get xpForNext {
    if (level <= 5) return 25 + (level - 1) * 15;
    if (level <= 10) return 120 + (level - 6) * 30;
    final step = level - 11;
    return 300 + step * 50 + step * (step + 1) * 5;
  }

  double get levelProgress => isMaxLevel ? 1 : (xp / xpForNext).clamp(0.0, 1.0);

  GamificationStats copyWith({
    int? xp,
    int? level,
    double? totalFocusHours,
    int? totalSessions,
    List<String>? badges,
    List<String>? creditedSessionIds,
  }) => GamificationStats(
    xp: xp ?? this.xp,
    level: level ?? this.level,
    totalFocusHours: totalFocusHours ?? this.totalFocusHours,
    totalSessions: totalSessions ?? this.totalSessions,
    badges: badges ?? this.badges,
    creditedSessionIds: creditedSessionIds ?? this.creditedSessionIds,
  );

  /// Adds XP and rolls the level over as many times as the total allows.
  GamificationStats withXp(int delta) {
    var next = copyWith(
      xp: xp + delta < 0 ? 0 : xp + delta,
      level: level.clamp(1, maxLevel),
    );
    while (!next.isMaxLevel && next.xp >= next.xpForNext) {
      next = next.copyWith(xp: next.xp - next.xpForNext, level: next.level + 1);
    }
    return next;
  }

  Map<String, dynamic> toJson() => {
    'xp': xp,
    'level': level,
    'totalFocusHours': totalFocusHours,
    'totalSessions': totalSessions,
    'badges': badges,
    'creditedSessionIds': creditedSessionIds,
  };

  factory GamificationStats.fromJson(Map<String, dynamic> j) =>
      GamificationStats(
        xp: _intOr(j['xp'], 0),
        level: _intOr(j['level'], 1),
        totalFocusHours:
            j['totalFocusHours'] is num &&
                (j['totalFocusHours'] as num).isFinite
            ? (j['totalFocusHours'] as num).toDouble()
            : 0,
        totalSessions: _intOr(j['totalSessions'], 0),
        badges: _strings(j['badges']),
        creditedSessionIds: _strings(j['creditedSessionIds']),
      ).withXp(0);
}
