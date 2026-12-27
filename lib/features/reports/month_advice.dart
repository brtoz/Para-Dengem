import 'dart:math' as math;

import '../../core/date/local_date.dart';
import '../../data/db/seed.dart';
import '../../data/db/tables.dart';
import '../../data/repositories/models.dart';

enum AdviceKind {
  noIncome,
  deficit,
  cardDebt,

  /// Ay bitmedi: ayı ekside kapatmamak için günlük sınır.
  pace,
  save,
  increase,
  budgetExceeded,
}

/// Tek bir bütçe önerisi. Hangi alanların dolu olduğu türe bağlıdır.
class Advice {
  const Advice(this.kind, {this.amount = 0, this.saving = 0, this.name, this.days = 0,
      this.date, this.accountId, this.coveredMonths, this.overruns = const []});
  final AdviceKind kind;
  final int amount;

  /// `deficit`: [name] kategorisini %10 azaltmanın getirisi.
  final int saving;
  final String? name;
  final int days;
  final LocalDate? date;

  /// `save`: varsa aktarılacak birikim hesabı; `cardDebt`: kart.
  final String? accountId;

  /// `save`: birikimin karşıladığı ay sayısı, onda bir (15 = 1,5 ay). Bilinmiyorsa `null`.
  final int? coveredMonths;

  /// `budgetExceeded`: aşılan bütün bütçeler; toplam bütçe (`name` boş) önde, sonra
  /// en çok aşılandan aza.
  final List<({String? name, int amount})> overruns;
}

/// Bir ayın kalan parası ve öneriler. Yalnızca kayıtlardan, sabit kurallarla hesaplanır;
/// yatırım ya da kredi ürünü önermez (Play finans beyanı buna dayanır).
class MonthAdvice {
  const MonthAdvice({required this.totals, required this.finished, required this.items,
      this.hasTotalBudget = false});
  final MonthTotals totals;
  final bool finished;
  final List<Advice> items;
  final bool hasTotalBudget;

  /// Özet'teki tek öneri. Kart ödemesi ve toplam bütçe orada zaten kendi kartında durur;
  /// bütçe varken günlük sınır da öyle.
  Advice? get highlight {
    for (final a in items) {
      switch (a.kind) {
        case AdviceKind.cardDebt:
        case AdviceKind.pace when hasTotalBudget:
          continue;
        case AdviceKind.budgetExceeded:
          final named = a.overruns.where((o) => o.name != null).toList();
          if (named.isNotEmpty) return Advice(a.kind, overruns: named);
        default:
          return a;
      }
    }
    return null;
  }

  /// Gelirin elde kalan payı, binde. Gelir yoksa ya da ay ekside ise `null`.
  int? get keptPerMille => totals.income == 0 || totals.net < 0
      ? null
      : (BigInt.from(totals.net) * BigInt.from(1000) ~/ BigInt.from(totals.income)).toInt();
}

/// Kısılması çoğu zaman kişinin elinde olmayan giderler.
const _fixed = {
  'cat-expense-housing',
  'cat-expense-bills',
  'cat-expense-health',
  'cat-expense-education',
  SeedIds.otherExpense,
};

/// Ayın son günlerinde ay bitmiş sayılır; daha erken "kalan" henüz harcanacak paradır.
const _closingDays = 5;

/// Tam yüz liraya aşağı yuvarlar.
int _hundreds(int kurus) => kurus ~/ 10000 * 10000;

/// [months] önceki 3 ay ve [today]'in değerlendirilen ayı (son eleman).
/// Kaydı olmayan ya da gelecekteki ay için `null`.
///
/// [saved], ayın başından bugüne birikim hesaplarına net aktarılan tutardır; [planned],
/// bugünden sonra bu ay cebe ve bankaya girecek gelirle çıkacak giderin farkıdır.
MonthAdvice? monthAdvice({
  required LocalDate today,
  required List<MonthTotals> months,
  required List<CategoryTotal> categories,
  required List<CategoryTotal> previousCategories,
  required List<BudgetStatus> budgets,
  required List<AccountBalance> accounts,
  required List<CardSummary> cards,
  required int saved,
  required int planned,
}) {
  final m = months.last;
  final current = today.yearMonth;
  if (m.month > current || (m.income == 0 && m.expense == 0)) return null;

  final finished = m.month < current;
  final daysLeft = finished ? 0 : m.month.lengthInDays - today.day + 1;
  // Bakiye ve borç bugüne aittir; eski bir ayın kalanıyla karşılaştırılamaz.
  final actionable = m.month >= current.addMonths(-1);
  final items = <Advice>[];

  if (m.income == 0) {
    items.add(const Advice(AdviceKind.noIncome));
  } else if (m.net < 0) {
    final cut = categories.where((c) => !_fixed.contains(c.category.id)).firstOrNull;
    items.add(Advice(AdviceKind.deficit,
        amount: -m.net, name: cut?.category.name, saving: (cut?.amount ?? 0) ~/ 10));
  }

  if (actionable) {
    final due = cards
        .where((c) => (c.dueStatement?.remaining ?? 0) > 0)
        .toList()
      ..sort((a, b) => a.dueStatement!.dueDate.compareTo(b.dueStatement!.dueDate));
    if (due.firstOrNull case final card?) {
      items.add(Advice(AdviceKind.cardDebt,
          amount: card.dueStatement!.remaining,
          name: card.account.name,
          date: card.dueStatement!.dueDate,
          accountId: card.account.id));
    }

    if (m.income > 0 && m.net > 0) {
      final kept = math.max(0, saved);
      final available = _available(accounts, cards);
      if (daysLeft > _closingDays) {
        // Toplam bütçe daha sıkıysa onun günlük tutarı geçerlidir; Özet'le çelişmesin.
        final budget = budgets.where((b) => b.category == null).firstOrNull?.dailyAllowance;
        final left = math.min(m.net - kept, available + planned);
        final daily = math.min(left ~/ daysLeft, budget ?? left);
        if (daily > 0) items.add(Advice(AdviceKind.pace, amount: daily, days: daysLeft));
      } else if (_save(months, accounts, available + math.min(0, planned), kept) case final save?) {
        items.add(save);
      }
    }
  }

  if (actionable) {
    if (_increase(categories, previousCategories) case final increase?) items.add(increase);
    final over = budgets.where((b) => b.level == BudgetLevel.exceeded).toList()
      ..sort((a, b) => a.category == null
          ? -1
          : b.category == null
              ? 1
              : a.remaining.compareTo(b.remaining));
    if (over.isNotEmpty) {
      items.add(Advice(AdviceKind.budgetExceeded, overruns: [
        for (final b in over) (name: b.category?.name, amount: -b.remaining),
      ]));
    }
  }
  return MonthAdvice(totals: m, finished: finished, items: items,
      hasTotalBudget: budgets.any((b) => b.category == null));
}

int _balance(List<AccountBalance> accounts, bool Function(AccountType) test) => accounts
    .where((a) => test(a.account.type))
    .fold(0, (s, a) => s + a.balance);

/// Cepte ve bankada olandan kartların kesilmiş ve açık dönem borcu ayrılınca kalan.
int _available(List<AccountBalance> accounts, List<CardSummary> cards) {
  final cash = _balance(accounts, (t) => t == AccountType.cash || t == AccountType.bank);
  return cards.fold(
      cash,
      (s, c) =>
          s -
          (c.settings == null
              ? math.max(0, c.totalDebt)
              : math.max(0, c.dueStatement?.remaining ?? 0) +
                  math.max(0, c.openStatement?.remaining ?? 0)));
}

/// Kalanın yarısı. Bu ay birikime aktarılanı yarıdan düşer; öneri uygulanınca yinelenmez.
Advice? _save(
    List<MonthTotals> months, List<AccountBalance> accounts, int available, int saved) {
  final left = math.min(months.last.net, available + saved);
  final amount = _hundreds(left ~/ 2 - saved);
  if (amount <= 0) return null;

  final savings = accounts.where((a) => a.account.type == AccountType.savings).toList();
  final past = months.take(months.length - 1).where((m) => m.expense > 0).toList();
  final average =
      past.isEmpty ? 0 : past.fold(0, (s, m) => s + m.expense) ~/ past.length;
  return Advice(
    AdviceKind.save,
    amount: amount,
    accountId: savings.firstOrNull?.account.id,
    coveredMonths: savings.isEmpty || average == 0
        ? null
        : math.max(0, _balance(accounts, (t) => t == AccountType.savings)) * 10 ~/ average,
  );
}

/// Önceki aya göre en çok artan kategori: en az %20 ve 100 lira.
Advice? _increase(List<CategoryTotal> now, List<CategoryTotal> before) {
  final old = {for (final c in before) c.category.id: c.amount};
  Advice? best;
  for (final c in now) {
    final was = old[c.category.id] ?? 0;
    final diff = c.amount - was;
    // Önceki ay hiç yoksa artış değil, yeni bir giderdir.
    if (was == 0 || diff < 10000 || diff * 5 < was) continue;
    if (best == null || diff > best.amount) {
      best = Advice(AdviceKind.increase, amount: diff, name: c.category.name);
    }
  }
  return best;
}
