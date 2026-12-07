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

  Future<bool> markRatedAndOpenStore() async {
    await ensureInstalledRecorded();
    final data = _read();
    await _store.setMap(StoreKeys.ratePrompt, {
      ...data,
      'rated': true,
      'ratedAt': _now().millisecondsSinceEpoch,
    });
    return _openStore();
  }
}
