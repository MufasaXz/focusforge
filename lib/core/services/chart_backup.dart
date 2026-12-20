import 'dart:convert';

import '../models/study.dart';

/// Only day, subject id and total minutes. No titles, notes, session ids,
/// start times or timer settings. A snapshot replaces its own device's rows.
abstract final class ChartBackup {
  static const consent = 'chart.backup';
  static const key = 'chart.totals';

  static Map<String, dynamic> _read(Object? raw) {
    if (raw is String) {
      try {
        final data = jsonDecode(raw);
        if (data is Map<String, dynamic>) return data;
      } on FormatException {
        return {};
      }
    }
    return {};
  }

  static String combine(
    Object? remote,
    Object? local, {
    String? install,
    Iterable<FocusSession> sessions = const [],
  }) {
    final devices = _read(remote);
    final mine = _read(local);
    if (install != null) {
      final rows = <String, Map<String, int>>{};
      for (final s in sessions) {
        if (!s.completed || s.minutes <= 0) continue;
        final day = s.startedAt.toIso8601String().split('T').first;
        final subjects = rows.putIfAbsent(day, () => {});
        subjects.update(
          s.subjectId,
          (v) => v + s.minutes,
          ifAbsent: () => s.minutes,
        );
      }
      mine[install] = rows;
    }
    for (final device in mine.entries) {
      if (device.value is! Map) continue;
      final existing = devices[device.key];
      final days = existing is Map ? existing : <String, dynamic>{};
      for (final entry in (device.value as Map).entries) {
        if (entry.value is! Map) continue;
        final previous = days[entry.key];
        final totals = previous is Map ? previous : <String, dynamic>{};
        for (final item in (entry.value as Map).entries) {
          final minutes = item.value;
          final old = totals[item.key];
          if (minutes is int && (old is! int || minutes > old)) {
            totals[item.key] = minutes;
          }
        }
        days[entry.key] = totals;
      }
      devices[device.key] = days;
    }
    return jsonEncode(devices);
  }

  static Iterable<FocusSession> restored(Object? raw, String? install) sync* {
    for (final device in _read(raw).entries) {
      if (device.key == install || device.value is! Map) continue;
      for (final day in (device.value as Map).entries) {
        final date = DateTime.tryParse(day.key.toString());
        if (date == null || day.value is! Map) continue;
        for (final subject in (day.value as Map).entries) {
          final minutes = subject.value;
          if (minutes is! int || minutes <= 0) continue;
          yield FocusSession(
            id: 'chart-${device.key}-${day.key}-${subject.key}',
            subjectId: subject.key as String,
            startedAt: date,
            minutes: minutes,
          );
        }
      }
    }
  }
}
