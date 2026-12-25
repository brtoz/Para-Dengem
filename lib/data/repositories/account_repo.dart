import 'dart:math';

import 'package:drift/drift.dart';

import '../../core/date/local_date.dart';
import '../../core/date/statement_cycle.dart';
import '../db/database.dart';
import 'models.dart';

StatementCycle cycleOf(CardSettings s) => StatementCycle(
      statementDay: s.statementDay,
      dueOffsetDays: s.dueOffsetDays,
      dueDay: s.dueDay,
      cutoffInclusive: s.cutoffInclusive,
    );

/// Kart ayarı formu.
class CardDraft {
  const CardDraft({
    required this.statementDay,
    this.dueOffsetDays = 10,
    this.dueDay,
    this.creditLimit,
    this.cutoffInclusive = true,
  });
  final int statementDay;
  final int dueOffsetDays;
  final int? dueDay;
  final int? creditLimit;
  final bool cutoffInclusive;
}

class AccountRepo {
  AccountRepo(this._db, this._today);
  final AppDatabase _db;
  final LocalDate Function() _today;

  Stream<List<Account>> watchAll({bool includeArchived = false}) {
    final q = _db.select(_db.accounts)
      ..where((a) => a.deletedAt.isNull())
      ..orderBy([(a) => OrderingTerm(expression: a.sortOrder), (a) => OrderingTerm(expression: a.id)]);
    if (!includeArchived) q.where((a) => a.isArchived.equals(false));
    return q.watch();
  }

  Stream<List<AccountBalance>> watchBalances({bool includeArchived = false}) => _db
      .customSelect(
        _balanceSql(includeArchived ? '' : 'AND a.is_archived = 0'),
        readsFrom: {_db.accounts, _db.transactions, _db.creditCardSettings},
      )
      .watch()
      .map((rows) => rows.map(_mapBalance).toList());

  Future<AccountBalance?> balanceOf(String id) async {
    final row = await _db
        .customSelect(_balanceSql('AND a.id = ?1'), variables: [Variable.withString(id)])
        .getSingleOrNull();
    return row == null ? null : _mapBalance(row);
  }

  /// §8.3. Kartta gelecek taksitler borca hemen girer; diğer her şeyde yalnızca
  /// gerçekleşen (`posted`) hareketler sayılır.
  static String _balanceSql(String where) => '''
SELECT a.*, c.account_id AS c_id, c.statement_day, c.due_offset_days, c.due_day,
  c.credit_limit, c.cutoff_inclusive,
  a.opening_balance
  + COALESCE((SELECT SUM(CASE WHEN t.kind = 'income' THEN t.amount ELSE -t.amount END)
      FROM transactions t WHERE t.account_id = a.id AND t.deleted_at IS NULL
      AND (t.status = 'posted' OR (t.status = 'planned' AND t.installment_plan_id IS NOT NULL
           AND a.type = 'credit_card'))), 0)
  + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.to_account_id = a.id
      AND t.deleted_at IS NULL AND t.status = 'posted'), 0) AS balance
FROM accounts a LEFT JOIN credit_card_settings c ON c.account_id = a.id
WHERE a.deleted_at IS NULL $where
ORDER BY a.sort_order, a.id''';

  AccountBalance _mapBalance(QueryRow r) => AccountBalance(
        account: _db.accounts.map(r.data),
        balance: r.read<int>('balance'),
        card: r.readNullable<String>('c_id') == null
            ? null
            : CardSettings(
                accountId: r.read<String>('c_id'),
                statementDay: r.read<int>('statement_day'),
                dueOffsetDays: r.read<int>('due_offset_days'),
                dueDay: r.readNullable<int>('due_day'),
                creditLimit: r.readNullable<int>('credit_limit'),
                cutoffInclusive: r.read<bool>('cutoff_inclusive'),
              ),
      );

  /// [openingBalance] kuruştur; kart borcu **negatif** verilir.
  Future<String> create({
    required String name,
    required AccountType type,
    required int openingBalance,
    required String color,
    required String icon,
    CardDraft? card,
  }) {
    if (type == AccountType.creditCard && card == null) {
      throw const DomainException(DomainError.cardSettingsMissing);
    }
    return _db.transaction(() async {
      final id = newId();
      final now = nowUtc();
      final order = await _db
          .customSelect('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM accounts')
          .map((r) => r.read<int>('n'))
          .getSingle();
      await _db.into(_db.accounts).insert(AccountsCompanion.insert(
            id: id,
            name: name.trim(),
            type: type,
            openingBalance: Value(openingBalance),
            color: color,
            icon: icon,
            sortOrder: Value(order),
            createdAt: now,
            updatedAt: now,
          ));
      if (type == AccountType.creditCard) await _writeCard(id, card!);
      return id;
    });
  }

  /// Hesap türü sonradan değiştirilemez; kart kuralları işlemlere işlenmiştir.
  Future<void> update(
    String id, {
    required String name,
    required int openingBalance,
    required String color,
    required String icon,
    CardDraft? card,
  }) =>
      _db.transaction(() async {
        final a = await _get(id);
        await _touch(
            id,
            a,
            AccountsCompanion(
              name: Value(name.trim()),
              openingBalance: Value(openingBalance),
              color: Value(color),
              icon: Value(icon),
            ));
        if (a.type == AccountType.creditCard && card != null) {
          await _writeCard(id, card);
          await _recomputeStatements(id);
        }
      });

  Future<bool> hasTransactions(String id) async {
    final row = await _db.customSelect(
      'SELECT EXISTS(SELECT 1 FROM transactions WHERE deleted_at IS NULL '
      'AND (account_id = ?1 OR to_account_id = ?1)) AS x',
      variables: [Variable.withString(id)],
    ).getSingle();
    return row.read<bool>('x');
  }

  /// İşlemi olan hesap silinemez, arşivlenir (US-03).
  Future<void> delete(String id) => _db.transaction(() async {
        if (await hasTransactions(id)) {
          throw const DomainException(DomainError.accountHasTransactions);
        }
        final now = nowUtc();
        await _touch(id, await _get(id), AccountsCompanion(deletedAt: Value(now)));
        await (_db.update(_db.recurringRules)
              ..where((r) => r.deletedAt.isNull() & (r.accountId.equals(id) | r.toAccountId.equals(id))))
            .write(RecurringRulesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      });

  /// Arşivlenen hesabın tekrarlayan kuralları da duraklatılır.
  Future<void> setArchived(String id, bool archived) => _db.transaction(() async {
        await _touch(id, await _get(id), AccountsCompanion(isArchived: Value(archived)));
        if (archived) {
          await (_db.update(_db.recurringRules)
                ..where((r) => r.accountId.equals(id) | r.toAccountId.equals(id)))
              .write(RecurringRulesCompanion(
                  isPaused: const Value(true), updatedAt: Value(nowUtc())));
        }
      });

  Future<void> reorder(List<String> ids) => _db.batch((b) {
        for (final (i, id) in ids.indexed) {
          b.update(_db.accounts, AccountsCompanion(sortOrder: Value(i), updatedAt: Value(nowUtc())),
              where: (a) => a.id.equals(id));
        }
      });

  Future<CardSettings?> cardSettings(String accountId) =>
      (_db.select(_db.creditCardSettings)..where((c) => c.accountId.equals(accountId)))
          .getSingleOrNull();

  /// Arşivlenmemiş tüm kartların dönem özeti.
  Stream<List<CardSummary>> watchCards() =>
      watchBalances().asyncMap((list) async => [
            for (final b in list)
              if (b.isCard) await _summary(b),
          ]);

  Stream<CardSummary?> watchCard(String id) =>
      watchBalances(includeArchived: true).asyncMap((list) async {
        final b = list.where((e) => e.account.id == id && e.isCard).firstOrNull;
        return b == null ? null : _summary(b);
      });

  Future<CardSummary> _summary(AccountBalance b) async {
    final s = b.card;
    if (s == null) {
      return CardSummary(
          account: b.account,
          totalDebt: b.debt,
          settings: null,
          cycle: null,
          dueStatement: null,
          openStatement: null,
          upcoming: const []);
    }
    final cycle = cycleOf(s);
    // Gelecek taksitler dâhil dönem bazında borçlandıran hareketler. İleri tarihli
    // normal harcamalar henüz borç değildir (watchBalances ile aynı kural).
    final rows = await _db.customSelect('''
SELECT statement_month AS m,
  SUM(CASE WHEN kind = 'income' THEN 0 ELSE amount END) AS charges,
  SUM(CASE WHEN kind = 'income' THEN amount ELSE 0 END) AS refunds
FROM transactions WHERE account_id = ?1 AND deleted_at IS NULL AND statement_month IS NOT NULL
  AND (status = 'posted' OR (status = 'planned' AND installment_plan_id IS NOT NULL))
GROUP BY statement_month ORDER BY statement_month''',
        variables: [Variable.withString(b.account.id)]).get();
    final paidRow = await _db.customSelect(
        "SELECT COALESCE(SUM(amount), 0) AS p FROM transactions "
        "WHERE to_account_id = ?1 AND deleted_at IS NULL AND status = 'posted'",
        variables: [Variable.withString(b.account.id)]).getSingle();

    final opening = b.account.openingBalance;
    var pool = paidRow.read<int>('p') + max<int>(0, opening);
    final charges = <YearMonth, int>{};
    for (final r in rows) {
      charges[YearMonth.parse(r.read<String>('m'))] = r.read<int>('charges');
      pool += r.read<int>('refunds');
    }

    final open = cycle.statementMonthOf(_today());
    final closed = open.addMonths(-1);

    // Ödeme ve iadeler en eski borçtan başlayarak düşülür.
    int settle(int amount) {
      final used = min(pool, amount);
      pool -= used;
      return amount - used;
    }

    var carried = settle(max(0, -opening));
    final remaining = <YearMonth, int>{};
    for (final m in charges.keys.toList()..sort()) {
      remaining[m] = settle(charges[m]!);
      if (m <= closed) carried += remaining[m]!;
    }

    StatementInfo info(YearMonth m, int rem) => StatementInfo(
          month: m,
          closingDate: cycle.closingDate(m),
          dueDate: cycle.dueDate(m),
          charges: charges[m] ?? 0,
          remaining: rem,
        );

    return CardSummary(
      account: b.account,
      totalDebt: b.debt,
      settings: s,
      cycle: cycle,
      dueStatement: info(closed, carried),
      openStatement: info(open, remaining[open] ?? 0),
      upcoming: [
        for (final m in charges.keys.toList()..sort())
          if (m > open && charges[m]! > 0) info(m, remaining[m]!),
      ],
    );
  }

  Future<Account> _get(String id) async =>
      await (_db.select(_db.accounts)..where((a) => a.id.equals(id) & a.deletedAt.isNull()))
          .getSingleOrNull() ??
      (throw const DomainException(DomainError.notFound));

  Future<void> _touch(String id, Account a, AccountsCompanion c) =>
      (_db.update(_db.accounts)..where((t) => t.id.equals(id)))
          .write(c.copyWith(updatedAt: Value(nowUtc()), version: Value(a.version + 1)));

  Future<void> _writeCard(String id, CardDraft c) => _db
      .into(_db.creditCardSettings)
      .insertOnConflictUpdate(CreditCardSettingsCompanion.insert(
        accountId: id,
        statementDay: c.statementDay,
        dueOffsetDays: Value(c.dueOffsetDays),
        dueDay: Value(c.dueDay),
        creditLimit: Value(c.creditLimit),
        cutoffInclusive: Value(c.cutoffInclusive),
      ));

  /// Kesim günü ya da kuralı değişince karttaki tüm hareketlerin dönemini yeniler.
  Future<void> _recomputeStatements(String id) async {
    final cycle = cycleOf((await cardSettings(id))!);
    final today = _today();
    final plans = {
      for (final p in await (_db.select(_db.installmentPlans)
            ..where((p) => p.accountId.equals(id) & p.deletedAt.isNull()))
          .get())
        p.id: p,
    };
    for (final p in plans.values) {
      await (_db.update(_db.installmentPlans)..where((t) => t.id.equals(p.id))).write(
          InstallmentPlansCompanion(
              firstStatementMonth: Value(cycle.statementMonthOf(p.purchaseDate))));
    }
    final txs = await (_db.select(_db.transactions)..where((t) => t.accountId.equals(id))).get();
    await _db.batch((b) {
      for (final t in txs) {
        final plan = plans[t.installmentPlanId];
        final TransactionsCompanion c;
        if (plan != null) {
          final m = cycle.statementMonthOf(plan.purchaseDate).addMonths(t.installmentNo! - 1);
          final day = cycle.closingDate(m);
          c = TransactionsCompanion(
            statementMonth: Value(m),
            occurredOn: Value(day),
            status: Value(day <= today ? TxStatus.posted : TxStatus.planned),
          );
        } else if (t.installmentPlanId != null) {
          continue; // Silinmiş plan.
        } else {
          c = TransactionsCompanion(statementMonth: Value(cycle.statementMonthOf(t.occurredOn)));
        }
        b.update(_db.transactions, c, where: (x) => x.id.equals(t.id));
      }
    });
  }
}
