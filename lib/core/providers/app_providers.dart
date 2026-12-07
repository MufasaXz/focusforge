import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'social_providers.dart';

import '../models/profile_moderation.dart';
import '../models/user.dart';
import '../models/study_avatar.dart';
import '../services/auth_service.dart';
import '../services/local_store.dart';
import '../services/profile_photo.dart';

/// The open [LocalStore]. Overridden in `bootstrap()` once the plugin has
/// resolved — a provider that throws until then keeps the async gap honest
/// rather than letting a half-built store leak into the tree.
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw StateError(
    'localStoreProvider must be overridden in ProviderScope — see bootstrap()',
  ),
);

final authServiceProvider = Provider<AuthService>(
  (ref) => LocalAuthService(ref.watch(localStoreProvider)),
);

/// Stops optional sharing while account cleanup is in progress.
final accountMutationProvider = StateProvider<bool>((ref) => false);

/// Set when someone signs back in to an account that already finished setup.
///
/// Their cloud profile skips onboarding, and with it the permission step, so
/// a fresh install or a re-login used to land on Home with app boundaries
/// and screen time silently off. Home reads this once, asks for whatever is
/// still missing on this phone, and clears it.
final askPermissionsAfterSignInProvider = StateProvider<bool>((ref) => false);

// -- Account -----------------------------------------------------------------

class UserNotifier extends Notifier<UserProfile> {
  @override
  UserProfile build() {
    // A cold install starts as a blank, un-onboarded profile — which is what
    // makes the router send the user to /onboarding. bootstrap() replaces this
    // with the persisted profile before the first frame on every later launch.
    return const UserProfile();
  }

  LocalStore get _store => ref.read(localStoreProvider);

  /// Called during bootstrap with whatever the auth service restored.
  void hydrate(UserProfile? stored) {
    if (stored != null) {
      _resetConsentFor(stored);
      state = stored;
    }
  }

  void _resetConsentFor(UserProfile profile) {
    if (state.uid.isNotEmpty && state.uid != profile.uid) {
      ref
          .read(boardOptInProvider.notifier)
          .hydrate(
            _store.getBool('leaderboard.consent.${profile.uid}') ??
                (_store.getMap(StoreKeys.user)?['uid'] == profile.uid
                    ? _store.getBool(StoreKeys.boardOptIn)
                    : false),
          );
    }
  }

  Future<void> save(UserProfile profile) async {
    final auth = ref.read(authServiceProvider);
    if (auth.usesRemoteCredentials &&
        auth.signedIn &&
        auth.current?.uid == profile.uid) {
      // Profile edits cannot replace the live credential with a stale guest flag.
      profile = profile.copyWith(isAnonymous: auth.current!.isAnonymous);
    }
    final identityChanged = state.uid.isNotEmpty && state.uid != profile.uid;
    _resetConsentFor(profile);
    state = profile;
    if (identityChanged) {
      await _store.setBool(StoreKeys.boardOptIn, ref.read(boardOptInProvider));
    }
    // While an account's data is still being restored, the screen shows it as
    // signed out. An edit made then must not store that as the account's
    // state, or the next launch would treat a linked account as signed out.
    final stored = profile.isAnonymous && auth.linkedUid == profile.uid
        ? profile.copyWith(isAnonymous: false)
        : profile;
    await _store.setMap(StoreKeys.user, stored.toJson());
  }

  Future<void> setDisplayName(String name) async {
    final normalized = cappedDisplayName(
      name.trim().replaceAll(RegExp(r'\s+'), ' '),
    );
    final issue = ProfileModeration.validateDisplayName(normalized);
    if (issue != null) throw ProfileRestrictionException(issue);
    if (normalized == state.displayName.trim()) return;

    var history = state.nameChangeHistory;
    if (state.onboardingComplete) {
      final now = DateTime.now();
      if (!ChangeRateLimit.canChange(history, now)) {
        final days = ChangeRateLimit.daysUntilNextChange(history, now);
        throw ProfileRestrictionException(
          'You can change your name again in $days days.',
          isCooldown: true,
          daysLeft: days,
        );
      }
      history = ChangeRateLimit.recordChange(history, now);
    }
    await save(
      state.copyWith(displayName: normalized, nameChangeHistory: history),
    );
  }

  Future<void> setDailyGoal(int minutes) =>
      save(state.copyWith(dailyGoalMinutes: minutes));

  List<int> _nextAvatarHistory() {
    if (!state.onboardingComplete) return state.avatarChangeHistory;
    final now = DateTime.now();
    if (!ChangeRateLimit.canChange(state.avatarChangeHistory, now)) {
      final days = ChangeRateLimit.daysUntilNextChange(
        state.avatarChangeHistory,
        now,
      );
      throw ProfileRestrictionException(
        'You can change your avatar again in $days days.',
        isCooldown: true,
        daysLeft: days,
      );
    }
    return ChangeRateLimit.recordChange(state.avatarChangeHistory, now);
  }

  /// Sets the avatar. A null [icon] is the "use my initials" choice rather
  /// than a missing value, so it is passed through as a deliberate clear.
  Future<void> setAvatar({String? icon, int? color}) async {
    final sameSelection =
        icon == state.avatarIcon &&
        color == state.avatarColor &&
        state.avatarPhoto == null;
    if (sameSelection) return;
    final history = (icon != state.avatarIcon || state.avatarPhoto != null)
        ? _nextAvatarHistory()
        : state.avatarChangeHistory;
    await save(
      state.copyWith(
        avatarIcon: icon,
        avatarColor: color,
        clearAvatar: icon == null,
        clearPhoto: true,
        avatarChangeHistory: history,
      ),
    );
  }

  Future<void> setStudyAvatar(StudyAvatar avatar) async {
    if (!avatar.unlockedAt(ref.read(statsProvider).level)) {
      throw StateError('This avatar has not been unlocked');
    }
    if (state.avatarPhoto == null && state.avatarIcon == avatar.id) return;
    final history = _nextAvatarHistory();
    await save(
      state.copyWith(
        avatarIcon: avatar.id,
        clearPhoto: true,
        clearAvatarColor: true,
        avatarChangeHistory: history,
      ),
    );
  }

  Future<void> setPhoto(String? photo) async {
    if (photo == state.avatarPhoto) return;
    if (photo != null && ProfilePhoto.valid(photo) == null) {
      throw const ProfileRestrictionException(
        'This photo exceeds the supported size or dimensions.',
      );
    }
    final history = _nextAvatarHistory();
    await save(
      state.copyWith(
        avatarPhoto: photo,
        clearPhoto: photo == null,
        avatarChangeHistory: history,
      ),
    );
  }

  Future<void> setAvatarColor(int color) =>
      save(state.copyWith(avatarColor: color));

  Future<void> completeOnboarding() =>
      save(state.copyWith(onboardingComplete: true));
}

final userProvider = NotifierProvider<UserNotifier, UserProfile>(
  UserNotifier.new,
);

// -- Theme -------------------------------------------------------------------

class ThemeSettingsNotifier extends Notifier<ThemeSettings> {
  @override
  ThemeSettings build() {
    // Follow the device on a cold install. Most people have already set a
    // system-wide light/dark preference, and opening on the opposite one reads
    // as the app ignoring a choice they made somewhere else. The palette and
    // AMOLED defaults are the ones the app shipped with, so an untouched
    // install looks exactly as it did before the picker existed.
    return const ThemeSettings();
  }

  LocalStore get _store => ref.read(localStoreProvider);

  /// Called during bootstrap with whatever was persisted.
  ///
  /// The three keys are read separately because they were written separately —
  /// the mode predates the other two, and an install that has only ever set
  /// the mode must keep it rather than be reset to the defaults.
  void hydrate(String? mode, String? palette, bool? amoled) {
    state = ThemeSettings(
      mode: ThemePreference.fromName(mode),
      palette: AppPalette.fromName(palette),
      // Dark is always true black now. An install that had turned the old
      // switch off is moved over, and the stored flag (which the home-screen
      // widget reads) is corrected so the widget matches.
      amoled: true,
    );
    if (amoled == false) unawaited(_store.setBool(StoreKeys.amoled, true));
  }

  Future<void> setMode(ThemePreference mode) async {
    state = state.copyWith(mode: mode);
    await _store.setString(StoreKeys.theme, mode.name);
  }

  Future<void> setPalette(AppPalette palette) async {
    state = state.copyWith(palette: palette);
    await _store.setString(StoreKeys.palette, palette.name);
  }

  Future<void> setAmoled(bool amoled) async {
    state = state.copyWith(amoled: amoled);
    await _store.setBool(StoreKeys.amoled, amoled);
  }
}

final themeSettingsProvider =
    NotifierProvider<ThemeSettingsNotifier, ThemeSettings>(
      ThemeSettingsNotifier.new,
    );

// -- Focus clock -------------------------------------------------------------

/// Which face the focus timer wears.
///
/// Its own notifier rather than a fourth field on [ThemeSettings]: the clock
/// is drawn on one screen and read by nothing else, so folding it in would
/// make every palette swatch rebuild the focus tab.
class ClockFaceNotifier extends Notifier<ClockFace> {
  @override
  ClockFace build() => ClockFace.retro;

  LocalStore get _store => ref.read(localStoreProvider);

  /// Called during bootstrap with whatever was persisted. Null — a first run —
  /// keeps the shipped face.
  void hydrate(String? stored) => state = ClockFace.fromName(stored);

  Future<void> set(ClockFace face) async {
    state = face;
    await _store.setString(StoreKeys.clockFace, face.name);
  }
}

final clockFaceProvider = NotifierProvider<ClockFaceNotifier, ClockFace>(
  ClockFaceNotifier.new,
);

// -- Gamification ------------------------------------------------------------

class StatsNotifier extends Notifier<GamificationStats> {
  @override
  GamificationStats build() {
    // A cold start is empty: stats are the user's history, and anything else
    // would make a deleted account "come back" as someone else's numbers on
    // the next launch.
    return const GamificationStats();
  }

  LocalStore get _store => ref.read(localStoreProvider);

  void hydrate(GamificationStats? stored) {
    if (stored != null) state = stored;
  }

  Future<void> _persist() => _store.setMap(StoreKeys.stats, state.toJson());

  /// Awards XP and rolls levels. Returns how many levels were gained so the
  /// caller can decide whether a celebration is warranted.
  Future<int> award(int xp) async {
    final before = state.level;
    state = state.withXp(xp);
    await _persist();
    return state.level - before;
  }

  Future<void> recordSession({
    required String sessionId,
    required int minutes,
    required bool completed,
    bool partial = false,
  }) async {
    // Keep the receipt in the same durable JSON write as totals and XP.
    // Retrying after a failed write or a crash cannot award the block twice.
    if (!state.creditedSessionIds.contains(sessionId)) {
      state = state.copyWith(
        totalSessions: partial ? state.totalSessions : state.totalSessions + 1,
        totalFocusHours: state.totalFocusHours + minutes / 60,
        creditedSessionIds: [...state.creditedSessionIds, sessionId],
      );
      if (completed && minutes > 0) state = state.withXp(minutes);
    }
    await _persist();
  }
}

final statsProvider = NotifierProvider<StatsNotifier, GamificationStats>(
  StatsNotifier.new,
);

final accountUidProvider = Provider<String?>((ref) {
  final profile = ref.watch(userProvider);
  final auth = ref.watch(authServiceProvider);
  if (auth.usesRemoteCredentials && !auth.signedIn) return null;
  if (profile.isAnonymous) return null;
  if (auth.usesRemoteCredentials && auth.current?.uid != profile.uid) {
    return null;
  }
  return profile.uid.isEmpty ? null : profile.uid;
});
