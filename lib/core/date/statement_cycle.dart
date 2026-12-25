import 'local_date.dart';

/// Kredi kartı ekstre takvimi (§8.2/6).
class StatementCycle {
  const StatementCycle({
    required this.statementDay,
    this.dueOffsetDays = 10,
    this.dueDay,
    this.cutoffInclusive = true,
  })  : assert(statementDay >= 1 && statementDay <= 31),
        assert(dueDay == null || (dueDay >= 1 && dueDay <= 31));

  /// Ayın kaçında kesiliyor (1–31).
  final int statementDay;

  /// Kesimden kaç gün sonra son ödeme; [dueDay] verilmişse yok sayılır.
  final int dueOffsetDays;

  /// Son ödeme her ay sabit bir gündeyse o gün.
  final int? dueDay;

  /// Kesim günü harcaması o günkü ekstreye girer mi?
  final bool cutoffInclusive;

  LocalDate closingDate(YearMonth m) => m.clampDay(statementDay);

  /// Verilen gün yapılan harcamanın yazılacağı ekstre ayı.
  YearMonth statementMonthOf(LocalDate d) {
    final closing = closingDate(d.yearMonth);
    final inThisMonth = cutoffInclusive ? d <= closing : d < closing;
    return inThisMonth ? d.yearMonth : d.yearMonth.addMonths(1);
  }

  LocalDate dueDate(YearMonth m) {
    final closing = closingDate(m);
    final fixed = dueDay;
    if (fixed == null) return closing.addDays(dueOffsetDays);
    final sameMonth = m.clampDay(fixed);
    return sameMonth > closing ? sameMonth : m.addMonths(1).clampDay(fixed);
  }

  /// [today] itibarıyla kesilmiş son ekstre.
  YearMonth lastClosed(LocalDate today) => statementMonthOf(today).addMonths(-1);
}
