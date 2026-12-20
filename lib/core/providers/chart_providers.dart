import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/study.dart';
import '../services/chart_backup.dart';
import '../services/local_store.dart';
import 'app_providers.dart';
import 'study_providers.dart';

final chartBackupProvider = Provider<bool>((ref) {
  final store = ref.watch(localStoreProvider);
  final uid = ref.watch(accountUidProvider);
  final sub = store.changes
      .where(
        (k) =>
            k == ChartBackup.consent ||
            k == ChartBackup.key ||
            k == StoreKeys.user,
      )
      .listen((_) {
        ref.invalidateSelf();
      });
  ref.onDispose(sub.cancel);
  return uid != null &&
      store.getMap(StoreKeys.user)?['uid'] == uid &&
      store.getBool(ChartBackup.consent) == true;
});

/// Derived rows are chart inputs only. Never award XP, republish them to
/// the leaderboard or count them as individual finished sessions.
final chartSessionsProvider = Provider<List<FocusSession>>((ref) {
  final local = ref.watch(sessionsProvider);
  if (!ref.watch(chartBackupProvider)) return local;
  final store = ref.watch(localStoreProvider);
  return [
    ...local,
    ...ChartBackup.restored(
      store.raw(ChartBackup.key),
      store.getString('study.install'),
    ),
  ];
});
