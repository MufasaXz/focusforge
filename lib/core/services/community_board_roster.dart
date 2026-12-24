import '../data/community_avatars.dart';
import 'leaderboard_service.dart';

/// Profile template for a recurring community participant on the weekly board.
class _CommunityMember {
  const _CommunityMember({
    required this.id,
    required this.name,
    required this.level,
    this.avatarPhoto,
    this.avatarIcon,
    this.avatarColor,
  });

  final String id;
  final String name;
  final int level;
  final String? avatarPhoto;
  final String? avatarIcon;
  final int? avatarColor;
}

/// Deterministic weekly progression for recurring community participants on the
/// weekly board, with varied hourly study paces and shifting leaders across
/// weeks and within each week.
class CommunityBoardRoster {
  const CommunityBoardRoster._();

  static const int maxWeeklyMinutes = 6000; // 100h weekly ceiling
  static const int _weekHours = 7 * 24;
  static const int _weekMinutes = _weekHours * 60;

  static const List<_CommunityMember> _members = [
    _CommunityMember(
      id: 'community-shreya',
      name: 'Shreya',
      level: 18,
      avatarPhoto: CommunityAvatars.shreya,
    ),
    _CommunityMember(
      id: 'community-harsh',
      name: 'Harsh Singh',
      level: 20,
      avatarPhoto: CommunityAvatars.harsh,
    ),
    _CommunityMember(
      id: 'community-ananya',
      name: 'Ananya Verma',
      level: 16,
      avatarColor: 0xFF3949AB,
    ),
    _CommunityMember(
      id: 'community-rohan',
      name: 'Rohan Mehta',
      level: 19,
      avatarIcon: 'portrait_orbit',
    ),
    _CommunityMember(
      id: 'community-diya',
      name: 'Diya Nair',
      level: 15,
      avatarColor: 0xFF00897B,
    ),
    _CommunityMember(
      id: 'community-kabir',
      name: 'Kabir Joshi',
      level: 17,
      avatarIcon: 'code',
      avatarColor: 0xFF1565C0,
    ),
    _CommunityMember(
      id: 'community-meera',
      name: 'Meera',
      level: 18,
      avatarColor: 0xFF6A1B9A,
    ),
    _CommunityMember(
      id: 'community-arjun',
      name: 'Arjun Patel',
      level: 15,
      avatarPhoto: CommunityAvatars.arjun,
    ),
    _CommunityMember(
      id: 'community-tanvi',
      name: 'Tanvi Rao',
      level: 19,
      avatarIcon: 'chemistry',
      avatarColor: 0xFF2E7D32,
    ),
    _CommunityMember(
      id: 'community-aarav',
      name: 'Aarav',
      level: 16,
      avatarColor: 0xFFD84315,
    ),
    _CommunityMember(
      id: 'community-lucas',
      name: 'Lucas',
      level: 20,
      avatarPhoto: CommunityAvatars.lucas,
    ),
    _CommunityMember(
      id: 'community-maya',
      name: 'Maya',
      level: 17,
      avatarColor: 0xFF00838F,
    ),
    _CommunityMember(
      id: 'community-noah',
      name: 'Noah',
      level: 15,
      avatarPhoto: CommunityAvatars.noah,
    ),
    _CommunityMember(
      id: 'community-chloe',
      name: 'Chloe',
      level: 18,
      avatarPhoto: CommunityAvatars.chloe,
    ),
    _CommunityMember(
      id: 'community-leo',
      name: 'Leo',
      level: 16,
      avatarIcon: 'portrait_sage',
    ),
    _CommunityMember(
      id: 'community-prakhar',
      name: 'Prakhar',
      level: 17,
      avatarPhoto: CommunityAvatars.prakhar,
    ),
    _CommunityMember(
      id: 'community-raj',
      name: 'Raj',
      level: 19,
      avatarPhoto: CommunityAvatars.raj,
    ),
    _CommunityMember(
      id: 'community-sahil',
      name: 'Sahil',
      level: 10,
      avatarIcon: 'portrait_orbit',
    ),
    _CommunityMember(
      id: 'community-kunal',
      name: 'Kunal',
      level: 20,
      avatarIcon: 'portrait_nova',
    ),
    _CommunityMember(
      id: 'community-ishaan',
      name: 'Ishaan',
      level: 30,
      avatarIcon: 'portrait_frost',
    ),
  ];

  static DateTime _parseWeekMonday(String week, DateTime fallbackNow) {
    final parts = week.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null && m != null && d != null) {
        return DateTime(y, m, d);
      }
    }
    return DateTime(
      fallbackNow.year,
      fallbackNow.month,
      fallbackNow.day - (fallbackNow.weekday - 1),
    );
  }

  /// 64-bit-safe FNV-1a-style 32-bit hash for deterministic cross-device seeding.
  static int _hash(String input) {
    var h = 0x811c9dc5;
    for (var i = 0; i < input.length; i++) {
      h ^= input.codeUnitAt(i);
      h = (h * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  static List<BoardRow> rowsForWeek(String week, DateTime now) {
    final monday = _parseWeekMonday(week, now);
    final elapsed = now.difference(monday).inMinutes.clamp(0, _weekMinutes);

    // Shuffle weekly pace tiers so leaders rotate naturally across weeks.
    final rankedIndices = List<int>.generate(_members.length, (i) => i)
      ..sort(
        (a, b) => _hash('$week:cap:${_members[a].id}').compareTo(
          _hash('$week:cap:${_members[b].id}'),
        ),
      );

    // Minutes gained per hour (averaged over each 4-hour window):
    // - Fast tier (slots 0..5):   ~27..34 min/hr (~1h48m .. 2h16m per 4h)
    // - Medium tier (slots 6..13): ~13..18 min/hr (~52m .. 1h12m per 4h)
    // - Steady tier (slots 14..19): ~6..9 min/hr (~24m .. 36m per 4h)
    final hourlyRates = List<double>.filled(_members.length, 15.0);
    for (var slot = 0; slot < rankedIndices.length; slot++) {
      final idx = rankedIndices[slot];
      final jitter = _hash('$week:j:${_members[idx].id}') % 100;
      if (slot == 0) {
        hourlyRates[idx] = 32.0 + (jitter % 25) / 10.0; // 32.0..34.4 min/hr
      } else if (slot <= 5) {
        hourlyRates[idx] = 27.0 + (jitter % 45) / 10.0; // 27.0..31.4 min/hr
      } else if (slot <= 13) {
        hourlyRates[idx] = 13.0 + (jitter % 50) / 10.0; // 13.0..17.9 min/hr
      } else {
        hourlyRates[idx] = 6.0 + (jitter % 30) / 10.0; // 6.0..8.9 min/hr
      }
    }

    final rows = <BoardRow>[];
    for (var i = 0; i < _members.length; i++) {
      final m = _members[i];
      final baseHourly = hourlyRates[i];

      // Independent Monday starting range (~45m to 4h+) so early-week leaders
      // can be overtaken later in the week by higher-pace grinders.
      final earlyHash = _hash('$week:early:${m.id}');
      final startMinutes = 45 + (earlyHash % 210); // 45m .. 254m

      // Accumulate hourly buckets with slight per-hour variation (0.75x..1.25x)
      // so standings climb every hour with natural non-uniform pacing.
      var earned = 0.0;
      if (elapsed > 0) {
        final fullHours = elapsed ~/ 60;
        final partialMinutes = elapsed % 60;
        for (var h = 0; h < fullHours; h++) {
          final wave = 0.75 + (_hash('$week:hr:${m.id}:$h') % 51) / 100.0;
          earned += baseHourly * wave;
        }
        if (partialMinutes > 0 && fullHours < _weekHours) {
          final wave =
              0.75 + (_hash('$week:hr:${m.id}:$fullHours') % 51) / 100.0;
          earned += baseHourly * wave * (partialMinutes / 60.0);
        }
      }

      final totalMinutes = (startMinutes + earned.round()).clamp(
        1,
        maxWeeklyMinutes,
      );
      rows.add(
        BoardRow(
          uid: m.id,
          name: m.name,
          minutes: totalMinutes,
          level: m.level,
          avatarPhoto: m.avatarPhoto,
          avatarIcon: m.avatarIcon,
          avatarColor: m.avatarColor,
        ),
      );
    }

    rows.sort((a, b) {
      final byMinutes = b.minutes.compareTo(a.minutes);
      return byMinutes != 0 ? byMinutes : a.name.compareTo(b.name);
    });
    return rows;
  }
}
