import 'dart:math';

import 'local_store.dart';

/// Random local identity, independent of auth and never written to public rows.
Future<String> studyInstall(LocalStore store) async {
  const key = 'study.install';
  final existing = store.getString(key);
  if (existing != null) return existing;
  final random = Random.secure();
  final id = List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  await store.setString(key, id);
  return id;
}

/// A transaction records the high-water mark of each installation. A retry
/// (even after a timeout) or a profile edit therefore contributes zero.
int boardTotal({
  required int previous,
  required int local,
  required int credited,
}) => (previous + max(0, local - credited)).clamp(0, 10080).toInt();

const boardReceiptKey = 'board.receipts';
