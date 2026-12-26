import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/core/security/secret_store.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/db/seed.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/data/repositories/budget_repo.dart';
import 'package:para_dengem/data/repositories/category_repo.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/data/repositories/recurring_repo.dart';
import 'package:para_dengem/data/repositories/report_repo.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:para_dengem/data/repositories/transaction_repo.dart';
import 'package:para_dengem/data/vault/vault.dart';

LocalDate d(String iso) => LocalDate.parse(iso);
YearMonth ym(String iso) => YearMonth.parse(iso);

const grocery = 'cat-expense-grocery';
const salary = 'cat-income-salary';
const otherExpense = SeedIds.otherExpense;

/// Gerçek şifreli dosya üzerinde çalışan test ortamı (§10.1).
class TestEnv {
  TestEnv._(this.dir, this.vault, this.db, this.today);
  final Directory dir;
  final Vault vault;
  AppDatabase db;

  /// Testlerde ileri alınabilir "bugün".
  LocalDate today;

  late final accounts = AccountRepo(db, () => today);
  late final transactions = TransactionRepo(db, () => today);
  late final categories = CategoryRepo(db);
  late final recurring = RecurringRepo(db, () => today);
  late final budgets = BudgetRepo(db, () => today);
  late final reports = ReportRepo(db);
  late final settings = SettingsRepo(db);

  static Future<TestEnv> create({String today = '2026-05-15'}) async {
    final dir = Directory.systemTemp.createTempSync('para_dengem_test');
    final vault = Vault(directory: dir, secrets: MemorySecretStore(), background: false);
    return TestEnv._(dir, vault, await vault.open(), d(today));
  }

  Future<void> dispose() async {
    await db.close();
    dir.deleteSync(recursive: true);
  }

  Future<String> cash({String name = 'Nakit', int opening = 0}) => accounts.create(
      name: name, type: AccountType.cash, openingBalance: opening, color: 'teal', icon: 'wallet');

  Future<String> bank({String name = 'Banka', int opening = 0}) => accounts.create(
      name: name, type: AccountType.bank, openingBalance: opening, color: 'blue', icon: 'bank');

  Future<String> card({
    String name = 'Kart',
    int opening = 0,
    CardDraft settings = const CardDraft(statementDay: 10, creditLimit: 5000000),
  }) =>
      accounts.create(
          name: name,
          type: AccountType.creditCard,
          openingBalance: opening,
          color: 'violet',
          icon: 'card',
          card: settings);

  Future<String> expense(String account, int amount, String date,
          {String category = grocery, String note = '', int installments = 1}) =>
      transactions.add(TxDraft(
          kind: TxKind.expense,
          amount: amount,
          accountId: account,
          categoryId: category,
          date: d(date),
          note: note,
          installments: installments));

  Future<String> income(String account, int amount, String date, {String category = salary}) =>
      transactions.add(TxDraft(
          kind: TxKind.income,
          amount: amount,
          accountId: account,
          categoryId: category,
          date: d(date)));

  Future<String> transfer(String from, String to, int amount, String date) =>
      transactions.add(TxDraft(
          kind: TxKind.transfer,
          amount: amount,
          accountId: from,
          toAccountId: to,
          date: d(date)));

  Future<int> balance(String id) async => (await accounts.balanceOf(id))!.balance;
}

/// Tüm tabloların içeriğinin özeti; yedek → geri yükle eşitliği için (US-12).
Future<String> contentHash(AppDatabase db) async {
  final out = <Object?>[];
  final tables = db.allTables.map((t) => t.actualTableName).toList()..sort();
  for (final t in tables) {
    final rows = await db.customSelect('SELECT * FROM $t ORDER BY 1').get();
    out.add([t, for (final r in rows) r.data]);
  }
  return sha256.convert(utf8.encode(jsonEncode(out))).toString();
}
