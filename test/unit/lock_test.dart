import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/providers.dart';
import 'package:para_dengem/core/security/biometrics.dart';
import 'package:para_dengem/core/security/boot_clock.dart';
import 'package:para_dengem/core/security/lock_store.dart';
import 'package:para_dengem/core/security/secret_store.dart';
import 'package:para_dengem/features/lock/lock_controller.dart';

import '../support/lock_env.dart';

void main() {
  late MemorySecretStore secrets;
  late FakeClock clock;
  late FakeBiometrics biometrics;
  late ProviderContainer container;

  LockController lock() => container.read(lockProvider.notifier);
  bool locked() => container.read(lockProvider).requireValue.locked;

  /// Uygulamanın yeniden başlatılması.
  Future<void> start() async {
    container = ProviderContainer(overrides: [
      secretStoreProvider.overrideWithValue(secrets),
      lockStoreProvider.overrideWithValue(LockStore(secrets, cost: fastPin)),
      lockClockProvider.overrideWithValue(clock),
      biometricsProvider.overrideWithValue(biometrics),
    ]);
    addTearDown(container.dispose);
    await container.read(lockProvider.future);
  }

  Future<void> wrong(int times) async {
    for (var i = 0; i < times; i++) {
      expect(await lock().unlock('9999'), isFalse);
    }
  }

  setUp(() {
    secrets = MemorySecretStore();
    clock = FakeClock();
    biometrics = FakeBiometrics();
  });

  test('PIN düz metin saklanmaz, tuz her seferinde değişir', () async {
    final store = LockStore(secrets, cost: fastPin);
    final a = await store.create('482913');
    final b = await store.create('482913');
    expect(a.hash, isNot(b.hash));
    await store.write(a);
    expect(secrets.values.values.join(), isNot(contains('482913')));
    final read = (await store.read())!;
    expect(await store.matches(read, '482913'), isTrue);
    expect(await store.matches(read, '482914'), isFalse);
    expect(read.timeout, LockTimeout.oneMinute);
  });

  test('yalnızca 4-6 rakam kabul edilir', () async {
    final store = LockStore(secrets, cost: fastPin);
    for (final p in ['123', '1234567', '12a4', '']) {
      await expectLater(store.create(p), throwsArgumentError);
    }
  });

  test('soğuk açılış kilitlidir, doğru PIN açar', () async {
    await start();
    expect(locked(), isFalse, reason: 'kilit kapalı');
    await lock().setPin('1234');
    expect(locked(), isFalse);
    await start();
    expect(locked(), isTrue);
    await wrong(1);
    expect(locked(), isTrue);
    expect(await lock().unlock('1234'), isTrue);
    expect(locked(), isFalse);
    expect(lock().failedAttempts, 0);
  });

  test('bozuk kilit kaydı hata verir, açık sayılmaz', () async {
    secrets.values['app_lock'] = '{bozuk';
    await expectLater(start(), throwsFormatException);
    expect(container.read(lockProvider).hasValue, isFalse);
  });

  test('5 hatalı deneme 30 sn bekletir, sonra artar', () async {
    await start();
    await lock().setPin('1234');
    await start();
    await wrong(4);
    expect(lock().waitRemaining(), Duration.zero);
    for (final seconds in [30, 60, 120, 300, 900, 1800, 1800]) {
      await wrong(1);
      expect(lock().waitRemaining(), Duration(seconds: seconds));
      expect(await lock().unlock('1234'), isFalse, reason: 'beklerken doğru PIN de açmaz');
      clock.advance(Duration(seconds: seconds));
      expect(lock().waitRemaining(), Duration.zero);
    }
    expect(await lock().unlock('1234'), isTrue);
    expect(lock().failedAttempts, 0);
  });

  test('bekleme yeniden başlatmada sürer', () async {
    await start();
    await lock().setPin('1234');
    await wrong(5);
    clock.advance(const Duration(seconds: 10));
    await start();
    expect(lock().waitRemaining(), const Duration(seconds: 20));
    expect(lock().failedAttempts, 5);
  });

  test('saat geri alınınca bekleme ne kısalır ne sonsuza uzar', () async {
    await start();
    await lock().setPin('1234');
    await wrong(5);
    clock.advance(const Duration(seconds: 10));
    clock.wall = clock.wall.subtract(const Duration(days: 365));
    await start();
    expect(lock().waitRemaining(), const Duration(seconds: 20));
    // Telefon yeniden başlatıldı: yalnızca duvar saati kalır, bekleme baştan başlar.
    clock.up = Duration.zero;
    await start();
    expect(lock().waitRemaining(), const Duration(seconds: 30));
    clock.advance(const Duration(seconds: 12));
    await start();
    expect(lock().waitRemaining(), const Duration(seconds: 18));
    clock.advance(const Duration(seconds: 18));
    expect(await lock().unlock('1234'), isTrue);
  });

  test('saat ileri alınınca bekleme atlanmaz', () async {
    await start();
    await lock().setPin('1234');
    await wrong(5);
    clock.wall = clock.wall.add(const Duration(days: 1));
    expect(lock().waitRemaining(), const Duration(seconds: 30));
    await start();
    expect(await lock().unlock('1234'), isFalse);
  });

  test('açılış saati ilerler', () async {
    final a = timeSinceBoot();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(a, greaterThan(Duration.zero));
    expect(timeSinceBoot() - a, greaterThanOrEqualTo(const Duration(milliseconds: 20)));
  });

  test('deneme, sonuç belli olmadan önce kaydedilir', () async {
    await start();
    await lock().setPin('1234');
    final pending = lock().unlock('1234');
    await Future<void>.delayed(Duration.zero);
    expect(secrets.values['app_lock_attempts'], contains('"failed":1'));
    expect(await pending, isTrue);
    expect(secrets.values['app_lock_attempts'], isNull);
  });

  group('arka plan', () {
    Future<void> open(LockTimeout t) async {
      await start();
      await lock().setPin('1234');
      await lock().setTimeout(t);
    }

    test('süre dolmadan kilitlenmez, dolunca kilitlenir', () async {
      await open(LockTimeout.oneMinute);
      lock().onHidden();
      clock.advance(const Duration(seconds: 59));
      lock().onResumed();
      expect(locked(), isFalse);
      lock().onHidden();
      clock.advance(const Duration(seconds: 60));
      lock().onResumed();
      expect(locked(), isTrue);
    });
    test('"Hemen" her dönüşte kilitler; dosya seçiciden dönüş hariç', () async {
      await open(LockTimeout.immediate);
      await lock().external(() async => lock().onHidden());
      clock.advance(const Duration(seconds: 20));
      lock().onResumed();
      expect(locked(), isFalse);
      await lock().external(() async => lock().onHidden());
      clock.advance(const Duration(minutes: 2));
      lock().onResumed();
      expect(locked(), isTrue, reason: 'hoşgörü sınırlıdır');
      await lock().unlock('1234');
      lock().onHidden();
      lock().onResumed();
      expect(locked(), isTrue);
    });
    test('saat geri alınırsa ya da yalnızca uptime ilerlerse kilitlenir', () async {
      await open(LockTimeout.fiveMinutes);
      lock().onHidden();
      clock.wall = clock.wall.subtract(const Duration(hours: 1));
      lock().onResumed();
      expect(locked(), isTrue);
      await lock().unlock('1234');
      lock().onHidden();
      clock.up += const Duration(minutes: 5);
      lock().onResumed();
      expect(locked(), isTrue);
    });
    test('kilit kapalıyken hiç kilitlenmez', () async {
      await open(LockTimeout.immediate);
      await lock().disable();
      lock().onHidden();
      clock.advance(const Duration(days: 1));
      lock().onResumed();
      expect(locked(), isFalse);
      expect(secrets.values, isEmpty);
    });
  });

  test('biyometri: yalnızca başarılı istemle açılır ve etkinleşir', () async {
    Future<BiometricResult> unlock() =>
        lock().unlockWithBiometrics(title: 't', reason: 'r', cancel: 'c');
    Future<BiometricResult> enable() =>
        lock().enableBiometrics(title: 't', reason: 'r', cancel: 'c');
    bool on() => container.read(lockProvider).requireValue.config!.biometrics;
    await start();
    await lock().setPin('1234');
    await enable();
    expect(on(), isFalse);
    biometrics.result = BiometricResult.success;
    await enable();
    expect(on(), isTrue);

    await start();
    await wrong(5);
    biometrics.result = BiometricResult.cancelled;
    await unlock();
    expect(locked(), isTrue);
    biometrics.result = BiometricResult.success;
    await unlock();
    expect(locked(), isFalse);
    expect(lock().failedAttempts, 0);
  });

  test('PIN değişince öbür tercihler korunur', () async {
    await start();
    await lock().setPin('1234');
    await lock().setTimeout(LockTimeout.fifteenMinutes);
    await lock().setPin('567890');
    await start();
    expect(container.read(lockProvider).requireValue.config!.timeout,
        LockTimeout.fifteenMinutes);
    expect(await lock().unlock('1234'), isFalse);
    expect(await lock().unlock('567890'), isTrue);
  });
}
