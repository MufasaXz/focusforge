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

  static const int maxWeeklyMinutes = 2400; // 40h weekly ceiling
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

    // Minutes gained per hour: calibrated so mid-week (Thu morning, ~74h elapsed)
    // tops out around 15-16h and grows slowly every hour from there.
    // - Fast tier (slots 0..5):    ~9.5..12.6 min/hr (~38m..50m per 4h, ~27..36h/wk)
    // - Medium tier (slots 6..13): ~5.5..8.8 min/hr  (~22m..35m per 4h, ~16..25h/wk)
    // - Steady tier (slots 14..19): ~2.5..4.8 min/hr (~10m..19m per 4h, ~7..14h/wk)
    final hourlyRates = List<double>.filled(_members.length, 7.0);
    for (var slot = 0; slot < rankedIndices.length; slot++) {
      final idx = rankedIndices[slot];
      final jitter = _hash('$week:j:${_members[idx].id}') % 100;
      if (slot == 0) {
        hourlyRates[idx] = 11.8 + (jitter % 9) / 10.0; // 11.8..12.6 min/hr
      } else if (slot <= 5) {
        hourlyRates[idx] = 9.5 + (jitter % 23) / 10.0; // 9.5..11.7 min/hr
      } else if (slot <= 13) {
        hourlyRates[idx] = 5.5 + (jitter % 34) / 10.0; // 5.5..8.8 min/hr
      } else {
        hourlyRates[idx] = 2.5 + (jitter % 24) / 10.0; // 2.5..4.8 min/hr
      }
    }

    final rows = <BoardRow>[];
    for (var i = 0; i < _members.length; i++) {
      final m = _members[i];
      final baseHourly = hourlyRates[i];

      // Small Monday starting range (15..64m) so early-week standings start low
      // and can still shift as faster profiles overtake early starters.
      final earlyHash = _hash('$week:early:${m.id}');
      final startMinutes = 15 + (earlyHash % 50); // 15m .. 64m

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
