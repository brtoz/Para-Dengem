import '../../core/date/local_date.dart';
import '../../core/date/recurrence.dart';
import '../../core/date/statement_cycle.dart';
import '../db/database.dart';

/// Kullanıcıya gösterilecek iş kuralı ihlalleri. Metinleri `app/widgets/common.dart` verir.
enum DomainError {
  amountRequired,
  sameAccount,
  accountArchived,
  accountHasTransactions,
  categoryInUse,
  categoryProtected,
  categoryKindMismatch,
  installmentNeedsCard,
  installmentCount,
  installmentAmountTooSmall,
  installmentWithRecurring,
  cardSettingsMissing,
  invalidRange,
  notFound,
}

class DomainException implements Exception {
  const DomainException(this.error);
  final DomainError error;
  @override
  String toString() => 'DomainException(${error.name})';
}

class AccountBalance {
  const AccountBalance({
    required this.account,
    required this.balance,
    this.card,
  });
  final Account account;

  /// Kart dışı hesapta bakiye; kartta **eksi borç** (borç 500 ₺ ise −50000).
  final int balance;
  final CardSettings? card;

  bool get isCard => account.type == AccountType.creditCard;

  /// Kart borcu, gelecek taksitler dâhil (§8.3). Fazla ödemede negatif olur.
  int get debt => isCard ? -balance : 0;

  int? get availableLimit {
    final limit = card?.creditLimit;
    return limit == null ? null : limit - debt;
  }
}

/// Bir ekstre dönemi. [remaining], ödemeler en eski dönemden başlayarak
/// düşüldükten sonra bu döneme kalan tutardır.
class StatementInfo {
  const StatementInfo({
    required this.month,
    required this.closingDate,
    required this.dueDate,
    required this.charges,
    required this.remaining,
  });
  final YearMonth month;
  final LocalDate closingDate;
  final LocalDate dueDate;
  final int charges;
  final int remaining;
}

class CardSummary {
  const CardSummary({
    required this.account,
    required this.totalDebt,
    required this.settings,
    required this.cycle,
    required this.dueStatement,
    required this.openStatement,
    required this.upcoming,
  });
  final Account account;
  final int totalDebt;

  /// `null` ise kesim günü girilmemiş; dönem alanları da `null`/boştur.
  final CardSettings? settings;
  final StatementCycle? cycle;

  /// Son kesilen ekstre; `remaining` önceki dönemlerden devreden borcu da içerir.
  final StatementInfo? dueStatement;

  /// İçinde bulunulan, henüz kesilmemiş dönem.
  final StatementInfo? openStatement;

  /// Açık dönemden sonraki, hareketi olan dönemler.
  final List<StatementInfo> upcoming;

  int? get availableLimit =>
      settings?.creditLimit == null ? null : settings!.creditLimit! - totalDebt;
}

/// Liste ve detay için adlarıyla birleştirilmiş işlem.
class TxView {
  const TxView({
    required this.tx,
    required this.account,
    this.toAccount,
    this.category,
    this.plan,
  });
  final Tx tx;
  final Account account;
  final Account? toAccount;
  final Category? category;
  final InstallmentPlan? plan;

  bool get isInstallment => plan != null;
}

class TxFilter {
  const TxFilter({
    this.text = '',
    this.kinds = const {},
    this.categoryIds = const {},
    this.accountIds = const {},
    this.from,
    this.to,
    this.minAmount,
    this.maxAmount,
  });

  TxFilter.month(YearMonth m) : this(from: m.firstDay, to: m.lastDay);

  final String text;
  final Set<TxKind> kinds;
  final Set<String> categoryIds;
  final Set<String> accountIds;
  final LocalDate? from;
  final LocalDate? to;
  final int? minAmount;
  final int? maxAmount;

  String get _key => [
        text,
        (kinds.map((e) => e.name).toList()..sort()).join(','),
        (categoryIds.toList()..sort()).join(','),
        (accountIds.toList()..sort()).join(','),
        from, to, minAmount, maxAmount,
      ].join('|');

  @override
  bool operator ==(Object other) => other is TxFilter && other._key == _key;
  @override
  int get hashCode => _key.hashCode;
}

/// Ekleme/düzenleme formunun ürettiği işlem.
class TxDraft {
  const TxDraft({
    required this.kind,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    required this.date,
    this.note = '',
    this.installments = 1,
  });
  final TxKind kind;

  /// Kuruş. Taksitliyse alışverişin **toplamı**.
  final int amount;
  final String accountId;
  final String? toAccountId;
  final String? categoryId;

  /// Taksitliyse alışveriş günü.
  final LocalDate date;
  final String note;
  final int installments;
}

class RuleDraft {
  const RuleDraft({
    required this.template,
    required this.frequency,
    this.interval = 1,
    this.byMonthDay,
    this.endOn,
    this.mode = RecurringMode.auto,
  });

  /// `template.date` kuralın başlangıcıdır.
  final TxDraft template;
  final Frequency frequency;
  final int interval;
  final int? byMonthDay;
  final LocalDate? endOn;
  final RecurringMode mode;
}

class RuleView {
  const RuleView({
    required this.rule,
    required this.account,
    this.toAccount,
    this.category,
    this.next,
  });
  final RecurringRule rule;
  final Account account;
  final Account? toAccount;
  final Category? category;

  /// Sıradaki tarih; duraklatılmış ya da bitmişse `null`.
  final LocalDate? next;
}

class MonthTotals {
  const MonthTotals(this.month, {this.income = 0, this.expense = 0});
  final YearMonth month;
  final int income;
  final int expense;
  int get net => income - expense;
}

class CategoryTotal {
  const CategoryTotal({required this.category, required this.amount, required this.perMille});
  final Category category;
  final int amount;

  /// Toplam içindeki pay, binde (354 = %35,4).
  final int perMille;
}

enum BudgetLevel { ok, warning, exceeded }

class BudgetStatus {
  const BudgetStatus({
    required this.budget,
    this.category,
    required this.spent,
    this.dailyAllowance,
  });
  final Budget budget;

  /// Toplam bütçede `null`.
  final Category? category;
  final int spent;

  /// Yalnızca içinde bulunulan ayda dolu (US-06).
  final int? dailyAllowance;

  int get limit => budget.amount;
  int get remaining => limit - spent;

  /// Dolum oranı; 1'i aşabilir. Yalnızca çizim içindir.
  double get ratio => limit == 0 ? 0 : spent / limit;

  BudgetLevel get level => spent > limit
      ? BudgetLevel.exceeded
      : spent * 100 >= limit * 80
          ? BudgetLevel.warning
          : BudgetLevel.ok;
}

/// Bir kez gösterilmesi gereken bütçe uyarısı.
class BudgetAlert {
  const BudgetAlert(this.status, this.threshold);
  final BudgetStatus status;

  /// 80 ya da 100.
  final int threshold;
}
