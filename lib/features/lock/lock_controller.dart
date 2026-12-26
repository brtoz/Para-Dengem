import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/security/biometrics.dart';
import '../../core/security/boot_clock.dart';
import '../../core/security/lock_store.dart';

/// Testlerde ileri/geri alınabilen saat.
class LockClock {
  LockClock();
  DateTime now() => DateTime.now();

  /// Saat ayarından etkilenmez; telefon yeniden başlayınca sıfırlanır.
  Duration uptime() => timeSinceBoot();
}

final lockClockProvider = Provider((_) => LockClock());
final lockStoreProvider = Provider((ref) => LockStore(ref.watch(secretStoreProvider)));
final biometricsProvider = Provider<Biometrics>((_) => DeviceBiometrics());

class AppLock {
  const AppLock({required this.config, required this.locked});

  /// `null`: kilit kapalı.
  final LockConfig? config;
  final bool locked;
  bool get enabled => config != null;
}

final lockProvider = AsyncNotifierProvider<LockController, AppLock>(LockController.new,
    // Okunamayan kilit kaydında kullanıcı "Tekrar dene" ile dener.
    retry: (_, _) => null);

class LockController extends AsyncNotifier<AppLock> {
  late LockAttempts _attempts;
  bool _checking = false;
  int _external = 0;
  ({DateTime at, Duration uptime, bool external})? _hidden;

  LockStore get _store => ref.read(lockStoreProvider);
  LockClock get _clock => ref.read(lockClockProvider);

  @override
  Future<AppLock> build() async {
    final store = ref.watch(lockStoreProvider);
    final config = await store.read();
    _attempts = await store.readAttempts();
    // Soğuk açılış her zaman kilitlidir.
    return AppLock(config: config, locked: config != null);
  }

  int get failedAttempts => _attempts.failed;

  /// Yeni PIN denemesine kadar kalan süre.
  Duration waitRemaining() {
    final now = _clock.now();
    final uptime = _clock.uptime();
    // Telefon o zamandan beri açıksa duvar saatine bakılmaz: ileri almak
    // beklemeyi atlatamaz.
    if (_attempts.uptime case final since? when uptime >= since) {
      final left = _attempts.wait - (uptime - since);
      return left.isNegative ? Duration.zero : left;
    }
    if (_attempts.wait > Duration.zero && now.isBefore(_attempts.last)) {
      // Saat geri alınmış: bekleme baştan başlar. Böylece ne kısalır ne de
      // eski saate ulaşılana kadar sürer.
      _attempts = LockAttempts(_attempts.failed, now, uptime);
      _store.writeAttempts(_attempts).ignore();
    }
    return _attempts.remaining(now);
  }

  /// PIN'i denetler; hatalı denemeyi sayar. Bekleme sürerken her zaman `false`.
  Future<bool> checkPin(String pin) async {
    final config = state.requireValue.config!;
    if (_checking || waitRemaining() > Duration.zero) return false;
    _checking = true;
    try {
      // Deneme önce yazılır: denetim sürerken uygulamayı kapatmak hak kazandırmaz.
      final attempt = LockAttempts(_attempts.failed + 1, _clock.now(), _clock.uptime());
      await _store.writeAttempts(attempt);
      _attempts = attempt;
      final ok = await _store.matches(config, pin);
      if (ok) await _clearAttempts();
      return ok;
    } finally {
      _checking = false;
    }
  }

  Future<bool> unlock(String pin) async {
    final ok = await checkPin(pin);
    if (ok) _set(locked: false);
    return ok;
  }

  Future<BiometricResult> unlockWithBiometrics(
      {required String title, required String reason, required String cancel}) async {
    final result = await _authenticate(title, reason, cancel);
    if (result == BiometricResult.success && state.requireValue.config!.biometrics) {
      await _clearAttempts();
      _set(locked: false);
    }
    return result;
  }

  /// Kilidi açar ya da PIN'i değiştirir. Değişiklikte önce [checkPin] çağrılmalıdır.
  Future<void> setPin(String pin) async {
    final config = await _store.create(pin, base: state.requireValue.config);
    await _store.write(config);
    await _clearAttempts();
    state = AsyncData(AppLock(config: config, locked: false));
  }

  Future<void> disable() async {
    await _store.clear();
    _attempts = LockAttempts.none;
    state = const AsyncData(AppLock(config: null, locked: false));
  }

  Future<void> setTimeout(LockTimeout t) => _save((c) => c.copyWith(timeout: t));

  Future<void> disableBiometrics() => _save((c) => c.copyWith(biometrics: false));

  /// Gerçekten çalıştığını görmek için önce bir kez doğrulatır.
  Future<BiometricResult> enableBiometrics(
      {required String title, required String reason, required String cancel}) async {
    final result = await _authenticate(title, reason, cancel);
    if (result == BiometricResult.success) await _save((c) => c.copyWith(biometrics: true));
    return result;
  }

  /// Dosya seçici gibi uygulamanın kendi açtığı sistem ekranları. Oradan dönüşte
  /// "Hemen" ayarında bile kısa bir hoşgörü tanınır.
  Future<T> external<T>(Future<T> Function() action) async {
    _external++;
    try {
      return await action();
    } finally {
      _external--;
    }
  }

  void onHidden() =>
      _hidden ??= (at: _clock.now(), uptime: _clock.uptime(), external: _external > 0);

  void onResumed() {
    final h = _hidden;
    _hidden = null;
    final s = state.value;
    if (h == null || s == null || !s.enabled || s.locked) return;
    var limit = s.config!.timeout.duration;
    if (h.external && limit < _externalGrace) limit = _externalGrace;
    // İki saat birden: duvar saati geri alınabilir.
    final wall = _clock.now().difference(h.at);
    if (wall.isNegative || wall >= limit || _clock.uptime() - h.uptime >= limit) {
      _set(locked: true);
    }
  }

  static const _externalGrace = Duration(minutes: 1);

  Future<BiometricResult> _authenticate(String title, String reason, String cancel) =>
      external(() => ref
          .read(biometricsProvider)
          .authenticate(title: title, reason: reason, cancel: cancel));

  Future<void> _clearAttempts() async {
    await _store.clearAttempts();
    _attempts = LockAttempts.none;
  }

  Future<void> _save(LockConfig Function(LockConfig) change) async {
    final config = change(state.requireValue.config!);
    await _store.write(config);
    state = AsyncData(AppLock(config: config, locked: state.requireValue.locked));
  }

  void _set({required bool locked}) =>
      state = AsyncData(AppLock(config: state.requireValue.config, locked: locked));
}
