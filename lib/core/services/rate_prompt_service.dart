import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'local_store.dart';

typedef Clock = DateTime Function();
typedef ReviewLauncher = Future<bool> Function();

/// Persisted state and cadence rules for the Google Play review prompt.
class RatePromptService {
  RatePromptService(
    this._store, {
    bool? enabled,
    Clock? now,
    ReviewLauncher? openStore,
  }) : enabled =
           enabled ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       _now = now ?? DateTime.now,
       _openStore = openStore ?? defaultOpenPlayStoreReview;

  static const Duration initialDelay = Duration(minutes: 90);
  static const Duration retryDelay = Duration(days: 2);
  static const int maxDismissals = 3;

  /// How long this prompt and the support prompt stay clear of each other, so
  /// closing one never opens the other.
  static const Duration promptSpacing = Duration(days: 1);
  static const String packageId = 'dev.focusforge.focusforge';

  static final Uri marketReviewUri = Uri.parse(
    'market://details?id=$packageId&showAllReviews=true',
  );
  static final Uri webReviewUri = Uri.parse(
    'https://play.google.com/store/apps/details?id=$packageId&showAllReviews=true',
  );

  final LocalStore _store;
  final bool enabled;
  final Clock _now;
  final ReviewLauncher _openStore;

  static Future<bool> defaultOpenPlayStoreReview() async {
    try {
      if (await launchUrl(
        marketReviewUri,
        mode: LaunchMode.externalApplication,
      )) {
        return true;
      }
    } catch (_) {
      // Fall back to HTTPS Play Store listing when no Play Store handler exists.
    }
    try {
      return await launchUrl(
        webReviewUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _read() => _store.getMap(StoreKeys.ratePrompt) ?? {};

  Future<void> ensureInstalledRecorded() async {
    final data = _read();
    if (data['installedAt'] is int) return;
    await _store.setMap(StoreKeys.ratePrompt, {
      ...data,
      'installedAt': _now().millisecondsSinceEpoch,
    });
  }

  /// Whether the prompt should be shown right now.
  ///
  /// Records the install timestamp on first check if absent so the 90-minute
  /// countdown begins from first launch.
  Future<bool> shouldPrompt() async {
    if (!enabled) return false;
    await ensureInstalledRecorded();
    final data = _read();
    if (data['rated'] == true) return false;
    if (askedRecently(_store, StoreKeys.supportPrompt, _now())) return false;

    final dismissCount = data['dismissCount'] is int
        ? data['dismissCount'] as int
        : 0;
    if (dismissCount >= maxDismissals) return false;

    final installedAtMs = data['installedAt'] as int?;
    if (installedAtMs == null) return false;

    final now = _now();
    if (dismissCount == 0) {
      final lastPromptedMs = data['lastDismissedAt'] as int?;
      if (lastPromptedMs != null) {
        return now.millisecondsSinceEpoch - lastPromptedMs >=
            retryDelay.inMilliseconds;
      }
      return now.millisecondsSinceEpoch - installedAtMs >=
          initialDelay.inMilliseconds;
    }

    final lastDismissedMs = data['lastDismissedAt'] as int?;
    if (lastDismissedMs == null) return false;
    return now.millisecondsSinceEpoch - lastDismissedMs >=
        retryDelay.inMilliseconds;
  }

  /// Whether the prompt stored under [key] was answered within
  /// [promptSpacing] of [now].
  static bool askedRecently(LocalStore store, String key, DateTime now) {
    final data = store.getMap(key);
    if (data == null) return false;
    for (final field in const [
      'lastDismissedAt',
      'lastInteractedAt',
      'ratedAt',
    ]) {
      final at = data[field];
      if (at is! int) continue;
      final since = now.millisecondsSinceEpoch - at;
      if (since >= 0 && since < promptSpacing.inMilliseconds) return true;
    }
    return false;
  }

  Future<void> markDismissed() async {
    await ensureInstalledRecorded();
    final data = _read();
    if (data['rated'] == true) return;
    final current = data['dismissCount'] is int
        ? data['dismissCount'] as int
        : 0;
    await _store.setMap(StoreKeys.ratePrompt, {
      ...data,
      'dismissCount': current + 1,
      'lastDismissedAt': _now().millisecondsSinceEpoch,
    });
  }

  /// Opens the Play Store review page and, once it has opened, stops asking.
  ///
  /// Returns false when nothing on the phone could open it. That is not a
  /// rating, so the prompt stays due for another day.
  Future<bool> markRatedAndOpenStore() async {
    await ensureInstalledRecorded();
    if (!await _openStore()) return false;
    await _store.setMap(StoreKeys.ratePrompt, {
      ..._read(),
      'rated': true,
      'ratedAt': _now().millisecondsSinceEpoch,
    });
    return true;
  }
}
