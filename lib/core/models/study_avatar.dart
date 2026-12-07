import 'package:flutter/material.dart';

/// Offline cosmetic rewards. These do not unlock permissions or paid features.
/// Stable IDs reuse the existing avatar field and leaderboard wire format.
enum StudyAvatar {
  scout('Scout', 1, 0, Color(0xFFFFB65C), Color(0xFF23254A)),
  ember('Ember Fox', 5, 1, Color(0xFFFF7A45), Color(0xFF3A1A36)),
  orbit('Orbit', 10, 2, Color(0xFF8FB8FF), Color(0xFF102544)),
  sage('Sage Owl', 15, 3, Color(0xFF7BE0B8), Color(0xFF143638)),
  nova('Nova Cat', 20, 4, Color(0xFFC89CFF), Color(0xFF28194B)),
  ripple('Ripple', 25, 5, Color(0xFFFF8EC4), Color(0xFF18365A)),
  frost('Frost Wolf', 30, 6, Color(0xFFA2EAFF), Color(0xFF163252)),
  moss('Moss Dragon', 35, 7, Color(0xFF9CE870), Color(0xFF183629)),
  eclipse('Eclipse', 40, 8, Color(0xFF7496FF), Color(0xFF11152B)),
  sol('Sol Phoenix', 45, 9, Color(0xFFFFC847), Color(0xFF4D1A2B)),
  zenith('Zenith', 50, 10, Color(0xFFE7DAFF), Color(0xFF281F5C));

  const StudyAvatar(
    this.label,
    this.unlockLevel,
    this.kind,
    this.color,
    this.background,
  );
  final String label;
  final int unlockLevel;
  final int kind;
  final Color color;
  final Color background;
  String get id => 'portrait_$name';
  bool unlockedAt(int level) => level >= unlockLevel;
  static StudyAvatar? fromId(String? id) =>
      values.where((a) => a.id == id).firstOrNull;
  static StudyAvatar forProfile(String? id, int level) {
    final avatar = fromId(id);
    return avatar != null && avatar.unlockedAt(level) ? avatar : scout;
  }
}
