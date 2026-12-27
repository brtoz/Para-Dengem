import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/features/reports/month_advice.dart';

import '../support/fixtures.dart';

void main() {
  late TestEnv env;
  setUpAll(() => initializeDateFormatting('tr_TR'));
  setUp(() async => env = await TestEnv.create(today: '2026-05-31'));
  tearDown(() => env.dispose());

  Future<MonthAdvice?> advice([String month = '2026-05']) async {
    final m = YearMonth.parse(month);
    final r = env.reports;
    Future<List<CategoryTotal>> cats(YearMonth x) =>
        r.watchCategories(x, x, CategoryKind.expense).first;
    return monthAdvice(
      today: env.today,
      months: await r.watchMonths(m.addMonths(-3), m).first,
      categories: await cats(m),
      previousCategories: await cats(m.addMonths(-1)),
      budgets: await env.budgets.watch(m).first,
      accounts: await env.accounts.watchBalances().first,
      cards: await env.accounts.watchCards().first,
      saved: await r.watchSaved(m.firstDay, env.today).first,
      planned: await r.watchPlanned(env.today).first,
    );
  }

  Advice only(MonthAdvice? a, AdviceKind k) => a!.items.singleWhere((i) => i.kind == k);
  List<AdviceKind> kinds(MonthAdvice? a) => [for (final i in a!.items) i.kind];

  Future<String> savings({int opening = 0}) => env.accounts.create(
      name: 'Birikim', type: AccountType.savings, openingBalance: opening,
      color: 'green', icon: 'savings');

  test('kaydı olmayan ve gelecekteki ay için yok', () async {
    final bank = await env.bank();
    expect(await advice(), isNull);
    await env.income(bank, 100000, '2026-06-10');
    expect(await advice('2026-06'), isNull);
  });

  test('ay sonu: kalanın yarısı, yüz liraya yuvarlı; pay binde', () async {
    final bank = await env.bank();
    await env.income(bank, 4000000, '2026-05-01');
    await env.expense(bank, 2955000, '2026-05-02');
    final a = await advice();
    expect(kinds(a), [AdviceKind.save]);
    final save = a!.items.single;
    expect((save.amount, save.accountId, save.coveredMonths), (520000, null, null));
    expect(a.keptPerMille, 261);
    expect(a.finished, isFalse);
  });

  test('zaten aktarılan birikim düşülür; birikimden geri çekilen sayılmaz', () async {
    final bank = await env.bank();
    final s = await savings();
    await env.income(bank, 1000000, '2026-05-01');
    await env.transfer(bank, s, 200000, '2026-05-20');
    expect(only(await advice(), AdviceKind.save).amount, 300000);
    await env.transfer(s, bank, 100000, '2026-05-21');
    expect(only(await advice(), AdviceKind.save).amount, 400000);
    // Öneri uygulanınca yenisi türemez.
    await env.transfer(bank, s, 400000, '2026-05-22');
    expect(kinds(await advice()), isEmpty);
  });

  test('kart borcu önce gelir; cepteki paradan fazlası önerilmez', () async {
    final bank = await env.bank();
    final card = await env.card();
    await env.income(bank, 1000000, '2026-05-01');
    await env.expense(card, 300000, '2026-05-02'); // 10 Mayıs ekstresi
    await env.expense(card, 100000, '2026-05-20'); // açık dönem
    final a = await advice();
    expect(kinds(a), [AdviceKind.cardDebt, AdviceKind.save]);
    expect(a!.items.first.amount, 300000);
    expect(a.items.first.accountId, card);
    // Net 6.000; bankadaki 10.000 − 4.000 borç da 6.000.
    expect(a.items.last.amount, 300000);
    expect(a.highlight!.kind, AdviceKind.save);

    // Eski borç bu ayın netinde görünmez ama paranın bir kısmını bağlar.
    await env.expense(card, 500000, '2026-04-02');
    expect(only(await advice(), AdviceKind.save).amount, 50000);
  });

  test('ay ortasında birikim değil günlük sınır', () async {
    env.today = d('2026-05-12');
    final bank = await env.bank();
    await env.income(bank, 2000000, '2026-05-01');
    final a = await advice();
    expect(kinds(a), [AdviceKind.pace]);
    expect((a!.items.single.days, a.items.single.amount), (20, 100000));
    env.today = d('2026-05-27');
    expect(kinds(await advice()), [AdviceKind.save]);
    env.today = d('2026-05-26');
    expect(kinds(await advice()), [AdviceKind.pace]);
  });

  test('günlük sınır birikime aktarılanı ve kart borcunu harcanabilir saymaz', () async {
    env.today = d('2026-05-22'); // 10 gün
    final bank = await env.bank();
    final s = await savings();
    await env.income(bank, 3000000, '2026-05-01');
    await env.expense(bank, 1000000, '2026-05-02');
    await env.transfer(bank, s, 1500000, '2026-05-03');
    expect(only(await advice(), AdviceKind.pace).amount, 50000);
    await env.expense(await env.card(), 300000, '2026-04-02');
    expect(only(await advice(), AdviceKind.pace).amount, 20000);
  });

  test('ay sonuna kadar planlı gider birikimden önce ayrılır', () async {
    env.today = d('2026-05-28');
    final bank = await env.bank();
    final card = await env.card(opening: 0);
    await env.expense(card, 400000, '2026-03-02');
    await env.income(bank, 1000000, '2026-05-01');
    await env.transfer(bank, card, 400000, '2026-05-02');
    expect(only(await advice(), AdviceKind.save).amount, 300000);
    await env.expense(bank, 500000, '2026-05-30');
    // Kalan 5.000 ama kiradan sonra bankada 1.000 olur.
    expect(only(await advice(), AdviceKind.save).amount, 50000);
  });

  test('toplam bütçe daha sıkıysa günlük sınır odur; aşıldıysa sınır önerilmez', () async {
    env.today = d('2026-05-12');
    final bank = await env.bank();
    await env.income(bank, 2000000, '2026-05-01');
    await env.expense(bank, 100000, '2026-05-02');
    await env.budgets.setLimit(categoryId: null, month: ym('2026-05'), amount: 300000);
    var a = await advice();
    expect(only(a, AdviceKind.pace).amount, 10000);
    expect(a!.highlight, isNull);
    await env.expense(bank, 250000, '2026-05-03');
    a = await advice();
    expect(kinds(a), [AdviceKind.budgetExceeded]);
    expect(a!.highlight, isNull);
  });

  test('ekside kalan ay: kısılabilecek en büyük kategori', () async {
    final bank = await env.bank(opening: 9000000);
    await env.income(bank, 1000000, '2026-05-01');
    await env.expense(bank, 2000000, '2026-05-02', category: 'cat-expense-housing');
    await env.expense(bank, 400000, '2026-05-03', category: 'cat-expense-food');
    final a = await advice();
    expect(kinds(a), [AdviceKind.deficit]);
    final x = a!.items.single;
    expect((x.amount, x.name, x.saving), (1400000, 'Yeme içme', 40000));
    expect(a.keptPerMille, isNull);
  });

  test('gelir yoksa eksik kayıt uyarısı', () async {
    await env.expense(await env.bank(), 1000, '2026-05-01');
    expect(kinds(await advice()), [AdviceKind.noIncome]);
  });

  test('artan kategori: en az %20 ve 100 lira; yeni gider artış değildir', () async {
    final bank = await env.bank();
    await env.income(bank, 9000000, '2026-04-01');
    await env.expense(bank, 100000, '2026-04-02');
    await env.expense(bank, 1000000, '2026-04-02', category: 'cat-expense-housing');
    await env.expense(bank, 150000, '2026-05-02');
    await env.expense(bank, 1190000, '2026-05-02', category: 'cat-expense-housing');
    await env.expense(bank, 700000, '2026-05-02', category: 'cat-expense-fun');
    final x = only(await advice(), AdviceKind.increase);
    expect((x.name, x.amount), ('Market', 50000));
  });

  test('aşılan bütçe ve birikimin karşıladığı ay', () async {
    final bank = await env.bank();
    final s = await savings(opening: 150000);
    await env.expense(bank, 100000, '2026-04-02');
    await env.income(bank, 1000000, '2026-05-01');
    await env.expense(bank, 110000, '2026-05-02');
    await env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 80000);
    final a = await advice();
    expect(kinds(a), [AdviceKind.save, AdviceKind.budgetExceeded]);
    expect((a!.items.first.accountId, a.items.first.coveredMonths), (s, 15));
    expect(a.items.last.overruns, [(name: 'Market', amount: 30000)]);
  });

  test('aşılan bütün bütçeler: toplam önde, sonra en çok aşılan', () async {
    final bank = await env.bank(opening: 1000000);
    Future<void> limit(String? category, int amount) =>
        env.budgets.setLimit(categoryId: category, month: ym('2026-05'), amount: amount);
    await env.expense(bank, 100000, '2026-05-02');
    await env.expense(bank, 90000, '2026-05-02', category: 'cat-expense-food');
    await env.expense(bank, 10000, '2026-05-02', category: 'cat-expense-fun');
    await limit(grocery, 80000);
    await limit('cat-expense-food', 50000);
    await limit('cat-expense-fun', 10000); // tam sınırda, aşılmadı
    await limit(null, 195000);
    await env.income(bank, 200000, '2026-05-01');
    final a = await advice();
    expect(kinds(a), [AdviceKind.budgetExceeded]);
    expect(a!.items.single.overruns, [
      (name: null, amount: 5000),
      (name: 'Yeme içme', amount: 40000),
      (name: 'Market', amount: 20000),
    ]);
    // Toplam bütçe Özet'te kendi kartında.
    expect([for (final o in a.highlight!.overruns) o.name], ['Yeme içme', 'Market']);
  });

  test('biten ayın önerisi ertesi ay sürer, daha eskide yalnızca özet kalır', () async {
    final bank = await env.bank();
    await env.income(bank, 1000000, '2026-05-01');
    env.today = d('2026-06-03');
    expect(kinds(await advice()), [AdviceKind.save]);
    expect((await advice())!.finished, isTrue);
    env.today = d('2026-07-01');
    expect(kinds(await advice()), isEmpty);
  });
}
