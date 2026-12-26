import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw;

import '../../core/security/secret_store.dart';
import '../db/database.dart';

enum VaultError {
  /// Dosya var ama Keystore'daki anahtar yok; veriler yalnızca yedekten dönebilir.
  keyMissing,

  /// Dosya bu anahtarla açılamıyor ya da bozuk.
  cannotOpen,
}

class VaultException implements Exception {
  const VaultException(this.error, [this.cause]);
  final VaultError error;
  final Object? cause;
  @override
  String toString() => 'VaultException(${error.name})';
}

/// 256 bit rastgele anahtar, 64 onaltılık hane.
String randomKeyHex() {
  final r = Random.secure();
  return [for (var i = 0; i < 32; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

/// Şifreli veritabanı dosyasının ve cihaz anahtarının sahibi.
class Vault {
  Vault({required this.directory, required this.secrets, this.background = true});

  final Directory directory;
  final SecretStore secrets;

  /// Testlerde `false`: veritabanı aynı izolatta açılır.
  final bool background;

  static const _keyName = 'db_key';

  File get file => File(p.join(directory.path, 'para_dengem.db'));
  File get _old => File(p.join(directory.path, 'para_dengem.db.old'));

  Future<AppDatabase> open() async {
    // Geri yükleme iki yeniden adlandırma arasında kesildiyse eskiye dön.
    if (!file.existsSync() && _old.existsSync()) _old.renameSync(file.path);

    var key = await secrets.read(_keyName);
    if (key == null) {
      if (file.existsSync()) throw const VaultException(VaultError.keyMissing);
      key = randomKeyHex();
      await secrets.write(_keyName, key);
    }
    final db = AppDatabase.encrypted(file, key, background: background);
    try {
      await db.customSelect('SELECT 1').get();
    } catch (e) {
      await db.close();
      throw VaultException(VaultError.cannotOpen, e);
    }
    if (_old.existsSync()) _old.deleteSync();
    // Uygulama yedekleme sırasında kapatıldıysa kalan (şifreli) geçici dosyalar.
    for (final f in directory.listSync().whereType<File>()) {
      if (RegExp(r'^yedek-.*\.tmp').hasMatch(p.basename(f.path))) f.deleteSync();
    }
    return db;
  }

  Future<String?> readKey() => secrets.read(_keyName);

  /// [candidate]'i ([candidateKey] ile şifreli) cihaz anahtarına çevirip mevcut
  /// dosyanın yerine koyar. Çağırmadan önce açık veritabanı kapatılmalıdır.
  /// Aday dosya açılamıyorsa mevcut veriye dokunulmaz.
  Future<void> replaceWith(File candidate, String candidateKey) async {
    var key = await readKey();
    if (key == null) {
      key = randomKeyHex();
      await secrets.write(_keyName, key);
    }
    rekeyFile(candidate, candidateKey, key);

    // Migration'lar yer değiştirmeden önce aday üzerinde çalışsın.
    final probe = AppDatabase.encrypted(candidate, key, background: background);
    try {
      await probe.customSelect('SELECT count(*) FROM transactions').get();
    } finally {
      await probe.close();
    }

    if (_old.existsSync()) _old.deleteSync();
    if (file.existsSync()) file.renameSync(_old.path);
    candidate.renameSync(file.path);
  }

  /// "Tüm verileri sil": dosya ve anahtar kalıcı olarak gider.
  Future<void> destroy() async {
    for (final f in [file, _old, File('${file.path}-journal'), File('${file.path}-wal'), File('${file.path}-shm')]) {
      if (f.existsSync()) f.deleteSync();
    }
    await secrets.delete(_keyName);
  }
}

/// Dosyayı düz metne hiç çevirmeden yeni anahtarla yeniden şifreler.
void rekeyFile(File f, String from, String to) {
  final db = raw.sqlite3.open(f.path);
  try {
    openEncrypted(db, from);
    final check = db.select('PRAGMA integrity_check').first.values.first;
    if (check != 'ok') throw StateError('integrity_check: $check');
    if (from != to) db.execute("PRAGMA rekey = \"x'$to'\"");
  } finally {
    db.close();
  }
}
