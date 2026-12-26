import 'package:drift/drift.dart';

import '../../core/date/local_date.dart';
import '../../core/date/recurrence.dart';
import '../db/database.dart';
import 'account_repo.dart';
import 'models.dart';
import 'transaction_repo.dart';

class RecurringRepo {
  RecurringRepo(this._db, this._today);
  final AppDatabase _db;
  final LocalDate Function() _today;

  static Recurrence recurrenceOf(RecurringRule r) => Recurrence(
        frequency: r.frequency,
        start: r.startOn,
        interval: r.interval,
        byMonthDay: r.byMonthDay,
        end: r.endOn,
      );

  late final $AccountsTable _to = _db.alias(_db.accounts, 'to_acc');

  Stream<List<RuleView>> watch() {
    final r = _db.recurringRules;
    final q = _db.select(r).join([
      innerJoin(_db.accounts, _db.accounts.id.equalsExp(r.accountId)),
      leftOuterJoin(_to, _to.id.equalsExp(r.toAccountId)),
      leftOuterJoin(_db.categories, _db.categories.id.equalsExp(r.categoryId)),
    ])
      ..where(r.deletedAt.isNull())
      ..orderBy([OrderingTerm.asc(r.createdAt), OrderingTerm.asc(r.id)]);
    return q.watch().map((rows) => [
          for (final row in rows)
            () {
              final rule = row.readTable(r);
              return RuleView(
                rule: rule,
                account: row.readTable(_db.accounts),
                toAccount: row.readTableOrNull(_to),
                category: row.readTableOrNull(_db.categories),
                next: rule.isPaused
                    ? null
                    : recurrenceOf(rule)
                        .nextAfter(rule.lastGeneratedOn ?? rule.startOn.addDays(-1)),
              );
            }(),
        ]);
  }

  /// Kuralı kaydeder ve bugüne kadarki dönemleri hemen üretir. Kullanıcının az önce
  /// girdiği ilk dönem, kural onaylı modda olsa bile gerçekleşmiş sayılır.
  Future<String> add(RuleDraft d) => _db.transaction(() async {
        await _check(d);
        final id = newId();
        final now = nowUtc();
        await _db.into(_db.recurringRules).insert(RecurringRulesCompanion.insert(
              id: id,
              templateKind: d.template.kind,
              amount: d.template.amount,
              accountId: d.template.accountId,
              toAccountId: Value(d.template.toAccountId),
              categoryId: Value(d.template.categoryId),
              note: Value(d.template.note.trim()),
              frequency: d.frequency,
              interval: Value(d.interval),
              byMonthDay: Value(d.byMonthDay),
              startOn: d.template.date,
              endOn: Value(d.endOn),
              mode: d.mode,
              createdAt: now,
              updatedAt: now,
            ));
        await generateDue();
        await (_db.update(_db.transactions)
              ..where((t) =>
                  t.recurringRuleId.equals(id) & t.occurrenceOn.equalsValue(d.template.date)))
            .write(const TransactionsCompanion(status: Value(TxStatus.posted)));
        return id;
      });

  /// Yalnızca gelecek dönemleri etkiler. Takvim değişirse geçmişe dönük üretim
  /// yapılmaz: bugünden önceki dönemler işlenmiş sayılır.
  Future<void> update(String id, RuleDraft d) => _db.transaction(() async {
        final old = await _get(id);
        await _check(d, keepAccounts: {old.accountId, ?old.toAccountId});
        final yesterday = _today().addDays(-1);
        final last = old.lastGeneratedOn;
        final next = RecurringRulesCompanion(
          templateKind: Value(d.template.kind),
          amount: Value(d.template.amount),
          accountId: Value(d.template.accountId),
          toAccountId: Value(d.template.toAccountId),
          categoryId: Value(d.template.categoryId),
          note: Value(d.template.note.trim()),
          frequency: Value(d.frequency),
          interval: Value(d.interval),
          byMonthDay: Value(d.byMonthDay),
          startOn: Value(d.template.date),
          endOn: Value(d.endOn),
          mode: Value(d.mode),
          // Bugün işlenmiş sayılmaz: kural bugüne taşınmış olabilir. Bugünün işlemi
          // zaten varsa benzersiz dizin ikincisini engeller.
          lastGeneratedOn: Value(last == null || last > yesterday ? yesterday : last),
          updatedAt: Value(nowUtc()),
          version: Value(old.version + 1),
        );
        await (_db.update(_db.recurringRules)..where((r) => r.id.equals(id))).write(next);
        await generateDue();
      });

  /// Duraklatılan süredeki dönemler, devam edilince geriye dönük oluşturulmaz.
  Future<void> setPaused(String id, bool paused) => _db.transaction(() async {
        final r = await _get(id);
        if (r.isPaused == paused) return;
        if (!paused) {
          for (final a in [r.accountId, ?r.toAccountId]) {
            final acc = await (_db.select(_db.accounts)..where((t) => t.id.equals(a))).getSingle();
            if (acc.isArchived) throw const DomainException(DomainError.accountArchived);
          }
        }
        final yesterday = _today().addDays(-1);
        final last = r.lastGeneratedOn;
        await (_db.update(_db.recurringRules)..where((t) => t.id.equals(id))).write(
          RecurringRulesCompanion(
            isPaused: Value(paused),
            lastGeneratedOn: paused || (last != null && last > yesterday)
                ? const Value.absent()
                : Value(yesterday),
            updatedAt: Value(nowUtc()),
          ),
        );
        if (!paused) await generateDue();
      });

  /// Kural silinir; üretilmiş işlemler kalır, onay bekleyenler kaldırılır.
  Future<void> delete(String id) => _db.transaction(() async {
        final now = Value(nowUtc());
        await (_db.update(_db.recurringRules)..where((r) => r.id.equals(id)))
            .write(RecurringRulesCompanion(deletedAt: now, updatedAt: now));
        await (_db.update(_db.transactions)
              ..where((t) =>
                  t.recurringRuleId.equals(id) & t.status.equalsValue(TxStatus.pending)))
            .write(TransactionsCompanion(deletedAt: now, updatedAt: now));
      });

  /// Kaçırılan tüm dönemleri oluşturur (US-05). Tekrar çağrılması güvenlidir.
  Future<int> generateDue() => _db.transaction(() async {
        final today = _today();
        final rules = await (_db.select(_db.recurringRules)
              ..where((r) => r.deletedAt.isNull() & r.isPaused.equals(false)))
            .get();
        var created = 0;
        for (final r in rules) {
          final last = r.lastGeneratedOn;
          if (last != null && last >= today) continue;
          final card = await (_db.select(_db.creditCardSettings)
                ..where((c) => c.accountId.equals(r.accountId)))
              .getSingleOrNull();
          for (final day in recurrenceOf(r).occurrences(after: last, until: today)) {
            final now = nowUtc();
            final row = await _db.into(_db.transactions).insertReturningOrNull(
                  TransactionsCompanion.insert(
                    id: newId(),
                    kind: r.templateKind,
                    amount: r.amount,
                    accountId: r.accountId,
                    toAccountId: Value(r.toAccountId),
                    categoryId: Value(r.categoryId),
                    occurredOn: day,
                    note: Value(r.note),
                    statementMonth:
                        Value(card == null ? null : cycleOf(card).statementMonthOf(day)),
                    recurringRuleId: Value(r.id),
                    occurrenceOn: Value(day),
                    status: r.mode == RecurringMode.auto ? TxStatus.posted : TxStatus.pending,
                    createdAt: now,
                    updatedAt: now,
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
            if (row != null) created++;
          }
          await (_db.update(_db.recurringRules)..where((t) => t.id.equals(r.id)))
              .write(RecurringRulesCompanion(lastGeneratedOn: Value(today)));
        }
        return created;
      });

  Future<void> _check(RuleDraft d, {Set<String> keepAccounts = const {}}) async {
    if (d.template.installments != 1) {
      throw const DomainException(DomainError.installmentWithRecurring);
    }
    if (d.interval < 1 || (d.endOn != null && d.endOn! < d.template.date)) {
      throw const DomainException(DomainError.invalidRange);
    }
    await validateDraft(_db, d.template, keepAccounts: keepAccounts);
  }

  Future<RecurringRule> _get(String id) async =>
      await (_db.select(_db.recurringRules)
            ..where((r) => r.id.equals(id) & r.deletedAt.isNull()))
          .getSingleOrNull() ??
      (throw const DomainException(DomainError.notFound));
}
