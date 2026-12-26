import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../db/database.dart';
import '../vault/vault.dart';
import 'sealed_box.dart';

/// Şifreli yedek. Veritabanı dosyası, yedeğe özel rastgele bir anahtarla şifreli
/// kalır; o anahtar da parolayla korunan kutunun içindedir. Böylece diske hiçbir
/// aşamada düz veri yazılmaz ve cihaz anahtarı yedeğe girmez.
class BackupService {
  BackupService({required this.vault, required this.tempDirectory, this.cost = const KdfCost()});
  final Vault vault;
  final Directory tempDirectory;
  final KdfCost cost;

  static const minPasswordLength = 8;

  Future<Uint8List> create(AppDatabase db, String password) async {
    final tmp = _temp();
    try {
      final deviceKey = (await vault.readKey())!;
      // VACUUM INTO çıktısı ana veritabanının anahtarıyla şifrelidir.
      await db.customStatement('VACUUM INTO ?', [tmp.path]);
      final path = tmp.path;
      final c = cost;
      return await Isolate.run(() async {
        final f = File(path);
        final key = randomKeyHex();
        rekeyFile(f, deviceKey, key);
        final payload = (BytesBuilder(copy: false)
              ..add(ascii.encode(key))
              ..add(f.readAsBytesSync()))
            .takeBytes();
        return SealedBox.seal(payload, password,
            schemaVersion: AppDatabase.currentSchemaVersion, cost: c);
      });
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  /// Parolayı ve dosyayı doğrular; mevcut veriye dokunmaz.
  Future<OpenedBackup> verify(Uint8List data, String password) async {
    final tmp = _temp();
    final path = tmp.path;
    try {
      final (key, createdAt) = await Isolate.run(() async {
        final opened = await SealedBox.open(data, password);
        if (opened.schemaVersion > AppDatabase.currentSchemaVersion) {
          throw const BackupException(BackupError.newerVersion);
        }
        final key = ascii.decode(Uint8List.sublistView(opened.plain, 0, 64));
        final f = File(path)
          ..writeAsBytesSync(Uint8List.sublistView(opened.plain, 64), flush: true);
        rekeyFile(f, key, key); // Bütünlük denetimi.
        return (key, opened.createdAt);
      });
      return OpenedBackup._(tmp, key, createdAt);
    } on BackupException {
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    } catch (_) {
      if (tmp.existsSync()) tmp.deleteSync();
      throw const BackupException(BackupError.wrongPasswordOrCorrupt);
    }
  }

  /// [verify] edilmiş yedeği yerine koyar. Açık veritabanı önceden kapatılmalıdır.
  Future<void> apply(OpenedBackup b) async {
    try {
      await vault.replaceWith(b._file, b._key);
    } finally {
      b.discard();
    }
  }

  // Aynı dizinde: yeniden adlandırma atomik olsun, önbellek temizliği silmesin.
  File _temp() => File(p.join(tempDirectory.path, 'yedek-${newId()}.tmp'));
}

class OpenedBackup {
  OpenedBackup._(this._file, this._key, this.createdAt);
  final File _file;
  final String _key;

  /// Yedeğin alındığı an.
  final DateTime? createdAt;

  void discard() {
    if (_file.existsSync()) _file.deleteSync();
  }
}
