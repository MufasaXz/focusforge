import 'package:flutter/foundation.dart';

import 'local_store.dart';
import 'rate_prompt_service.dart';

typedef SupportClock = DateTime Function();

/// Persisted state and escalating reminder cadence for the voluntary
/// "Support the developer" prompt.
///
/// Cadence:
/// - First open (`dismissCount == 0`): eligible immediately.
/// - After 1st dismissal: wait 2 days.
/// - After 2nd dismissal: wait 6 days.
/// - After 3rd+ dismissals: escalate 14d -> 28d -> 56d -> 90d and repeat.
/// - After tapping a payment option: snooze for 30 days.
class SupportPromptService {
  SupportPromptService(
    this._store, {
    bool? enabled,
    SupportClock? now,
  }) : enabled =
           enabled ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       _now = now ?? DateTime.now;

  static const String upiId = 'sudeepyadav7272@okicici';
  static const String paypalUrl = 'https://paypal.me/MufasaZx';
  static const String kofiUrl = 'https://ko-fi.com/sudeepxz';
  static const String binanceId = '1288746648';
  static const String binanceUrl = 'https://app.binance.com/';
  static const Duration interactedCooldown = Duration(days: 30);

  static final Uri paypalUri = Uri.parse(paypalUrl);
  static final Uri kofiUri = Uri.parse(kofiUrl);
  static final Uri binanceUri = Uri.parse(binanceUrl);

  final LocalStore _store;
  final bool enabled;
  final SupportClock _now;

  static Duration delayAfterDismissal(int dismissCount) {
    if (dismissCount <= 0) return Duration.zero;
    if (dismissCount == 1) return const Duration(days: 2);
    if (dismissCount == 2) return const Duration(days: 6);
    final shift = (dismissCount - 3).clamp(0, 3);
    final days = (14 * (1 << shift)).clamp(14, 90);
    return Duration(days: days);
  }

  Map<String, dynamic> _read() => _store.getMap(StoreKeys.supportPrompt) ?? {};

  Future<bool> shouldPrompt() async {
    if (!enabled) return false;
    final now = _now();
    if (RatePromptService.askedRecently(_store, StoreKeys.ratePrompt, now)) {
      return false;
    }
    final data = _read();
    final nowMs = now.millisecondsSinceEpoch;

    final lastInteractedMs = data['lastInteractedAt'] as int?;
    if (lastInteractedMs != null &&
        nowMs - lastInteractedMs < interactedCooldown.inMilliseconds) {
      return false;
    }

    final dismissCount = data['dismissCount'] is int
        ? data['dismissCount'] as int
        : 0;
    if (dismissCount == 0) return true;

    final lastDismissedMs = data['lastDismissedAt'] as int?;
    if (lastDismissedMs == null) return true;
    return nowMs - lastDismissedMs >=
        delayAfterDismissal(dismissCount).inMilliseconds;
  }

  Future<void> markDismissed() async {
    final data = _read();
    final current = data['dismissCount'] is int
        ? data['dismissCount'] as int
        : 0;
    await _store.setMap(StoreKeys.supportPrompt, {
      ...data,
      'dismissCount': current + 1,
      'lastDismissedAt': _now().millisecondsSinceEpoch,
    });
  }

  Future<void> markInteracted() async {
    final data = _read();
    await _store.setMap(StoreKeys.supportPrompt, {
      ...data,
      'lastInteractedAt': _now().millisecondsSinceEpoch,
    });
  }
}
