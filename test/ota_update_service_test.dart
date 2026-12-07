import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import 'package:focusforge/core/services/ota_update_service.dart';

class _FakeUpdater implements ShorebirdUpdaterClient {
  _FakeUpdater({
    this.available = true,
    this.status = UpdateStatus.upToDate,
    this.throwOnCheck = false,
    this.throwOnUpdate = false,
  });

  final bool available;
  final UpdateStatus status;
  final bool throwOnCheck;
  final bool throwOnUpdate;

  int checkCalls = 0;
  int updateCalls = 0;

  @override
  bool get isAvailable => available;

  @override
  Future<UpdateStatus> checkForUpdate() async {
    checkCalls++;
    if (throwOnCheck) throw Exception('offline');
    return status;
  }

  @override
  Future<void> update() async {
    updateCalls++;
    if (throwOnUpdate) {
      throw const UpdateException(
        message: 'download failed',
        reason: UpdateFailureReason.downloadFailed,
      );
    }
  }
}

void main() {
  test('skips check when Shorebird updater is unavailable', () async {
    final fake = _FakeUpdater(available: false, status: UpdateStatus.outdated);
    final service = OtaUpdateService(updater: fake, platformSupported: true);
    addTearDown(service.dispose);

    expect(service.isAvailable, isFalse);
    expect(await service.checkAndDownloadInBackground(), isFalse);
    expect(fake.checkCalls, 0);
    expect(fake.updateCalls, 0);
  });

  test('downloads outdated patch silently and sets updateReady flag', () async {
    final fake = _FakeUpdater(status: UpdateStatus.outdated);
    var notified = 0;
    final service = OtaUpdateService(
      updater: fake,
      platformSupported: true,
      onUpdateReady: () => notified++,
    );
    addTearDown(service.dispose);

    expect(await service.checkAndDownloadInBackground(), isTrue);
    expect(fake.checkCalls, 1);
    expect(fake.updateCalls, 1);
    expect(service.isUpdateReady, isTrue);
    expect(service.updateReady.value, isTrue);
    expect(notified, 1);
  });

  test('marks updateReady when restartRequired without re-downloading', () async {
    final fake = _FakeUpdater(status: UpdateStatus.restartRequired);
    final service = OtaUpdateService(updater: fake, platformSupported: true);
    addTearDown(service.dispose);

    expect(await service.checkAndDownloadInBackground(), isTrue);
    expect(fake.checkCalls, 1);
    expect(fake.updateCalls, 0);
    expect(service.isUpdateReady, isTrue);
  });

  test('swallows offline/network errors without crashing', () async {
    final fakeCheckError = _FakeUpdater(throwOnCheck: true);
    final s1 = OtaUpdateService(updater: fakeCheckError, platformSupported: true);
    addTearDown(s1.dispose);
    expect(await s1.checkAndDownloadInBackground(), isFalse);
    expect(s1.isUpdateReady, isFalse);

    final fakeUpdateError = _FakeUpdater(
      status: UpdateStatus.outdated,
      throwOnUpdate: true,
    );
    final s2 = OtaUpdateService(updater: fakeUpdateError, platformSupported: true);
    addTearDown(s2.dispose);
    expect(await s2.checkAndDownloadInBackground(), isFalse);
    expect(s2.isUpdateReady, isFalse);
  });
}
