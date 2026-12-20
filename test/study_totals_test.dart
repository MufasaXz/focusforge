import 'package:flutter_test/flutter_test.dart';
import 'package:focusforge/core/services/study_totals.dart';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:focusforge/core/services/leaderboard_service.dart';
import 'package:focusforge/core/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Firestore keeps prior installations and changes a name without new time',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final db = FakeFirebaseFirestore();
      final service = FirebaseLeaderboardService(
        firestore: db,
        localMinutesBefore: (_) => 0,
      );
      Future<void> send(int minutes, String name) => service.publish(
        week: '2026-12-14',
        uid: 'a',
        name: name,
        level: 2,
        minutes: minutes,
      );
      final doc = db.doc('leaderboard/2026-12-14/entries/a');
      await send(240, 'First');
      await store.clearAll();
      await send(0, 'Next');
      expect((await doc.get()).data(), containsPair('name', 'Next'));
      await send(60, 'Next');
      await send(60, 'Next');
      expect((await doc.get()).data(), containsPair('minutes', 300));
    },
  );
  test(
    'reinstall adds to previous week total once, even on retry or rename',
    () {
      expect(boardTotal(previous: 240, local: 60, credited: 0), 300);
      expect(boardTotal(previous: 300, local: 60, credited: 60), 300);
      expect(boardTotal(previous: 300, local: 90, credited: 60), 330);
      expect(boardTotal(previous: 300, local: 0, credited: 60), 300);
      expect(boardTotal(previous: 240, local: 300, credited: 240), 300);
    },
  );
}
