import 'package:drift/drift.dart';

import '../../core/date/local_date.dart';
import '../../core/date/recurrence.dart';

enum AccountType { cash, bank, creditCard, savings }

enum CategoryKind { income, expense }

enum TxKind { income, expense, transfer }

/// - [posted]: gerçekleşti, bakiyeye girer.
/// - [planned]: ileri tarihli; ayın giderine girer, günü gelince [posted] olur.
/// - [pending]: tekrarlayan kuralın onay bekleyen kaydı; hiçbir toplama girmez.
enum TxStatus { posted, planned, pending }

/// Otomatik mi eklensin, yoksa onaya mı düşsün?
enum RecurringMode { auto, confirm }

class LocalDateConverter extends TypeConverter<LocalDate, String> {
  const LocalDateConverter();
  @override
  LocalDate fromSql(String fromDb) => LocalDate.parse(fromDb);
  @override
  String toSql(LocalDate value) => value.iso;
}

class YearMonthConverter extends TypeConverter<YearMonth, String> {
  const YearMonthConverter();
  @override
  YearMonth fromSql(String fromDb) => YearMonth.parse(fromDb);
  @override
  String toSql(YearMonth value) => value.iso;
}

class AccountTypeConverter extends TypeConverter<AccountType, String> {
  const AccountTypeConverter();
  static const _sql = {
    AccountType.cash: 'cash',
    AccountType.bank: 'bank',
    AccountType.creditCard: 'credit_card',
    AccountType.savings: 'savings',
  };
  @override
  AccountType fromSql(String fromDb) =>
      _sql.entries.firstWhere((e) => e.value == fromDb).key;
  @override
  String toSql(AccountType value) => _sql[value]!;
}

/// Eşitlemeye hazırlık alanları (§7.3). Zamanlar ISO-8601 UTC metindir.
mixin Synced on Table {
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  IntColumn get version => integer().withDefault(const Constant(1))();
}

@DataClassName('Account')
class Accounts extends Table with Synced {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get type => text().map(const AccountTypeConverter())();
  TextColumn get currency => text().withDefault(const Constant('TRY'))();

  /// Kuruş. Kart açılış borcu negatif girilir (§8.3).
  IntColumn get openingBalance => integer().withDefault(const Constant(0))();
  TextColumn get color => text()();
  TextColumn get icon => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<String> get customConstraints =>
      ["CHECK (type IN ('cash','bank','credit_card','savings'))"];
}

@DataClassName('CardSettings')
class CreditCardSettings extends Table {
  TextColumn get accountId => text().references(Accounts, #id)();
  IntColumn get statementDay => integer()();
  IntColumn get dueOffsetDays => integer().withDefault(const Constant(10))();
  IntColumn get dueDay => integer().nullable()();
  IntColumn get creditLimit => integer().nullable()();
  BoolColumn get cutoffInclusive => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {accountId};
  @override
  List<String> get customConstraints => [
        'CHECK (statement_day BETWEEN 1 AND 31)',
        'CHECK (due_offset_days BETWEEN 1 AND 60)',
        'CHECK (due_day IS NULL OR due_day BETWEEN 1 AND 31)',
        'CHECK (credit_limit IS NULL OR credit_limit >= 0)',
      ];
}

@DataClassName('Category')
class Categories extends Table with Synced {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get kind => textEnum<CategoryKind>()();
  TextColumn get icon => text()();
  TextColumn get color => text()();
  TextColumn get parentId => text().nullable().references(Categories, #id)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<String> get customConstraints => ["CHECK (kind IN ('income','expense'))"];
}

@DataClassName('InstallmentPlan')
class InstallmentPlans extends Table with Synced {
  TextColumn get id => text()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get categoryId => text().references(Categories, #id)();
  IntColumn get totalAmount => integer()();
  IntColumn get count => integer()();
  TextColumn get purchaseDate => text().map(const LocalDateConverter())();
  TextColumn get firstStatementMonth => text().map(const YearMonthConverter())();
  TextColumn get note => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<String> get customConstraints =>
      ['CHECK ("count" BETWEEN 2 AND 36)', 'CHECK (total_amount >= "count")'];
}

@DataClassName('RecurringRule')
class RecurringRules extends Table with Synced {
  TextColumn get id => text()();
  TextColumn get templateKind => textEnum<TxKind>()();
  IntColumn get amount => integer()();
  TextColumn get accountId => text().references(Accounts, #id)();
  @ReferenceName('incomingRules')
  TextColumn get toAccountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get frequency => textEnum<Frequency>()();
  IntColumn get interval => integer().withDefault(const Constant(1))();
  IntColumn get byMonthDay => integer().nullable()();
  TextColumn get startOn => text().map(const LocalDateConverter())();
  TextColumn get endOn => text().map(const LocalDateConverter()).nullable()();
  TextColumn get mode => textEnum<RecurringMode>()();

  /// Bu güne kadarki (dâhil) tüm dönemler işlendi.
  TextColumn get lastGeneratedOn => text().map(const LocalDateConverter()).nullable()();
  BoolColumn get isPaused => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<String> get customConstraints => [
        'CHECK (amount > 0)',
        'CHECK ("interval" >= 1)',
        'CHECK (by_month_day IS NULL OR by_month_day BETWEEN 1 AND 31)',
        _transferCheck('template_kind'),
      ];
}

@DataClassName('Tx')
class Transactions extends Table with Synced {
  TextColumn get id => text()();
  TextColumn get kind => textEnum<TxKind>()();
  IntColumn get amount => integer()();
  TextColumn get accountId => text().references(Accounts, #id)();
  @ReferenceName('incomingTransactions')
  TextColumn get toAccountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();

  /// Yerel takvim günü. Taksitlerde ait olduğu ekstrenin kesim günüdür; böylece
  /// `occurred_on` ayı ile `statement_month` her zaman aynı aydır (§8.2/4).
  TextColumn get occurredOn => text().map(const LocalDateConverter())();
  TextColumn get occurredAt => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get installmentPlanId =>
      text().nullable().references(InstallmentPlans, #id)();
  IntColumn get installmentNo => integer().nullable()();

  /// [accountId] kredi kartıysa hareketin ait olduğu ekstre.
  TextColumn get statementMonth => text().map(const YearMonthConverter()).nullable()();
  TextColumn get recurringRuleId => text().nullable().references(RecurringRules, #id)();

  /// Kuralın ürettiği dönem. Kullanıcı [occurredOn]'u değiştirse de sabit kalır,
  /// aynı dönemin ikinci kez oluşmasını engeller (US-05).
  TextColumn get occurrenceOn => text().map(const LocalDateConverter()).nullable()();
  TextColumn get status => textEnum<TxStatus>()();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<String> get customConstraints => [
        'CHECK (amount > 0)',
        "CHECK (status IN ('posted','planned','pending'))",
        'CHECK ((installment_plan_id IS NULL) = (installment_no IS NULL))',
        'CHECK ((recurring_rule_id IS NULL) = (occurrence_on IS NULL))',
        _transferCheck('kind'),
      ];
}

String _transferCheck(String kind) => "CHECK ($kind IN ('income','expense','transfer') AND "
    "(($kind = 'transfer' AND to_account_id IS NOT NULL AND category_id IS NULL "
    'AND account_id <> to_account_id) OR '
    "($kind <> 'transfer' AND to_account_id IS NULL AND category_id IS NOT NULL)))";

/// Bir kategori için geçerli bütçe, ayı geçmeyen en yeni `start_month` satırıdır.
/// `amount = 0` "bu aydan itibaren bütçe yok" demektir.
@DataClassName('Budget')
class Budgets extends Table with Synced {
  TextColumn get id => text()();
  TextColumn get period => text().withDefault(const Constant('monthly'))();

  /// Boşsa toplam bütçe.
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  IntColumn get amount => integer()();
  TextColumn get startMonth => text().map(const YearMonthConverter())();
  TextColumn get alert80SentFor => text()
      .named('alert_80_sent_for')
      .map(const YearMonthConverter())
      .nullable()();
  TextColumn get alert100SentFor => text()
      .named('alert_100_sent_for')
      .map(const YearMonthConverter())
      .nullable()();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<String> get customConstraints =>
      ['CHECK (amount >= 0)', "CHECK (period = 'monthly')"];
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column> get primaryKey => {key};
}
