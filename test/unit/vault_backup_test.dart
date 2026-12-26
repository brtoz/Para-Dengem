import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:para_dengem/data/backup/backup_service.dart';
import 'package:para_dengem/data/backup/csv_exporter.dart';
import 'package:para_dengem/data/backup/sealed_box.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/data/vault/vault.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import '../support/fixtures.dart';

const fast = KdfCost(memoryKib: 64, iterations: 1);

bool contains(List<int> haystack, String needle) =>
    latin1.decode(haystack).contains(latin1.decode(utf8.encode(needle)));

void main() {
  late TestEnv env;
  late BackupService service;
  setUpAll(() => initializeDateFormatting('tr_TR'));
  setUp(() async {
    env = await TestEnv.create();
    service = BackupService(vault: env.vault, tempDirectory: env.dir, cost: fast);
  });
  tearDown(() => env.dispose());

  Future<void> fill() async {
    final bank = await env.bank(opening: 1000000);
    final card = await env.card();
    await env.expense(bank, 125050, '2026-05-01', note: 'GIZLINOT');
    await env.expense(card, 100000, '2026-05-02', installments: 3);
    await env.transfer(bank, card, 20000, '2026-05-14');
  }

  group('şifreleme', () {
    test('dosya düz SQLite ile açılamaz, içerik okunamaz', () async {
      await fill();
      final bytes = env.vault.file.readAsBytesSync();
      expect(contains(bytes, 'SQLite format 3'), isFalse);
      expect(contains(bytes, 'GIZLINOT'), isFalse);
      final plain = raw.sqlite3.open(env.vault.file.path);
      addTearDown(plain.close);
      expect(() => plain.select('SELECT * FROM transactions'), throwsA(isA<raw.SqliteException>()));
    });
    test('yanlış anahtar ve kayıp anahtar', () async {
      await fill();
      await env.db.close();
      final good = await env.vault.readKey();
      await env.vault.secrets.write('db_key', '0' * 64);
      await expectLater(env.vault.open(),
          throwsA(isA<VaultException>().having((e) => e.error, 'error', VaultError.cannotOpen)));
      await env.vault.secrets.delete('db_key');
      await expectLater(env.vault.open(),
          throwsA(isA<VaultException>().having((e) => e.error, 'error', VaultError.keyMissing)));
      expect(await env.vault.readKey(), isNull, reason: 'yeni anahtar üretilmemeli');
      await env.vault.secrets.write('db_key', good!);
      env.db = await env.vault.open();
    });
  });

  group('yedek (US-12)', () {
    test('başka cihaza geri yükle: içerik birebir aynı', () async {
      await fill();
      final hash = await contentHash(env.db);
      final data = await service.create(env.db, 'parola123');
      expect(contains(data, 'GIZLINOT'), isFalse);
      expect(contains(data, (await env.vault.readKey())!), isFalse);

      final other = await TestEnv.create();
      await other.cash(name: 'Silinecek');
      final s2 = BackupService(vault: other.vault, tempDirectory: other.dir, cost: fast);
      final opened = await s2.verify(data, 'parola123');
      await other.db.close();
      await s2.apply(opened);
      other.db = await other.vault.open();
      expect(await contentHash(other.db), hash);
      expect(other.dir.listSync().length, 1, reason: 'geçici dosya kalmamalı');
      await other.dispose();
    });
    test('yanlış parola, bozuk dosya, yabancı dosya, yeni sürüm: veri değişmez', () async {
      await fill();
      final hash = await contentHash(env.db);
      final data = await service.create(env.db, 'parola123');
      Matcher err(BackupError e) =>
          throwsA(isA<BackupException>().having((x) => x.error, 'error', e));

      await expectLater(
          service.verify(data, 'parola124'), err(BackupError.wrongPasswordOrCorrupt));
      final broken = Uint8List.fromList(data)..[data.length ~/ 2] ^= 1;
      await expectLater(
          service.verify(broken, 'parola123'), err(BackupError.wrongPasswordOrCorrupt));
      await expectLater(service.verify(Uint8List.sublistView(data, 0, 60), 'parola123'),
          err(BackupError.wrongPasswordOrCorrupt));
      await expectLater(service.verify(utf8.encode('merhaba dünya, bu yedek değil'), 'x'),
          err(BackupError.notABackup));
      final newer =
          await SealedBox.seal(Uint8List(100), 'parola123', schemaVersion: 99, cost: fast);
      await expectLater(service.verify(newer, 'parola123'), err(BackupError.newerVersion));
      expect(await contentHash(env.db), hash);
      expect(env.dir.listSync().length, 1);
    });
    test('kesilen geri yükleme açılışta eskiye döner', () async {
      await fill();
      final hash = await contentHash(env.db);
      await env.db.close();
      env.vault.file.renameSync('${env.vault.file.path}.old');
      env.db = await env.vault.open();
      expect(await contentHash(env.db), hash);
    });
    test('eski veritabanından kalan günlük geri yüklemeyi bozmaz', () async {
      await fill();
      final data = await service.create(env.db, 'parola123');
      final hash = await contentHash(env.db);
      final opened = await service.verify(data, 'parola123');
      expect(opened.createdAt!.difference(DateTime.now()).inMinutes, 0);
      // Yazma sürerken öldürülen uygulamanın gerçek (sıcak) günlüğü.
      final path = env.vault.file.path;
      await env.db.customStatement('PRAGMA cache_size = 1');
      late List<int> hot, half;
      await env.db.customStatement('BEGIN');
      await env.db.customStatement(
          "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 3000) "
          "INSERT INTO settings (key, value) SELECT 'k' || i, hex(randomblob(200)) FROM n");
      hot = File('$path-journal').readAsBytesSync();
      half = File(path).readAsBytesSync();
      await env.db.customStatement('ROLLBACK');
      await env.db.close();
      File(path).writeAsBytesSync(half);
      File('$path-journal').writeAsBytesSync(hot);
      await env.vault.secrets.delete('db_key');

      await service.apply(opened);
      env.db = await env.vault.open();
      expect(await contentHash(env.db), hash);
      expect(env.dir.listSync().length, 1);
    });
    test('destroy sonrası boş başlar', () async {
      await fill();
      await env.db.close();
      await env.vault.destroy();
      expect(env.dir.listSync().whereType<File>(), isEmpty);
      env.db = await env.vault.open();
      expect(await env.db.select(env.db.accounts).get(), isEmpty);
    });
  });

  test('CSV: BOM, noktalı virgül, virgüllü ondalık, kaçış ve formül koruması', () async {
    final bank = await env.bank(name: 'Şube; "Ana"');
    final card = await env.card();
    await env.expense(bank, 125050, '2026-05-01', note: '=1+1');
    await env.expense(card, 120000, '2026-05-02', installments: 12);
    final rows = await env.transactions.watch(const TxFilter()).first;
    final bytes = CsvExporter.encode(rows);
    expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    final lines = const LineSplitter().convert(utf8.decode(bytes));
    expect(lines.length, 14);
    expect(lines.last,
        "01.05.2026;Gider;1250,50;Market;\"Şube; \"\"Ana\"\"\";;'=1+1;;;Gerçekleşti");
    expect(lines[1], '10.04.2027;Gider;100,00;Market;Kart;;;12 / 12 taksit;Nisan 2027;Planlandı');
  });
}
