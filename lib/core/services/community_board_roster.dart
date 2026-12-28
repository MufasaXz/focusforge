import 'dart:math' as math;

import '../data/community_avatars.dart';
import 'leaderboard_service.dart';

/// One profile the generated rows are drawn from.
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

/// The generated part of the weekly board: a cast of profiles whose week is
/// worked out from the date alone, so every phone draws the same standings
/// with nothing stored or sent.
///
/// Each profile studies in blocks at the hours that suit it, and its time
/// moves when a block ends. How hard anyone works is drawn afresh each week,
/// so nobody owns the top or the bottom. The week opens with three or four
/// names, and the rest arrive over the days that follow.
class CommunityBoardRoster {
  const CommunityBoardRoster._();

  /// More than anyone keeps up: eight hours a day, every day.
  static const int maxWeeklyMinutes = 3360;
  static const int _day = 24 * 60;

  /// How many join over a whole week, from a quiet one to a busy one.
  static const int minWeekSize = 18;
  static const int maxWeekSize = 30;

  /// When each kind of student is at a desk: first and last minute of the day.
  static const _hours = [
    (300, 1260), // up before the sun
    (480, 1290), // the school day
    (660, 1410), // afternoons and evenings
    (720, 1435), // late nights
    (420, 1380), // whenever there is time
  ];

  static const _blocks = [25, 25, 30, 45, 50, 60, 90];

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
    _CommunityMember(
      id: 'community-aditi',
      name: 'Aditi Kulkarni',
      level: 14,
      avatarIcon: 'biology',
      avatarColor: 0xFF00796B,
    ),
    _CommunityMember(
      id: 'community-vikram',
      name: 'Vikram',
      level: 22,
      avatarIcon: 'physics',
      avatarColor: 0xFF283593,
    ),
    _CommunityMember(
      id: 'community-nisha',
      name: 'Nisha Gupta',
      level: 12,
      avatarColor: 0xFFAD1457,
    ),
    _CommunityMember(
      id: 'community-yash',
      name: 'Yash',
      level: 18,
      avatarIcon: 'portrait_sage',
    ),
    _CommunityMember(
      id: 'community-ira',
      name: 'Ira Banerjee',
      level: 16,
      avatarIcon: 'writing',
      avatarColor: 0xFF5D4037,
    ),
    _CommunityMember(
      id: 'community-dev',
      name: 'Dev Malhotra',
      level: 21,
      avatarIcon: 'portrait_nova',
    ),
    _CommunityMember(
      id: 'community-sana',
      name: 'Sana Khan',
      level: 13,
      avatarColor: 0xFF4527A0,
    ),
    _CommunityMember(
      id: 'community-aryan',
      name: 'Aryan',
      level: 17,
      avatarIcon: 'math',
      avatarColor: 0xFF1565C0,
    ),
    _CommunityMember(
      id: 'community-pooja',
      name: 'Pooja Reddy',
      level: 19,
      avatarIcon: 'book',
      avatarColor: 0xFF6A1B9A,
    ),
    _CommunityMember(
      id: 'community-karthik',
      name: 'Karthik',
      level: 23,
      avatarIcon: 'code',
      avatarColor: 0xFF37474F,
    ),
    _CommunityMember(
      id: 'community-riya',
      name: 'Riya',
      level: 11,
      avatarIcon: 'portrait_orbit',
    ),
    _CommunityMember(
      id: 'community-manav',
      name: 'Manav Shah',
      level: 15,
      avatarColor: 0xFF2E7D32,
    ),
    _CommunityMember(
      id: 'community-zoya',
      name: 'Zoya',
      level: 18,
      avatarIcon: 'art',
      avatarColor: 0xFFC2185B,
    ),
    _CommunityMember(
      id: 'community-nikhil',
      name: 'Nikhil Jain',
      level: 20,
      avatarIcon: 'history',
      avatarColor: 0xFF8D6E63,
    ),
    _CommunityMember(
      id: 'community-simran',
      name: 'Simran Kaur',
      level: 16,
      avatarIcon: 'portrait_sage',
    ),
    _CommunityMember(
      id: 'community-omkar',
      name: 'Omkar',
      level: 12,
      avatarColor: 0xFFEF6C00,
    ),
    _CommunityMember(
      id: 'community-emma',
      name: 'Emma',
      level: 17,
      avatarIcon: 'english',
      avatarColor: 0xFF00838F,
    ),
    _CommunityMember(
      id: 'community-ethan',
      name: 'Ethan',
      level: 14,
      avatarIcon: 'portrait_orbit',
    ),
    _CommunityMember(
      id: 'community-sofia',
      name: 'Sofia',
      level: 21,
      avatarIcon: 'star',
      avatarColor: 0xFF558B2F,
    ),
    _CommunityMember(
      id: 'community-tanmay',
      name: 'Tanmay',
      level: 13,
      avatarIcon: 'school',
      avatarColor: 0xFF455A64,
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

  /// 32-bit FNV-1a with a final mix, so nearby keys land far apart.
  static int _hash(String input) {
    var h = 0x811c9dc5;
    for (var i = 0; i < input.length; i++) {
      h ^= input.codeUnitAt(i);
      h = (h * 0x01000193) & 0x7fffffff;
    }
    h ^= h >> 15;
    h = (h * 0x2c1b3c6d) & 0x7fffffff;
    return h ^ (h >> 12);
  }

  /// A steady number from 0 up to 1 for [key].
  static double _unit(String key) => (_hash(key) % 10007) / 10007;

  static double _between(double low, double high, double at) =>
      low + (high - low) * at;

  /// The minute of the week at which the profile in place [i] sits down for
  /// the first time.
  static int _joinMinute(String week, int i, int openers, int size) {
    final jitter = _hash('$week:join:$i');
    if (i < openers) {
      // Awake when the week turns over, and one very early riser.
      return const [0, 20, 45, 330][i] + jitter % 15;
    }
    // Waking hours only, a few each day, the last by Saturday.
    const wake = 360;
    const awake = 990;
    final share = (i - openers + 1) / (size - openers);
    final at =
        (math.pow(share, 1.25) * 5.2 * awake).round() + jitter % 60 - 30;
    final minute = math.max(0, at);
    return minute ~/ awake * _day + wake + minute % awake;
  }

  /// Minutes of study [id] aims for on an ordinary day of [week].
  static double _pace(String week, String id) {
    final draw = _unit('$week:pace:$id');
    final within = _unit('$week:within:$id');
    if (draw < .07) return _between(340, 430, within); // a huge week
    if (draw < .27) return _between(210, 310, within);
    if (draw < .62) return _between(115, 205, within);
    if (draw < .87) return _between(50, 110, within);
    return _between(20, 45, within); // barely there
  }

  /// What [id] has logged by [elapsed] minutes into [week], having started at
  /// minute [join].
  static int _minutesBy(String week, String id, int join, int elapsed) {
    final pace = _pace(week, id);
    // Some start strong and fade, others finish with a sprint.
    final drift = _between(-.45, .45, _unit('$week:drift:$id'));
    final weekend = _between(.65, 1.45, _unit('$week:weekend:$id'));
    final (opens, closes) = _hours[_hash('hours:$id') % _hours.length];
    final firstDay = join ~/ _day;
    var total = 0;

    for (var day = firstDay; day < 7 && day * _day < elapsed; day++) {
      final key = '$week:$day:$id';
      var from = opens;
      var share = 1.0;
      if (day == firstDay) {
        final first = 15 + _hash('$key:first') % 21;
        final end = join % _day + first;
        if (day * _day + end <= elapsed) total += first;
        from = math.max(opens, end + 20);
        share = (closes - from) / (closes - opens);
      }
      final mood = _unit('$key:mood');
      final form = day != firstDay && mood < .1
          ? 0.0 // a day off
          : mood > .92
          ? 1.6 // a day that ran away with them
          : .65 + mood * .75;
      final room = closes - from;
      final aim = math.min(
        pace *
            form *
            share *
            (1 + drift * (day - 3) / 3) *
            (day >= 5 ? weekend : 1),
        room * .8,
      );
      if (room <= 0 || aim < 15) continue;

      final blocks = <int>[];
      var planned = 0;
      while (aim - planned >= 12) {
        final length = math.min(
          _blocks[_hash('$key:len:${blocks.length}') % _blocks.length],
          (aim - planned).ceil(),
        );
        blocks.add(length);
        planned += length;
      }

      // The breaks around the blocks share out whatever time is left.
      final breaks = [
        for (var i = 0; i <= blocks.length; i++) .25 + _unit('$key:gap:$i'),
      ];
      final spread = breaks.fold(0.0, (sum, b) => sum + b);
      var at = from.toDouble();
      for (final (i, length) in blocks.indexed) {
        at += (room - planned) * breaks[i] / spread + length;
        if (day * _day + at > elapsed) break;
        total += length;
      }
    }
    return math.min(total, maxWeeklyMinutes);
  }

  /// The generated rows of [week] as they stand at [now], best first.
  static List<BoardRow> rowsForWeek(String week, DateTime now) {
    final monday = _parseWeekMonday(week, now);
    // Counted on the calendar: a week with a clock change is still 7 days.
    final elapsed =
        (DateTime.utc(now.year, now.month, now.day)
                    .difference(
                      DateTime.utc(monday.year, monday.month, monday.day),
                    )
                    .inDays *
                _day +
            now.hour * 60 +
            now.minute)
        .clamp(0, 7 * _day);

    final cast = [..._members]
      ..sort((a, b) {
        final order = _hash('$week:in:${a.id}')
            .compareTo(_hash('$week:in:${b.id}'));
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    final size =
        minWeekSize + _hash('$week:size') % (maxWeekSize - minWeekSize + 1);
    final openers = 3 + _hash('$week:openers') % 2;
    // Levels creep up over the months, as they do for anyone who keeps going.
    final weeks = math.max(
      0,
      monday.difference(DateTime(2026, 12, 7)).inDays ~/ 7,
    );

    final rows = <BoardRow>[];
    for (final (i, m) in cast.take(size).indexed) {
      final join = _joinMinute(week, i, openers, size);
      if (join >= elapsed) continue;
      final minutes = _minutesBy(week, m.id, join, elapsed);
      if (minutes <= 0) continue;
      rows.add(
        BoardRow(
          uid: m.id,
          name: m.name,
          minutes: minutes,
          level: math.min(60, m.level + weeks ~/ (3 + _hash(m.id) % 4)),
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
