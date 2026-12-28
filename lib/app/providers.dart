import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/date/local_date.dart';
import '../core/security/secret_store.dart';
import '../data/backup/backup_service.dart';
import '../data/db/database.dart';
import '../data/repositories/account_repo.dart';
import '../data/repositories/budget_repo.dart';
import '../data/repositories/category_repo.dart';
import '../data/repositories/models.dart';
import '../data/repositories/recurring_repo.dart';
import '../data/repositories/report_repo.dart';
import '../data/repositories/settings_repo.dart';
import '../data/repositories/transaction_repo.dart';
import '../data/vault/vault.dart';

// ------------------------------------------------------------------ altyapı

final secretStoreProvider = Provider<SecretStore>((_) => const KeystoreSecretStore());

/// Bugünün yerel tarihi. Gece yarısında ve uygulama öne gelince yenilenir;
/// buna bağlı tüm depolar ve akışlar da kendiliğinden yenilenir.
final todayProvider = NotifierProvider<TodayNotifier, LocalDate>(TodayNotifier.new);

class TodayNotifier extends Notifier<LocalDate> {
  Timer? _timer;

  @override
  LocalDate build() {
    final listener = AppLifecycleListener(onResume: refresh);
    ref.onDispose(() {
      listener.dispose();
      _timer?.cancel();
    });
    _schedule();
    return LocalDate.fromDateTime(DateTime.now());
  }

  void refresh() {
    state = LocalDate.fromDateTime(DateTime.now());
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 1);
    _timer = Timer(midnight.difference(now), refresh);
  }
}

final vaultProvider = FutureProvider<Vault>((ref) async => Vault(
      directory: await getApplicationSupportDirectory(),
      secrets: ref.watch(secretStoreProvider),
    ));

/// Açık veritabanı. Ekranlar bunu değil, [dbProvider] üzerinden depoları kullanır.
final databaseProvider =
    AsyncNotifierProvider<DatabaseController, AppDatabase>(DatabaseController.new,
        // Açılamayan veritabanını kendiliğinden yeniden denemek hatayı gizler.
        retry: (_, _) => null);

class DatabaseController extends AsyncNotifier<AppDatabase> {
  AppDatabase? _open;

  @override
  Future<AppDatabase> build() async {
    ref.onDispose(() => _open?.close());
    return _openDb(await ref.watch(vaultProvider.future));
  }

  Future<AppDatabase> _openDb(Vault vault) async {
    final db = await vault.open();
    _open = db;
    LocalDate today() => ref.read(todayProvider);
    await RecurringRepo(db, today).generateDue();
    await TransactionRepo(db, today).postDue();
    return db;
  }

  /// Doğrulanmış yedeği yerine koyar ve veritabanını yeniden açar.
  Future<void> restore(BackupService service, OpenedBackup backup) => _swap(() => service.apply(backup));

  /// Tüm verileri kalıcı olarak siler; uygulama karşılama ekranına döner.
  Future<void> wipe() async {
    final vault = await ref.read(vaultProvider.future);
    await _swap(vault.destroy);
  }

  /// [change] başarısız olursa eski veritabanı yeniden açılır ve hata iletilir.
  Future<void> _swap(Future<void> Function() change) async {
    final vault = await ref.read(vaultProvider.future);
    state = const AsyncLoading();
    await _open?.close();
    _open = null;
    try {
      await change();
    } finally {
      state = await AsyncValue.guard(() => _openDb(vault));
    }
  }
}

/// Yalnızca veritabanı hazırken (bkz. `DbGate`) okunur.
final dbProvider = Provider<AppDatabase>((ref) => ref.watch(databaseProvider).requireValue);

final backupServiceProvider = FutureProvider<BackupService>((ref) async {
  final vault = await ref.watch(vaultProvider.future);
  return BackupService(vault: vault, tempDirectory: Directory(vault.directory.path));
});

// ------------------------------------------------------------------- depolar

LocalDate Function() _today(Ref ref) {
  final day = ref.watch(todayProvider);
  return () => day;
}

final accountRepoProvider =
    Provider((ref) => AccountRepo(ref.watch(dbProvider), _today(ref)));
final transactionRepoProvider =
    Provider((ref) => TransactionRepo(ref.watch(dbProvider), _today(ref)));
final recurringRepoProvider =
    Provider((ref) => RecurringRepo(ref.watch(dbProvider), _today(ref)));
final budgetRepoProvider =
    Provider((ref) => BudgetRepo(ref.watch(dbProvider), _today(ref)));
final categoryRepoProvider = Provider((ref) => CategoryRepo(ref.watch(dbProvider)));
final reportRepoProvider = Provider((ref) => ReportRepo(ref.watch(dbProvider)));
final settingsRepoProvider = Provider((ref) => SettingsRepo(ref.watch(dbProvider)));

// ------------------------------------------------------------------- akışlar

final settingsProvider =
    StreamProvider<AppSettings>((ref) => ref.watch(settingsRepoProvider).watch());

/// Açık hesaplar ve bakiyeleri.
final balancesProvider = StreamProvider<List<AccountBalance>>(
    (ref) => ref.watch(accountRepoProvider).watchBalances());

/// Arşivlenenler dâhil.
final allBalancesProvider = StreamProvider<List<AccountBalance>>(
    (ref) => ref.watch(accountRepoProvider).watchBalances(includeArchived: true));

final cardsProvider = StreamProvider<List<CardSummary>>(
    (ref) => ref.watch(accountRepoProvider).watchCards());

final cardProvider = StreamProvider.autoDispose.family<CardSummary?, String>(
    (ref, id) => ref.watch(accountRepoProvider).watchCard(id));

/// Açık kategoriler.
final categoriesProvider = StreamProvider.family<List<Category>, CategoryKind>(
    (ref, kind) => ref.watch(categoryRepoProvider).watch(kind: kind));

/// Arşivlenenler dâhil.
final allCategoriesProvider = StreamProvider.family<List<Category>, CategoryKind>(
    (ref, kind) => ref.watch(categoryRepoProvider).watch(kind: kind, includeArchived: true));

final monthTotalsProvider = StreamProvider.autoDispose.family<MonthTotals, YearMonth>(
    (ref, m) => ref.watch(reportRepoProvider).watchMonth(m));

/// Ayın giderleri, büyükten küçüğe kategori kategori.
final monthExpensesProvider = StreamProvider.autoDispose.family<List<CategoryTotal>, YearMonth>(
    (ref, m) => ref.watch(reportRepoProvider).watchCategories(m, m, CategoryKind.expense));

final budgetsProvider = StreamProvider.autoDispose.family<List<BudgetStatus>, YearMonth>(
    (ref, m) => ref.watch(budgetRepoProvider).watch(m));

final recentTxProvider = StreamProvider<List<TxView>>(
    (ref) => ref.watch(transactionRepoProvider).watchRecent());

final pendingTxProvider = StreamProvider<List<TxView>>(
    (ref) => ref.watch(transactionRepoProvider).watchPending());

final txProvider = StreamProvider.autoDispose.family<TxView?, String>(
    (ref, id) => ref.watch(transactionRepoProvider).watchById(id));

final txListProvider = StreamProvider.autoDispose
    .family<List<TxView>, ({TxFilter filter, int? limit})>((ref, a) =>
        ref.watch(transactionRepoProvider).watch(a.filter, limit: a.limit));

final installmentsProvider = StreamProvider.autoDispose.family<List<Tx>, String>(
    (ref, planId) => ref.watch(transactionRepoProvider).watchInstallments(planId));

final rulesProvider = StreamProvider<List<RuleView>>(
    (ref) => ref.watch(recurringRepoProvider).watch());

final hasAnyTxProvider =
    StreamProvider<bool>((ref) => ref.watch(reportRepoProvider).watchHasAny());
