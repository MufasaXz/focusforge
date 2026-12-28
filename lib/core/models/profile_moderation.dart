import 'package:flutter/foundation.dart';

/// Enforces username moderation, character bounds, and the 2-change / 14-day
/// cooldown shared by display names and avatars.
abstract final class ProfileModeration {
  static const int minDisplayNameLength = 2;
  static const int maxDisplayNameLength = 60;
  static const int maxChangesPerWindow = 2;
  static const Duration changeCooldown = Duration(days: 14);

  /// Whole-word terms that are inappropriate as a public display name.
  static const Set<String> _blockedWords = {
    'anal',
    'anus',
    'arse',
    'ass',
    'asshole',
    'bastard',
    'bitch',
    'bitches',
    'blowjob',
    'bollocks',
    'boner',
    'boob',
    'boobs',
    'buttplug',
    'chink',
    'clit',
    'clitoris',
    'cock',
    'cocks',
    'coon',
    'crap',
    'cum',
    'cunt',
    'dick',
    'dicks',
    'dildo',
    'dyke',
    'fag',
    'faggot',
    'fags',
    'fuck',
    'fucked',
    'fucker',
    'fucking',
    'fucks',
    'handjob',
    'hentai',
    'hoe',
    'hoes',
    'hooker',
    'incest',
    'jackoff',
    'jerkoff',
    'jizz',
    'kike',
    'kys',
    'milf',
    'molest',
    'molester',
    'motherfucker',
    'nazi',
    'nigga',
    'nigger',
    'niggers',
    'nsfw',
    'onlyfans',
    'orgasm',
    'pedophile',
    'penis',
    'piss',
    'porn',
    'porno',
    'prick',
    'pussy',
    'queef',
    'rape',
    'rapist',
    'retard',
    'retarded',
    'scrotum',
    'semen',
    'sex',
    'sexy',
    'shemale',
    'shit',
    'shits',
    'shitty',
    'slut',
    'sluts',
    'spic',
    'suckmydick',
    'testicle',
    'thot',
    'tit',
    'tits',
    'titty',
    'tranny',
    'twat',
    'vagina',
    'wank',
    'wanker',
    'wetback',
    'whore',
    'whores',
    'xxx',
  };

  /// Unambiguous severe substrings caught even when obfuscated without spaces
  /// (e.g., `f.u.c.k`, `f_u_c_k`, `sh1t`, `b1tch`).
  static const List<String> _blockedSubstrings = [
    'asshole',
    'bitch',
    'blowjob',
    'chink',
    'cocksucker',
    'cunt',
    'dickhead',
    'dildo',
    'faggot',
    'fuck',
    'handjob',
    'hentai',
    'jackoff',
    'jerkoff',
    'jizz',
    'motherfucker',
    'nigger',
    'nigga',
    'pedophil',
    'pornhub',
    'pussy',
    'rapist',
    'retard',
    'shit',
    'slut',
    'swastika',
    'twat',
    'wanker',
    'wetback',
    'whore',
  ];

  static const Map<String, String> _leetMap = {
    '0': 'o',
    '1': 'i',
    '!': 'i',
    '|': 'i',
    '3': 'e',
    '4': 'a',
    '@': 'a',
    '5': 's',
    '\$': 's',
    '7': 't',
    '+': 't',
    '8': 'b',
    '9': 'g',
  };

  static String _normalizeToken(String raw) {
    final buf = StringBuffer();
    for (final rune in raw.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      final mapped = _leetMap[ch] ?? ch;
      if (RegExp(r'[a-z]').hasMatch(mapped)) {
        buf.write(mapped);
      }
    }
    return buf.toString();
  }

  /// Collapse 3+ repeated identical letters (e.g., `fuuuuck` -> `fuuck` / `fuck`)
  /// into both single and double forms so obfuscated repeats cannot evade.
  static List<String> _variants(String alpha) {
    final single = alpha.replaceAllMapped(
      RegExp(r'(.)\1+'),
      (m) => m[1]!,
    );
    final dbl = alpha.replaceAllMapped(
      RegExp(r'(.)\1{2,}'),
      (m) => '${m[1]}${m[1]}',
    );
    return {alpha, single, dbl}.toList(growable: false);
  }

  static bool isInappropriateName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;

    // 1. Word-level check across space / punctuation delimited segments.
    final segments = trimmed.split(RegExp(r'[\s._\-/,;:]+'));
    for (final seg in segments) {
      final norm = _normalizeToken(seg);
      if (norm.isEmpty) continue;
      for (final v in _variants(norm)) {
        if (_blockedWords.contains(v)) return true;
      }
    }

    // 2. Collapsed alphanumeric check to catch spaced/dotted obfuscation.
    final collapsed = _normalizeToken(trimmed);
    for (final v in _variants(collapsed)) {
      for (final sub in _blockedSubstrings) {
        if (v.contains(sub)) return true;
      }
    }

    return false;
  }

  /// Direction overrides and control characters. They let one row reorder or
  /// break the text around it; no real name needs them. Joiners stay, since
  /// Hindi and Persian names use them.
  static final _unsafeMarks = RegExp(
    '[\\u0000-\\u001F\\u007F-\\u009F\\u2028\\u2029\\u202A-\\u202E\\u2066-\\u2069]+',
  );

  /// A display name read from another person's row, made safe to draw, or
  /// null when nothing fit to show is left.
  ///
  /// The name was checked on the phone that wrote it, but a changed app can
  /// skip that check, so it is checked again here.
  static String? fromSharedRow(Object? raw) {
    if (raw is! String) return null;
    final name = raw
        .replaceAll(_unsafeMarks, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty || isInappropriateName(name)) return null;
    if (name.length <= maxDisplayNameLength) return name;
    final kept = StringBuffer();
    for (final rune in name.runes) {
      final next = String.fromCharCode(rune);
      if (kept.length + next.length > maxDisplayNameLength) break;
      kept.write(next);
    }
    return kept.toString().trim();
  }

  /// Returns null when [raw] is a valid, appropriate display name, or a user-
  /// facing reason explaining why it cannot be saved.
  static String? validateDisplayName(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.length < minDisplayNameLength) {
      return 'Name must be at least 2 characters.';
    }
    if (trimmed.length > maxDisplayNameLength) {
      return 'Name must be 60 characters or fewer.';
    }
    if (isInappropriateName(trimmed)) {
      return 'Please choose an appropriate display name.';
    }
    return null;
  }
}

/// Sliding 14-day window allowing at most 2 changes.
abstract final class ChangeRateLimit {
  static List<int> activeWindow(List<int> timestampsMs, DateTime now) {
    final cutoff =
        now.millisecondsSinceEpoch -
        ProfileModeration.changeCooldown.inMilliseconds;
    final active = timestampsMs
        .where((ts) => ts > cutoff && ts <= now.millisecondsSinceEpoch + 60000)
        .toList()
      ..sort();
    return active;
  }

  static int remainingChanges(List<int> timestampsMs, DateTime now) {
    final active = activeWindow(timestampsMs, now);
    return (ProfileModeration.maxChangesPerWindow - active.length).clamp(
      0,
      ProfileModeration.maxChangesPerWindow,
    );
  }

  static bool canChange(List<int> timestampsMs, DateTime now) =>
      remainingChanges(timestampsMs, now) > 0;

  static DateTime? nextAllowedAt(List<int> timestampsMs, DateTime now) {
    final active = activeWindow(timestampsMs, now);
    if (active.length < ProfileModeration.maxChangesPerWindow) return null;
    final oldestBlocking =
        active[active.length - ProfileModeration.maxChangesPerWindow];
    return DateTime.fromMillisecondsSinceEpoch(
      oldestBlocking + ProfileModeration.changeCooldown.inMilliseconds,
    );
  }

  static int daysUntilNextChange(List<int> timestampsMs, DateTime now) {
    final next = nextAllowedAt(timestampsMs, now);
    if (next == null) return 0;
    final diff = next.difference(now);
    if (diff.isNegative || diff == Duration.zero) return 0;
    return (diff.inHours / 24).ceil().clamp(1, 14);
  }

  static List<int> recordChange(List<int> timestampsMs, DateTime now) {
    final active = activeWindow(timestampsMs, now);
    final updated = [...active, now.millisecondsSinceEpoch];
    if (updated.length > ProfileModeration.maxChangesPerWindow) {
      return List.unmodifiable(
        updated.sublist(updated.length - ProfileModeration.maxChangesPerWindow),
      );
    }
    return List.unmodifiable(updated);
  }
}

@immutable
class ProfileRestrictionException implements Exception {
  const ProfileRestrictionException(
    this.message, {
    this.isCooldown = false,
    this.daysLeft = 0,
  });

  final String message;
  final bool isCooldown;
  final int daysLeft;

  @override
  String toString() => message;
}
