import 'package:drift/drift.dart';

import '../../core/date/local_date.dart';
import '../../core/money/money.dart';
import '../db/database.dart';
import 'models.dart';

/// Aylık toplamlar (§8.3). Transferler hiçbir toplama girmez; ayın ileri tarihli
/// (`planned`) kayıtları girer, onay bekleyenler (`pending`) girmez.
class ReportRepo {
  ReportRepo(this._db);
  final AppDatabase _db;

  /// [from]–[to] arasındaki her ay için bir satır (boş aylar sıfırla).
  Stream<List<MonthTotals>> watchMonths(YearMonth from, YearMonth to) => _db
      .customSelect(
        '''
SELECT substr(occurred_on, 1, 7) AS m,
  SUM(CASE WHEN kind = 'income' THEN amount ELSE 0 END) AS inc,
  SUM(CASE WHEN kind = 'expense' THEN amount ELSE 0 END) AS exp
FROM transactions
WHERE deleted_at IS NULL AND status <> 'pending' AND kind <> 'transfer'
  AND occurred_on BETWEEN ?1 AND ?2
GROUP BY m''',
        variables: [
          Variable.withString(from.firstDay.iso),
          Variable.withString(to.lastDay.iso),
        ],
        readsFrom: {_db.transactions},
      )
      .watch()
      .map((rows) {
        final by = {for (final r in rows) r.read<String>('m'): r};
        return [
          for (var m = from; m <= to; m = m.addMonths(1))
            MonthTotals(m,
                income: by[m.iso]?.read<int>('inc') ?? 0,
                expense: by[m.iso]?.read<int>('exp') ?? 0),
        ];
      });

  Stream<MonthTotals> watchMonth(YearMonth m) => watchMonths(m, m).map((l) => l.single);

  /// Son [count] ay, [until] dâhil.
  Stream<List<MonthTotals>> watchTrend(YearMonth until, {int count = 6}) =>
      watchMonths(until.addMonths(1 - count), until);

  /// Büyükten küçüğe kategori dağılımı.
  Stream<List<CategoryTotal>> watchCategories(YearMonth from, YearMonth to, CategoryKind kind) {
    final sum = _db.transactions.amount.sum();
    final q = _db.select(_db.categories).join([
      innerJoin(_db.transactions, _db.transactions.categoryId.equalsExp(_db.categories.id),
          useColumns: false),
    ])
      ..addColumns([sum])
      ..where(_db.transactions.deletedAt.isNull() &
          _db.transactions.status.equalsValue(TxStatus.pending).not() &
          _db.transactions.kind.equals(kind.name) &
          _db.transactions.occurredOn.isBetweenValues(from.firstDay.iso, to.lastDay.iso))
      ..groupBy([_db.categories.id])
      ..orderBy([OrderingTerm.desc(sum), OrderingTerm.asc(_db.categories.id)]);
    return q.watch().map((rows) {
      final total = rows.fold(0, (s, r) => s + r.read(sum)!);
      return [
        for (final r in rows)
          CategoryTotal(
            category: r.readTable(_db.categories),
            amount: r.read(sum)!,
            perMille: Money.perMille(r.read(sum)!, total),
          ),
      ];
    });
  }

  Stream<bool> watchHasAny() => _db
      .customSelect(
          "SELECT EXISTS(SELECT 1 FROM transactions WHERE deleted_at IS NULL) AS x",
          readsFrom: {_db.transactions})
      .watchSingle()
      .map((r) => r.read<bool>('x'));
}
