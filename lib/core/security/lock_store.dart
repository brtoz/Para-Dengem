import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/helpers.dart';

import 'secret_store.dart';

/// Uygulama arka planda bu süre kalınca kilitlenir.
enum LockTimeout {
  immediate(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  fifteenMinutes(Duration(minutes: 15));

  const LockTimeout(this.duration);
  final Duration duration;
}

/// Argon2id maliyeti; özetle birlikte saklanır, ileride artırılabilir.
class PinCost {
  const PinCost({this.memoryKib = 19456, this.iterations = 2});
  final int memoryKib;
  final int iterations;
}

/// Kilit açıkken saklanan ayarlar. PIN'in kendisi hiçbir yerde tutulmaz.
class LockConfig {
  const LockConfig({
    required this.pinLength,
    required this.salt,
    required this.hash,
    required this.cost,
    this.biometrics = false,
    this.timeout = LockTimeout.oneMinute,
  });

  factory LockConfig._fromJson(Map<String, dynamic> j) => LockConfig(
        pinLength: j['length'] as int,
        salt: base64.decode(j['salt'] as String),
        hash: base64.decode(j['hash'] as String),
        cost: PinCost(memoryKib: j['m'] as int, iterations: j['t'] as int),
        biometrics: j['biometrics'] as bool,
        timeout: LockTimeout.values.byName(j['timeout'] as String),
      );

  /// Son hane girilince denetimin kendiliğinden başlaması için gerekir.
  final int pinLength;
  final List<int> salt;
  final List<int> hash;
  final PinCost cost;
  final bool biometrics;
  final LockTimeout timeout;

  LockConfig copyWith({bool? biometrics, LockTimeout? timeout}) => LockConfig(
        pinLength: pinLength,
        salt: salt,
        hash: hash,
        cost: cost,
        biometrics: biometrics ?? this.biometrics,
        timeout: timeout ?? this.timeout,
      );

  Map<String, dynamic> _toJson() => {
        'length': pinLength,
        'salt': base64.encode(salt),
        'hash': base64.encode(hash),
        'm': cost.memoryKib,
        't': cost.iterations,
        'biometrics': biometrics,
        'timeout': timeout.name,
      };
}

/// Art arda hatalı PIN denemeleri ve bunların getirdiği bekleme.
class LockAttempts {
  const LockAttempts(this.failed, this.last, [this.uptime]);
  static final none = LockAttempts(0, DateTime.fromMillisecondsSinceEpoch(0));

  /// Bu kadar hatalı denemeden sonra bekleme başlar.
  static const limit = 5;
  static const _waits = [30, 60, 120, 300, 900, 1800];

  final int failed;
  final DateTime last;

  /// Son denemede telefonun açılışından beri geçen süre.
  final Duration? uptime;

  Duration get wait => failed < limit
      ? Duration.zero
      : Duration(seconds: _waits[min(failed - limit, _waits.length - 1)]);

  Duration remaining(DateTime now) {
    final left = wait - now.difference(last);
    return left.isNegative ? Duration.zero : left;
  }
}

/// Kilit ayarları veritabanında değil Keystore'dadır: veritabanı açılmadan gerekir.
class LockStore {
  const LockStore(this._secrets, {this.cost = const PinCost()});
  final SecretStore _secrets;
  final PinCost cost;

  static const minPinLength = 4;
  static const maxPinLength = 6;
  static const _configKey = 'app_lock';
  static const _attemptsKey = 'app_lock_attempts';

  /// Kilit kapalıysa `null`. Kayıt okunamıyorsa hata verir; çağıran kilitli kalmalıdır.
  Future<LockConfig?> read() async {
    final raw = await _secrets.read(_configKey);
    return raw == null ? null : LockConfig._fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> write(LockConfig c) => _secrets.write(_configKey, jsonEncode(c._toJson()));

  Future<void> clear() async {
    await _secrets.delete(_configKey);
    await clearAttempts();
  }

  Future<LockAttempts> readAttempts() async {
    final raw = await _secrets.read(_attemptsKey);
    if (raw == null) return LockAttempts.none;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final uptime = j['uptime'] as int?;
    return LockAttempts(
        j['failed'] as int,
        DateTime.fromMillisecondsSinceEpoch(j['last'] as int),
        uptime == null ? null : Duration(milliseconds: uptime));
  }

  Future<void> writeAttempts(LockAttempts a) => _secrets.write(
      _attemptsKey,
      jsonEncode({
        'failed': a.failed,
        'last': a.last.millisecondsSinceEpoch,
        'uptime': a.uptime?.inMilliseconds,
      }));

  Future<void> clearAttempts() => _secrets.delete(_attemptsKey);

  /// [pin] için yeni tuzla ayar üretir; [base] verilirse öbür tercihler korunur.
  Future<LockConfig> create(String pin, {LockConfig? base}) async {
    if (!RegExp('^[0-9]{$minPinLength,$maxPinLength}\$').hasMatch(pin)) {
      throw ArgumentError('PIN $minPinLength-$maxPinLength rakam olmalı');
    }
    final r = Random.secure();
    final salt = [for (var i = 0; i < 16; i++) r.nextInt(256)];
    return LockConfig(
      pinLength: pin.length,
      salt: salt,
      hash: await _derive(pin, salt, cost),
      cost: cost,
      biometrics: base?.biometrics ?? false,
      timeout: base?.timeout ?? LockTimeout.oneMinute,
    );
  }

  Future<bool> matches(LockConfig c, String pin) async =>
      constantTimeBytesEquality.equals(c.hash, await _derive(pin, c.salt, c.cost));

  static Future<List<int>> _derive(String pin, List<int> salt, PinCost cost) =>
      Isolate.run(() async {
        final key = await Argon2id(
          parallelism: 1,
          memory: cost.memoryKib,
          iterations: cost.iterations,
          hashLength: 32,
        ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
        return key.extractBytes();
      });
}
