import 'package:drift/drift.dart';

import '../../core/date/local_date.dart';
import '../../core/date/statement_cycle.dart';
import '../../core/money/money.dart';
import '../../core/text/turkish.dart';
import '../db/database.dart';
import 'account_repo.dart';
import 'models.dart';

class TransactionRepo {
  TransactionRepo(this._db, this._today);
  final AppDatabase _db;
  final LocalDate Function() _today;

  // ---------------------------------------------------------------- okuma

  /// Yeni tarihten eskiye. Onay bekleyenler dâhil **değildir** (bkz. [watchPending]).
  Stream<List<TxView>> watch(TxFilter f, {int? limit}) {
    final t = _db.transactions;
    final q = _joined()..where(t.deletedAt.isNull() & t.status.equalsValue(TxStatus.pending).not());
    final text = Turkish.fold(f.text);
    if (text.isNotEmpty) {
      q.where(CustomExpression<bool>(
        '(instr(tr_fold("transactions"."note"), ${_quote(text)}) > 0 OR '
        'instr(tr_fold("categories"."name"), ${_quote(text)}) > 0)',
        watchedTables: [t, _db.categories],
      ));
    }
    if (f.kinds.isNotEmpty) q.where(t.kind.isInValues(f.kinds));
    if (f.categoryIds.isNotEmpty) q.where(t.categoryId.isIn(f.categoryIds));
    if (f.accountIds.isNotEmpty) {
      q.where(t.accountId.isIn(f.accountIds) | t.toAccountId.isIn(f.accountIds));
    }
    if (f.from != null) q.where(t.occurredOn.isBiggerOrEqualValue(f.from!.iso));
    if (f.to != null) q.where(t.occurredOn.isSmallerOrEqualValue(f.to!.iso));
    if (f.minAmount != null) q.where(t.amount.isBiggerOrEqualValue(f.minAmount!));
    if (f.maxAmount != null) q.where(t.amount.isSmallerOrEqualValue(f.maxAmount!));
    q.orderBy([OrderingTerm.desc(t.occurredOn), OrderingTerm.desc(t.createdAt), OrderingTerm.desc(t.id)]);
    if (limit != null) q.limit(limit);
    return q.watch().map((rows) => rows.map(_map).toList());
  }

  static String _quote(String s) => "'${s.replaceAll("'", "''")}'";

  /// Bugüne kadarki son işlemler (gelecek taksitler görünmez).
  Stream<List<TxView>> watchRecent({int limit = 5}) =>
      watch(TxFilter(to: _today()), limit: limit);

  Stream<TxView?> watchById(String id) => (_joined()
        ..where(_db.transactions.id.equals(id) & _db.transactions.deletedAt.isNull()))
      .watchSingleOrNull()
      .map((r) => r == null ? null : _map(r));

  /// Onay bekleyen tekrarlayanlar, eskiden yeniye (US-05).
  Stream<List<TxView>> watchPending() => (_joined()
        ..where(_db.transactions.deletedAt.isNull() &
            _db.transactions.status.equalsValue(TxStatus.pending))
        ..orderBy([OrderingTerm.asc(_db.transactions.occurredOn)]))
      .watch()
      .map((rows) => rows.map(_map).toList());

  /// Bir planın taksitleri, sırayla.
  Stream<List<Tx>> watchInstallments(String planId) => (_db.select(_db.transactions)
        ..where((t) => t.installmentPlanId.equals(planId) & t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm(expression: t.installmentNo)]))
      .watch();

  /// Kartta bir ekstre dönemindeki hareketler.
  Stream<List<TxView>> watchStatement(String accountId, YearMonth month) => (_joined()
        ..where(_db.transactions.accountId.equals(accountId) &
            _db.transactions.statementMonth.equalsValue(month) &
            _db.transactions.deletedAt.isNull() &
            _db.transactions.status.equalsValue(TxStatus.pending).not())
        ..orderBy([OrderingTerm.desc(_db.transactions.occurredOn), OrderingTerm.desc(_db.transactions.id)]))
      .watch()
      .map((rows) => rows.map(_map).toList());

  /// Karttaki, bitmemiş taksit planları ve kalan taksitleri.
  Stream<List<(InstallmentPlan, List<Tx>)>> watchActivePlans(String accountId) {
    final q = _db.select(_db.transactions).join([
      innerJoin(_db.installmentPlans,
          _db.installmentPlans.id.equalsExp(_db.transactions.installmentPlanId)),
    ])
      ..where(_db.transactions.accountId.equals(accountId) &
          _db.transactions.deletedAt.isNull() &
          _db.transactions.status.equalsValue(TxStatus.planned))
      ..orderBy([OrderingTerm.asc(_db.transactions.installmentNo)]);
    return q.watch().map((rows) {
      final out = <String, (InstallmentPlan, List<Tx>)>{};
      for (final r in rows) {
        final p = r.readTable(_db.installmentPlans);
        out.putIfAbsent(p.id, () => (p, [])).$2.add(r.readTable(_db.transactions));
      }
      return out.values.toList()
        ..sort((a, b) => b.$1.purchaseDate.compareTo(a.$1.purchaseDate));
    });
  }

  /// Son kullanılan, arşivlenmemiş kategori; yoksa "Diğer" (US-01).
  Future<String> lastUsedCategoryId(CategoryKind kind) async {
    final row = await _db.customSelect('''
SELECT c.id AS id FROM transactions t JOIN categories c ON c.id = t.category_id
WHERE t.kind = ?1 AND t.deleted_at IS NULL AND t.recurring_rule_id IS NULL
  AND c.is_archived = 0 AND c.deleted_at IS NULL
ORDER BY t.created_at DESC, t.id DESC LIMIT 1''',
        variables: [Variable.withString(kind.name)]).getSingleOrNull();
    if (row != null) return row.read<String>('id');
    return kind == CategoryKind.expense ? 'cat-expense-other' : 'cat-income-other';
  }

  /// En son kullanılan açık hesap; hiç işlem yoksa ilk açık hesap, o da yoksa `null`.
  Future<String?> lastUsedAccountId() async {
    final row = await _db.customSelect('''
SELECT a.id AS id FROM accounts a
WHERE a.is_archived = 0 AND a.deleted_at IS NULL
ORDER BY (SELECT MAX(t.created_at) FROM transactions t
  WHERE t.account_id = a.id AND t.deleted_at IS NULL AND t.recurring_rule_id IS NULL)
  DESC NULLS LAST, a.sort_order, a.id LIMIT 1''').getSingleOrNull();
    return row?.read<String>('id');
  }

  // ---------------------------------------------------------------- yazma

  /// Yeni işlem ya da taksit planı. Dönen kimlik işlemin (taksitte ilk taksitin) kimliğidir.
  Future<String> add(TxDraft d) => _db.transaction(() async {
        final acc = await _validate(d);
        return _insert(d, acc);
      });

  /// Düzenleme. Taksitli kayıtta [id] herhangi bir taksit olabilir; değişiklik
  /// planın tamamına uygulanır ve taksitler yeniden oluşturulur.
  Future<String> update(String id, TxDraft d) => _db.transaction(() async {
        final old = await _get(id);
        final acc = await _validate(d, keepAccounts: {old.accountId, ?old.toAccountId});
        if (old.installmentPlanId == null && d.installments == 1) {
          await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
            TransactionsCompanion(
              kind: Value(d.kind),
              amount: Value(d.amount),
              accountId: Value(d.accountId),
              toAccountId: Value(d.toAccountId),
              categoryId: Value(d.categoryId),
              occurredOn: Value(d.date),
              note: Value(d.note.trim()),
              statementMonth: Value(acc.cycle?.statementMonthOf(d.date)),
              status: Value(_statusFor(d.date)),
              updatedAt: Value(nowUtc()),
              version: Value(old.version + 1),
            ),
          );
          return id;
        }
        if (d.installments > 1 && old.recurringRuleId != null) {
          throw const DomainException(DomainError.installmentWithRecurring);
        }
        if (await _updatePlanDetails(old, d)) return id;
        await delete(id, wholePlan: true);
        return _insert(d, acc);
      });

  /// Taksit planında yalnızca kategori ya da not değiştiyse taksitlere dokunmaz.
  /// Plan yeniden kurulsaydı tek tek silinmiş taksitler geri gelir, borç artardı.
  Future<bool> _updatePlanDetails(Tx old, TxDraft d) async {
    final planId = old.installmentPlanId;
    if (planId == null) return false;
    final plan = await (_db.select(_db.installmentPlans)..where((p) => p.id.equals(planId)))
        .getSingle();
    if (d.kind != TxKind.expense ||
        d.amount != plan.totalAmount ||
        d.installments != plan.count ||
        d.date != plan.purchaseDate ||
        d.accountId != plan.accountId) {
      return false;
    }
    final now = Value(nowUtc());
    final category = d.categoryId == null ? const Value<String>.absent() : Value(d.categoryId!);
    final note = Value(d.note.trim());
    await (_db.update(_db.installmentPlans)..where((p) => p.id.equals(planId)))
        .write(InstallmentPlansCompanion(categoryId: category, note: note, updatedAt: now));
    await (_db.update(_db.transactions)
          ..where((t) => t.installmentPlanId.equals(planId) & t.deletedAt.isNull()))
        .write(TransactionsCompanion(categoryId: category, note: note, updatedAt: now));
    return true;
  }

  /// Yumuşak silme. Geri almak için dönen listeyi [restore]'a verin.
  Future<List<String>> delete(String id, {bool wholePlan = false}) =>
      _db.transaction(() async {
        final tx = await _get(id);
        final plan = tx.installmentPlanId;
        final ids = plan != null && wholePlan
            ? await (_db.select(_db.transactions)
                  ..where((t) => t.installmentPlanId.equals(plan) & t.deletedAt.isNull()))
                .map((t) => t.id)
                .get()
            : [id];
        await _setDeleted(ids, nowUtc());
        if (plan != null) await _syncPlanDeletion(plan);
        return ids;
      });

  Future<void> restore(List<String> ids) => _db.transaction(() async {
        await _setDeleted(ids, null);
        final plans = await (_db.selectOnly(_db.transactions, distinct: true)
              ..addColumns([_db.transactions.installmentPlanId])
              ..where(_db.transactions.id.isIn(ids) &
                  _db.transactions.installmentPlanId.isNotNull()))
            .map((r) => r.read(_db.transactions.installmentPlanId)!)
            .get();
        for (final p in plans) {
          await _syncPlanDeletion(p);
        }
        await postDue();
      });

  /// Onay bekleyen tekrarlayanı gerçekleştirir.
  Future<void> confirmPending(String id) => (_db.update(_db.transactions)
            ..where((t) => t.id.equals(id) & t.status.equalsValue(TxStatus.pending)))
          .write(TransactionsCompanion(
        status: const Value(TxStatus.posted),
        updatedAt: Value(nowUtc()),
      ));

  /// Günü gelen planlı kayıtları gerçekleşmiş yapar; açılışta ve gün dönümünde çağrılır.
  Future<int> postDue() => (_db.update(_db.transactions)
            ..where((t) =>
                t.status.equalsValue(TxStatus.planned) &
                t.deletedAt.isNull() &
                t.occurredOn.isSmallerOrEqualValue(_today().iso)))
          .write(TransactionsCompanion(
        status: const Value(TxStatus.posted),
        updatedAt: Value(nowUtc()),
      ));

  // ---------------------------------------------------------------- iç

  TxStatus _statusFor(LocalDate d) => d <= _today() ? TxStatus.posted : TxStatus.planned;

  Future<AccountBalance> _validate(TxDraft d, {Set<String> keepAccounts = const {}}) =>
      validateDraft(_db, d, keepAccounts: keepAccounts);

  Future<String> _insert(TxDraft d, AccountBalance acc) async {
    final now = nowUtc();
    final cycle = acc.cycle;
    if (d.installments == 1) {
      final id = newId();
      await _db.into(_db.transactions).insert(TransactionsCompanion.insert(
            id: id,
            kind: d.kind,
            amount: d.amount,
            accountId: d.accountId,
            toAccountId: Value(d.toAccountId),
            categoryId: Value(d.categoryId),
            occurredOn: d.date,
            occurredAt: Value(now),
            note: Value(d.note.trim()),
            statementMonth: Value(cycle?.statementMonthOf(d.date)),
            status: _statusFor(d.date),
            createdAt: now,
            updatedAt: now,
          ));
      return id;
    }

    final planId = newId();
    final first = cycle!.statementMonthOf(d.date);
    await _db.into(_db.installmentPlans).insert(InstallmentPlansCompanion.insert(
          id: planId,
          accountId: d.accountId,
          categoryId: d.categoryId!,
          totalAmount: d.amount,
          count: d.installments,
          purchaseDate: d.date,
          firstStatementMonth: first,
          note: Value(d.note.trim()),
          createdAt: now,
          updatedAt: now,
        ));
    final parts = Money.splitInstallments(d.amount, d.installments);
    final ids = [for (final _ in parts) newId()];
    await _db.batch((b) {
      for (final (i, amount) in parts.indexed) {
        final month = first.addMonths(i);
        final day = cycle.closingDate(month);
        b.insert(
            _db.transactions,
            TransactionsCompanion.insert(
              id: ids[i],
              kind: TxKind.expense,
              amount: amount,
              accountId: d.accountId,
              categoryId: Value(d.categoryId),
              occurredOn: day,
              occurredAt: Value(now),
              note: Value(d.note.trim()),
              installmentPlanId: Value(planId),
              installmentNo: Value(i + 1),
              statementMonth: Value(month),
              status: _statusFor(day),
              createdAt: now,
              updatedAt: now,
            ));
      }
    });
    return ids.first;
  }

  Future<Tx> _get(String id) async =>
      await (_db.select(_db.transactions)..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull() ??
      (throw const DomainException(DomainError.notFound));

  Future<void> _setDeleted(List<String> ids, String? at) =>
      (_db.update(_db.transactions)..where((t) => t.id.isIn(ids)))
          .write(TransactionsCompanion(deletedAt: Value(at), updatedAt: Value(nowUtc())));

  /// Hiç taksiti kalmayan plan da silinmiş sayılır.
  Future<void> _syncPlanDeletion(String planId) => _db.customUpdate(
        'UPDATE installment_plans SET updated_at = ?2, deleted_at = CASE WHEN EXISTS('
        'SELECT 1 FROM transactions WHERE installment_plan_id = ?1 AND deleted_at IS NULL) '
        'THEN NULL ELSE ?2 END WHERE id = ?1',
        variables: [Variable.withString(planId), Variable.withString(nowUtc())],
        updates: {_db.installmentPlans},
      );

  late final $AccountsTable _to = _db.alias(_db.accounts, 'to_acc');

  JoinedSelectStatement<HasResultSet, dynamic> _joined() =>
      _db.select(_db.transactions).join([
        innerJoin(_db.accounts, _db.accounts.id.equalsExp(_db.transactions.accountId)),
        leftOuterJoin(_to, _to.id.equalsExp(_db.transactions.toAccountId)),
        leftOuterJoin(
            _db.categories, _db.categories.id.equalsExp(_db.transactions.categoryId)),
        leftOuterJoin(_db.installmentPlans,
            _db.installmentPlans.id.equalsExp(_db.transactions.installmentPlanId)),
      ]);

  TxView _map(TypedResult r) => TxView(
        tx: r.readTable(_db.transactions),
        account: r.readTable(_db.accounts),
        toAccount: r.readTableOrNull(_to),
        category: r.readTableOrNull(_db.categories),
        plan: r.readTableOrNull(_db.installmentPlans),
      );
}

extension on AccountBalance {
  StatementCycle? get cycle => card == null ? null : cycleOf(card!);
}

/// İşlem ve tekrarlayan kural taslaklarının ortak denetimi. Kaynak hesabı döner.
/// [keepAccounts]: düzenlenen kaydın hâlihazırdaki hesapları; arşivli olabilirler.
Future<AccountBalance> validateDraft(AppDatabase db, TxDraft d,
    {Set<String> keepAccounts = const {}}) async {
  Never fail(DomainError e) => throw DomainException(e);
  if (d.amount <= 0 || d.amount > Money.max) fail(DomainError.amountRequired);

  Future<Account> account(String id) async {
    final a = await (db.select(db.accounts)
          ..where((a) => a.id.equals(id) & a.deletedAt.isNull()))
        .getSingleOrNull();
    if (a == null) fail(DomainError.notFound);
    if (a.isArchived && !keepAccounts.contains(id)) fail(DomainError.accountArchived);
    return a;
  }

  final acc = await account(d.accountId);
  if (d.kind == TxKind.transfer) {
    if (d.toAccountId == null) fail(DomainError.notFound);
    if (d.toAccountId == d.accountId) fail(DomainError.sameAccount);
    if (d.categoryId != null) fail(DomainError.categoryKindMismatch);
    await account(d.toAccountId!);
  } else {
    if (d.toAccountId != null) fail(DomainError.categoryKindMismatch);
    final c = d.categoryId == null
        ? null
        : await (db.select(db.categories)
              ..where((c) => c.id.equals(d.categoryId!) & c.deletedAt.isNull()))
            .getSingleOrNull();
    if (c == null) fail(DomainError.notFound);
    if (c.kind.name != d.kind.name) fail(DomainError.categoryKindMismatch);
  }

  final card = acc.type == AccountType.creditCard
      ? await (db.select(db.creditCardSettings)..where((c) => c.accountId.equals(acc.id)))
          .getSingleOrNull()
      : null;
  if (d.installments != 1) {
    if (d.installments < 2 || d.installments > 36) fail(DomainError.installmentCount);
    if (acc.type != AccountType.creditCard || d.kind != TxKind.expense) {
      fail(DomainError.installmentNeedsCard);
    }
    if (card == null) fail(DomainError.cardSettingsMissing);
    if (d.amount < d.installments) fail(DomainError.installmentAmountTooSmall);
  }
  return AccountBalance(account: acc, balance: 0, card: card);
}
