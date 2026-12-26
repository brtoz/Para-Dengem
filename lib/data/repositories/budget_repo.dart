import 'package:drift/drift.dart';

import '../../core/date/local_date.dart';
import '../db/database.dart';
import 'models.dart';

class BudgetRepo {
  BudgetRepo(this._db, this._today);
  final AppDatabase _db;
  final LocalDate Function() _today;

  /// Ayın geçerli bütçeleri; toplam bütçe varsa ilk sırada (§8.3).
  Stream<List<BudgetStatus>> watch(YearMonth month) => _db
      .customSelect(
        '''
SELECT b.*, (SELECT COALESCE(SUM(t.amount), 0) FROM transactions t
    WHERE t.deleted_at IS NULL AND t.status <> 'pending' AND t.kind = 'expense'
      AND t.occurred_on BETWEEN ?2 AND ?3
      AND (b.category_id IS NULL OR t.category_id = b.category_id)) AS spent
FROM budgets b LEFT JOIN categories c ON c.id = b.category_id
WHERE b.deleted_at IS NULL AND b.amount > 0
  AND b.start_month = (SELECT MAX(x.start_month) FROM budgets x WHERE x.deleted_at IS NULL
    AND x.start_month <= ?1 AND x.category_id IS b.category_id)
ORDER BY b.category_id IS NOT NULL, c.sort_order, c.id''',
        variables: [
          Variable.withString(month.iso),
          Variable.withString(month.firstDay.iso),
          Variable.withString(month.lastDay.iso),
        ],
        readsFrom: {_db.budgets, _db.transactions, _db.categories},
      )
      .watch()
      .asyncMap((rows) async {
        final categories = {
          for (final c in await _db.select(_db.categories).get()) c.id: c,
        };
        return [
          for (final r in rows)
            () {
              final b = _db.budgets.map(r.data);
              final spent = r.read<int>('spent');
              return BudgetStatus(
                budget: b,
                category: categories[b.categoryId],
                spent: spent,
                dailyAllowance: dailyAllowance(b.amount - spent, month, _today()),
              );
            }(),
        ];
      });

  /// ⌊kalan ÷ ayın kalan günü (bugün dâhil)⌋; kalan ≤ 0 ise 0; başka ayda `null`.
  static int? dailyAllowance(int remaining, YearMonth month, LocalDate today) {
    if (today.yearMonth != month) return null;
    if (remaining <= 0) return 0;
    return remaining ~/ (month.lengthInDays - today.day + 1);
  }

  /// [month]'tan itibaren geçerli limit; önceki aylar eski limitini korur.
  /// [categoryId] boşsa toplam bütçe. [amount] 0 ise bütçe o aydan itibaren kalkar.
  Future<void> setLimit({String? categoryId, required YearMonth month, required int amount}) =>
      _db.transaction(() async {
        final now = nowUtc();
        if (amount == 0) {
          // "Bu ay ve sonrası için kalkar": ileri aylara konmuş limitler de gider.
          await (_db.update(_db.budgets)
                ..where((b) =>
                    b.deletedAt.isNull() &
                    b.startMonth.isBiggerThanValue(month.iso) &
                    (categoryId == null ? b.categoryId.isNull() : b.categoryId.equals(categoryId))))
              .write(BudgetsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
        }
        final existing = await (_db.select(_db.budgets)
              ..where((b) =>
                  b.deletedAt.isNull() &
                  b.startMonth.equalsValue(month) &
                  (categoryId == null ? b.categoryId.isNull() : b.categoryId.equals(categoryId))))
            .getSingleOrNull();
        if (existing != null) {
          await (_db.update(_db.budgets)..where((b) => b.id.equals(existing.id))).write(
              BudgetsCompanion(
                  amount: Value(amount),
                  // Limit değişti; eşikler yeni limite göre yeniden uyarabilsin.
                  alert80SentFor: const Value(null),
                  alert100SentFor: const Value(null),
                  updatedAt: Value(now),
                  version: Value(existing.version + 1)));
        } else {
          await _db.into(_db.budgets).insert(BudgetsCompanion.insert(
                id: newId(),
                categoryId: Value(categoryId),
                amount: amount,
                startMonth: month,
                createdAt: now,
                updatedAt: now,
              ));
        }
      });

  /// Önceki 3 ayın ortalama gideri; tam liraya yuvarlanır. Veri yoksa `null`.
  Future<int?> suggestion({String? categoryId, required YearMonth month}) async {
    final row = await _db.customSelect('''
SELECT SUM(CASE WHEN ?3 IS NULL OR category_id = ?3 THEN amount END) AS s,
   COUNT(DISTINCT substr(occurred_on, 1, 7)) AS n FROM transactions
WHERE deleted_at IS NULL AND status <> 'pending' AND kind = 'expense'
  AND occurred_on BETWEEN ?1 AND ?2''',
        variables: [
          Variable.withString(month.addMonths(-3).firstDay.iso),
          Variable.withString(month.addMonths(-1).lastDay.iso),
          Variable<String>(categoryId),
        ]).getSingle();
    final n = row.read<int>('n');
    final s = row.read<int?>('s');
    if (n == 0 || s == null) return null;
    return (s ~/ n + 50) ~/ 100 * 100;
  }

  /// İçinde bulunulan ayda %80/%100 eşiğini **yeni** aşan bütçeler. Dönenler
  /// gönderilmiş işaretlenir, aynı ay ikinci kez dönmez (US-06). Doğrudan %100
  /// aşılırsa yalnızca %100 uyarısı döner.
  Future<List<BudgetAlert>> takeAlerts() => _db.transaction(() async {
        final month = _today().yearMonth;
        final out = <BudgetAlert>[];
        for (final s in await watch(month).first) {
          final b = s.budget;
          if (s.spent >= s.limit && b.alert100SentFor != month) {
            out.add(BudgetAlert(s, 100));
            await _mark(b.id,
                BudgetsCompanion(alert80SentFor: Value(month), alert100SentFor: Value(month)));
          } else if (s.spent * 100 >= s.limit * 80 &&
              b.alert80SentFor != month &&
              b.alert100SentFor != month) {
            out.add(BudgetAlert(s, 80));
            await _mark(b.id, BudgetsCompanion(alert80SentFor: Value(month)));
          }
        }
        return out;
      });

  Future<void> _mark(String id, BudgetsCompanion c) =>
      (_db.update(_db.budgets)..where((b) => b.id.equals(id))).write(c);
}
