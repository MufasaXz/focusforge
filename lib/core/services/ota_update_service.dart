import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Abstraction over Shorebird's updater for clean dependency injection in tests.
abstract class ShorebirdUpdaterClient {
  bool get isAvailable;
  Future<UpdateStatus> checkForUpdate();
  Future<void> update();
}

class DefaultShorebirdUpdaterClient implements ShorebirdUpdaterClient {
  DefaultShorebirdUpdaterClient([ShorebirdUpdater? updater])
    : _updater = updater ?? ShorebirdUpdater();

  final ShorebirdUpdater _updater;

  @override
  bool get isAvailable => _updater.isAvailable;

  @override
  Future<UpdateStatus> checkForUpdate() => _updater.checkForUpdate();

  @override
  Future<void> update() => _updater.update();
}

/// Lightweight background checker for Shorebird OTA patches.
///
/// Designed for startup checks without blocking UI or surfacing network errors
/// when offline or running on builds without the Shorebird engine.
class OtaUpdateService {
  OtaUpdateService({
    ShorebirdUpdaterClient? updater,
    bool? platformSupported,
    this.onUpdateReady,
  }) : _updater = updater ?? DefaultShorebirdUpdaterClient(),
       _platformSupported = platformSupported ?? !kIsWeb;

  final ShorebirdUpdaterClient _updater;
  final bool _platformSupported;
  final VoidCallback? onUpdateReady;

  final ValueNotifier<bool> _updateReady = ValueNotifier<bool>(false);
  ValueListenable<bool> get updateReady => _updateReady;
  bool get isUpdateReady => _updateReady.value;

  bool _checking = false;
  bool _disposed = false;

  bool get isAvailable {
    if (!_platformSupported) return false;
    try {
      return _updater.isAvailable;
    } catch (_) {
      return false;
    }
  }

  /// Triggers an asynchronous background check without awaiting it.
  void startBackgroundCheck() {
    unawaited(checkAndDownloadInBackground());
  }

  /// Checks for an OTA patch and silently downloads it when outdated.
  ///
  /// Returns `true` if a patch is already staged and ready on next restart.
  Future<bool> checkAndDownloadInBackground() async {
    if (_disposed || _checking) return _updateReady.value;
    if (_updateReady.value) return true;
    if (!isAvailable) return false;

    _checking = true;
    try {
      final status = await _updater.checkForUpdate();
      if (_disposed) return false;

      if (status == UpdateStatus.restartRequired) {
        _markReady();
        return true;
      }
      if (status == UpdateStatus.outdated) {
        await _updater.update();
        if (_disposed) return false;
        _markReady();
        return true;
      }
    } catch (_) {
      // Never block or throw on offline networks, timeouts, or Store builds.
    } finally {
      _checking = false;
    }
    return _updateReady.value;
  }

  void _markReady() {
    if (_disposed || _updateReady.value) return;
    _updateReady.value = true;
    onUpdateReady?.call();
  }

  void dispose() {
    _disposed = true;
    _updateReady.dispose();
  }
}
