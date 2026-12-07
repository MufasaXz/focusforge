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

/// Deterministic weekly progression for starter community participants so the
/// weekly leaderboard shows natural, slowly growing activity under 10 hours
/// per week with shifting leaders across weeks and within each week.
class CommunityBoardRoster {
  const CommunityBoardRoster._();

  static const int maxWeeklyMinutes = 585; // 9h 45m (< 10h)
  static const int _weekMinutes = 7 * 24 * 60;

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

    // Order participants differently each week so anyone can rise to the top.
    final rankedIndices = List<int>.generate(_members.length, (i) => i)
      ..sort(
        (a, b) => _hash('$week:cap:${_members[a].id}').compareTo(
          _hash('$week:cap:${_members[b].id}'),
        ),
      );

    final weeklyCaps = List<int>.filled(_members.length, 240);
    for (var slot = 0; slot < rankedIndices.length; slot++) {
      final idx = rankedIndices[slot];
      final jitter = _hash('$week:j:${_members[idx].id}') % 25;
      if (slot == 0) {
        weeklyCaps[idx] = 550 + (jitter % 36); // 550..585m (< 10h)
      } else if (slot <= 2) {
        weeklyCaps[idx] = 480 + (jitter % 55); // 480..534m
      } else if (slot <= 6) {
        weeklyCaps[idx] = 340 + slot * 14 + jitter; // ~380..450m
      } else if (slot <= 11) {
        weeklyCaps[idx] = 225 + (slot - 7) * 18 + jitter; // ~225..320m
      } else {
        weeklyCaps[idx] = 140 + (slot - 12) * 18 + (jitter % 20); // ~140..200m
      }
      if (weeklyCaps[idx] > maxWeeklyMinutes) {
        weeklyCaps[idx] = maxWeeklyMinutes;
      }
    }

    final rows = <BoardRow>[];
    for (var i = 0; i < _members.length; i++) {
      final m = _members[i];
      final cap = weeklyCaps[i];

      // Independent Monday starting range (~50m to 4h+) so early-week standings
      // can be overtaken later in the week by slow starters with higher caps.
      final earlyHash = _hash('$week:early:${m.id}');
      final rawStart = 45 + (earlyHash % 200); // 45m .. 244m (~0.75h .. 4.1h)
      final startMinutes = rawStart.clamp(40, (cap * 0.65).round());
      final growth = (cap - startMinutes).clamp(0, maxWeeklyMinutes);

      // Partition growth across 36 scheduled focus sessions spaced through the
      // week (~every 3-4h across days). Active sessions accrue minute-by-minute.
      const blocks = 36;
      var earnedGrowth = 0;
      if (growth > 0 && elapsed > 0) {
        final slotSpan = (_weekMinutes - 120) ~/ blocks;
        var completedProgress = 0.0;
        for (var b = 0; b < blocks; b++) {
          final jitter = _hash('$week:blk:${m.id}:$b') % (slotSpan - 45).clamp(1, slotSpan);
          final sessionStart = 15 + b * slotSpan + jitter;
          final sessionLen = 25 + (_hash('$week:len:${m.id}:$b') % 26); // 25..50m
          if (elapsed >= sessionStart) {
            final ratio = ((elapsed - sessionStart) / sessionLen).clamp(0.0, 1.0);
            completedProgress += ratio;
          }
        }
        final bias = ((_hash('$week:pace:${m.id}') % 5) - 2) * 0.08;
        final frac = (completedProgress / blocks).clamp(0.0, 1.0);
        final curved = (frac + bias * frac * (1 - frac)).clamp(0.0, 1.0);
        earnedGrowth = (growth * curved).round();
      }

      final totalMinutes = (startMinutes + earnedGrowth).clamp(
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
