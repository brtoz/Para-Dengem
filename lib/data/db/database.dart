import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:uuid/uuid.dart';

import '../../core/date/local_date.dart';
import '../../core/date/recurrence.dart';
import '../../core/text/turkish.dart';
import 'seed.dart';
import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// Zaman sıralı kimlik (UUID v7).
String newId() => _uuid.v7();

String nowUtc() => DateTime.now().toUtc().toIso8601String();

@DriftDatabase(tables: [
  Accounts,
  CreditCardSettings,
  Categories,
  InstallmentPlans,
  RecurringRules,
  Transactions,
  Budgets,
  Settings,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// [file]'ı 256 bitlik ham anahtarla ([keyHex], 64 hane) şifreli açar.
  factory AppDatabase.encrypted(File file, String keyHex, {bool background = true}) {
    // Geri yüklemede aday dosya ayrı bir örnekle sınanır; ikisi aynı dosyayı kullanmaz.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    void setup(raw.Database db) => openEncrypted(db, keyHex);
    return AppDatabase(background
        ? NativeDatabase.createInBackground(file, setup: setup)
        : NativeDatabase(file, setup: setup));
  }

  /// Drift'in kendi `close()`'u bütün akış dinleyicilerinin bitmesini bekler. Ekranda
  /// olmayan sağlayıcıların abonelikleri duraklatılmıştır ve bitiş olayını hiç almaz;
  /// bu yüzden geri yükleme ve silme sonsuza dek beklerdi.
  @override
  // ignore: must_call_super
  Future<void> close() async {
    streamQueries.close().ignore();
    await executor.close();
  }

  /// Şema değiştikçe artırılır; yedek dosyası da bu numarayı taşır.
  static const currentSchemaVersion = 1;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final sql in _indexes) {
            await customStatement(sql);
          }
          await seedCategories(this);
        },
        beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
      );

  static const _indexes = [
    'CREATE INDEX idx_tx_date ON transactions (occurred_on)',
    'CREATE INDEX idx_tx_account ON transactions (account_id, occurred_on)',
    'CREATE INDEX idx_tx_to_account ON transactions (to_account_id, occurred_on)',
    'CREATE INDEX idx_tx_category ON transactions (category_id, occurred_on)',
    'CREATE INDEX idx_tx_statement ON transactions (statement_month, account_id)',
    'CREATE INDEX idx_tx_plan ON transactions (installment_plan_id)',
    // Silinmiş satırlar da dâhil: reddedilen dönem yeniden oluşmasın.
    'CREATE UNIQUE INDEX ux_tx_recurring ON transactions (recurring_rule_id, occurrence_on)',
    // SQLite'ta NULL'lar birbirinden farklı sayılır; toplam bütçe için COALESCE gerekir.
    "CREATE UNIQUE INDEX ux_budget ON budgets (COALESCE(category_id, ''), start_month) "
        'WHERE deleted_at IS NULL',
  ];
}

/// Ham bağlantıya anahtarı verir ve gerçekten şifreli kütüphanede olduğumuzu doğrular.
void openEncrypted(raw.Database db, String keyHex) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex)) {
    throw ArgumentError('Anahtar 64 onaltılık hane olmalı');
  }
  // Dart, yerel kütüphane yüklenemezse sessizce sistemin düz SQLite'ına düşebilir.
  if (db.select('PRAGMA cipher').isEmpty) {
    throw StateError('Şifreli SQLite kütüphanesi yüklenemedi');
  }
  db
    ..execute("PRAGMA cipher = 'sqlcipher'")
    ..execute('PRAGMA legacy = 4')
    ..execute("PRAGMA key = \"x'$keyHex'\"")
    // Yanlış anahtar burada hata verir.
    ..select('SELECT count(*) FROM sqlite_master')
    ..createFunction(
      functionName: 'tr_fold',
      argumentCount: const raw.AllowedArgumentCount(1),
      deterministic: true,
      function: (args) => Turkish.fold((args[0] as String?) ?? ''),
    );
}
