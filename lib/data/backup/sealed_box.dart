import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

enum BackupError {
  notABackup,

  /// AES-GCM etiketi tutmadı: parola yanlış ya da dosya bozuk (ayırt edilemez).
  wrongPasswordOrCorrupt,

  /// Yedek, uygulamanın daha yeni bir sürümüyle alınmış.
  newerVersion,
}

class BackupException implements Exception {
  const BackupException(this.error);
  final BackupError error;
  @override
  String toString() => 'BackupException(${error.name})';
}

/// Argon2id maliyeti. Değerler dosya başlığında taşınır; ileride artırılabilir.
class KdfCost {
  const KdfCost({this.memoryKib = 19456, this.iterations = 2});
  final int memoryKib;
  final int iterations;
}

/// `.yedek` dosya biçimi:
/// `PDENGYD1` | başlık uzunluğu (uint32 BE) | başlık JSON | nonce(12) | şifreli veri | etiket(16)
///
/// Anahtar Argon2id ile paroladan türetilir, veri AES-256-GCM ile şifrelenir,
/// başlık ek doğrulanmış veridir (değiştirilirse açılmaz).
abstract final class SealedBox {
  static final Uint8List magic = ascii.encode('PDENGYD1');
  static final _aes = AesGcm.with256bits();

  static Future<Uint8List> seal(
    Uint8List plain,
    String password, {
    required int schemaVersion,
    KdfCost cost = const KdfCost(),
  }) async {
    final r = Random.secure();
    List<int> bytes(int n) => [for (var i = 0; i < n; i++) r.nextInt(256)];
    final salt = bytes(16);
    final header = utf8.encode(jsonEncode({
      'schema_version': schemaVersion,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'kdf': 'argon2id',
      'm': cost.memoryKib,
      't': cost.iterations,
      'p': 1,
      'salt': base64.encode(salt),
    }));
    final box = await _aes.encrypt(plain,
        secretKey: await _derive(password, salt, cost), nonce: bytes(12), aad: header);
    return (BytesBuilder(copy: false)
          ..add(magic)
          ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
          ..add(header)
          ..add(box.nonce)
          ..add(box.cipherText)
          ..add(box.mac.bytes))
        .takeBytes();
  }

  static Future<({Uint8List plain, int schemaVersion, DateTime? createdAt})> open(
      Uint8List data, String password) async {
    if (data.length < magic.length + 4) throw const BackupException(BackupError.notABackup);
    for (var i = 0; i < magic.length; i++) {
      if (data[i] != magic[i]) throw const BackupException(BackupError.notABackup);
    }
    final headerLength = ByteData.sublistView(data, magic.length).getUint32(0);
    final bodyStart = magic.length + 4 + headerLength;
    if (headerLength > 4096 || data.length < bodyStart + 28) {
      throw const BackupException(BackupError.wrongPasswordOrCorrupt);
    }
    final header = Uint8List.sublistView(data, magic.length + 4, bodyStart);
    try {
      final h = jsonDecode(utf8.decode(header)) as Map<String, dynamic>;
      final cost = KdfCost(memoryKib: h['m'] as int, iterations: h['t'] as int);
      // Kötü niyetli dosya belleği tüketemesin.
      if (h['kdf'] != 'argon2id' ||
          cost.memoryKib < 8 || cost.memoryKib > 262144 ||
          cost.iterations < 1 || cost.iterations > 16) {
        throw const FormatException();
      }
      final plain = await _aes.decrypt(
        SecretBox(
          Uint8List.sublistView(data, bodyStart + 12, data.length - 16),
          nonce: Uint8List.sublistView(data, bodyStart, bodyStart + 12),
          mac: Mac(Uint8List.sublistView(data, data.length - 16)),
        ),
        secretKey: await _derive(password, base64.decode(h['salt'] as String), cost),
        aad: header,
      );
      return (
        plain: Uint8List.fromList(plain),
        schemaVersion: h['schema_version'] as int,
        createdAt: DateTime.tryParse(h['created_at'] as String? ?? ''),
      );
    } on SecretBoxAuthenticationError {
      throw const BackupException(BackupError.wrongPasswordOrCorrupt);
    } on FormatException {
      throw const BackupException(BackupError.wrongPasswordOrCorrupt);
    } on TypeError {
      throw const BackupException(BackupError.wrongPasswordOrCorrupt);
    }
  }

  static Future<SecretKey> _derive(String password, List<int> salt, KdfCost c) => Argon2id(
        parallelism: 1,
        memory: c.memoryKib,
        iterations: c.iterations,
        hashLength: 32,
      ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
}
