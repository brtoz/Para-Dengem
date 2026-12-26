import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/data/repositories/budget_repo.dart';
import 'package:para_dengem/data/repositories/models.dart';

import '../support/fixtures.dart';

Matcher fails(DomainError e) =>
    throwsA(isA<DomainException>().having((x) => x.error, 'error', e));

void main() {
  late TestEnv env;
  setUp(() async => env = await TestEnv.create());
  tearDown(() => env.dispose());

  Future<MonthTotals> month(String m) => env.reports.watchMonth(ym(m)).first;
  Future<List<Tx>> allTx() => (env.db.select(env.db.transactions)
        ..where((t) => t.deletedAt.isNull()))
      .get();

  group('hesap ve transfer (US-03, US-04)', () {
    test('bakiye formülü; transfer gelir/gider değildir, tek kayıttır', () async {
      final a = await env.bank(opening: 100000);
      final b = await env.cash();
      await env.income(a, 50000, '2026-05-01');
      await env.expense(a, 20000, '2026-05-02');
      final before = await month('2026-05');
      await env.transfer(a, b, 50000, '2026-05-03');
      expect(await env.balance(a), 80000);
      expect(await env.balance(b), 50000);
      final after = await month('2026-05');
      expect((after.income, after.expense), (before.income, before.expense));
      expect((after.income, after.expense, after.net), (50000, 20000, 30000));
      expect((await env.transactions.watch(const TxFilter(kinds: {TxKind.transfer})).first).length, 1);
    });
    test('doğrulama', () async {
      final a = await env.bank();
      await expectLater(env.transfer(a, a, 100, '2026-05-01'), fails(DomainError.sameAccount));
      await expectLater(env.expense(a, 0, '2026-05-01'), fails(DomainError.amountRequired));
      await expectLater(
          env.expense(a, 1, '2026-05-01', category: salary), fails(DomainError.categoryKindMismatch));
      await expectLater(env.expense(a, 100, '2026-05-01', installments: 3),
          fails(DomainError.installmentNeedsCard));
      expect(await allTx(), isEmpty);
    });
    test('veritabanı kısıtı: transferde kategori olamaz', () async {
      final a = await env.bank();
      final b = await env.cash();
      await env.transfer(a, b, 100, '2026-05-01');
      await expectLater(
          env.db.customStatement("UPDATE transactions SET category_id = '$grocery'"),
          throwsA(anything));
      await expectLater(env.db.customStatement('UPDATE transactions SET to_account_id = account_id'),
          throwsA(anything));
      await expectLater(
          env.db.customStatement('UPDATE transactions SET amount = 0'), throwsA(anything));
    });
    test('işlemi olan hesap silinmez, arşivlenir; raporda kalır', () async {
      final a = await env.bank();
      await env.expense(a, 100, '2026-05-01');
      await expectLater(env.accounts.delete(a), fails(DomainError.accountHasTransactions));
      await env.accounts.setArchived(a, true);
      expect(await env.accounts.watchAll().first, isEmpty);
      expect((await month('2026-05')).expense, 100);
      await expectLater(env.expense(a, 100, '2026-05-01'), fails(DomainError.accountArchived));
      final empty = await env.cash();
      await env.accounts.delete(empty);
      expect(await env.accounts.balanceOf(empty), isNull);
    });
    test('ileri tarihli işlem günü gelince bakiyeye girer', () async {
      final a = await env.bank();
      await env.expense(a, 100, '2026-05-20');
      expect(await env.balance(a), 0);
      expect((await month('2026-05')).expense, 100);
      env.today = d('2026-05-20');
      expect(await env.transactions.postDue(), 1);
      expect(await env.balance(a), -100);
    });
  });

  group('kredi kartı (US-07, US-08, US-09)', () {
    test('11 Mayıs harcaması 10 Haziran ekstresinde', () async {
      final c = await env.card();
      await env.expense(c, 100000, '2026-05-11');
      await env.expense(c, 5000, '2026-05-10');
      var s = (await env.accounts.watchCard(c).first)!;
      expect(s.totalDebt, 105000);
      expect(s.availableLimit, 4895000);
      expect((s.dueStatement!.month, s.dueStatement!.remaining), (ym('2026-05'), 5000));
      expect(s.dueStatement!.dueDate, d('2026-05-20'));
      expect((s.openStatement!.month, s.openStatement!.remaining), (ym('2026-06'), 100000));
      env.today = d('2026-06-11');
      s = (await env.accounts.watchCard(c).first)!;
      expect(s.dueStatement!.dueDate, d('2026-06-20'));
      expect(s.dueStatement!.remaining, 105000, reason: 'ödenmeyen dönem devreder');
    });
    test('12 taksit: borç hemen, gider aylara', () async {
      final c = await env.card();
      await env.expense(c, 1200000, '2026-05-11', installments: 12);
      final tx = await allTx();
      expect(tx.length, 12);
      expect(tx.every((t) => t.amount == 100000 && t.status == TxStatus.planned), isTrue);
      expect(await env.balance(c), -1200000);
      expect((await month('2026-05')).expense, 0);
      expect((await month('2026-06')).expense, 100000);
      expect((await month('2027-05')).expense, 100000);
      expect((await month('2027-06')).expense, 0);
      final s = (await env.accounts.watchCard(c).first)!;
      expect(s.upcoming.length, 11);
      expect(s.upcoming.last.month, ym('2027-05'));
      final plans = await env.transactions.watchActivePlans(c).first;
      expect(plans.single.$2.length, 12);
    });
    test('kuruş artığı ilk taksite', () async {
      final c = await env.card();
      final id = await env.expense(c, 100000, '2026-05-11', installments: 3);
      final plan = (await env.transactions.watchById(id).first)!.plan!;
      expect((await env.transactions.watchInstallments(plan.id).first).map((t) => t.amount),
          [33334, 33333, 33333]);
    });
    test('borç ödeme transferdir; gider ve bütçe değişmez', () async {
      final bank = await env.bank(opening: 1000000);
      final c = await env.card();
      await env.expense(c, 300000, '2026-05-05');
      await env.budgets.setLimit(month: ym('2026-05'), amount: 500000);
      await env.transfer(bank, c, 300000, '2026-05-15');
      final s = (await env.accounts.watchCard(c).first)!;
      expect((s.totalDebt, s.dueStatement!.remaining, s.dueStatement!.charges), (0, 0, 300000));
      expect((await month('2026-05')).expense, 300000);
      expect((await env.budgets.watch(ym('2026-05')).first).single.spent, 300000);
      expect(await env.balance(bank), 700000);
    });
    test('açılış borcu, erken ve kısmi ödeme en eskiden düşer', () async {
      final bank = await env.bank();
      final c = await env.card(opening: -50000);
      await env.expense(c, 100000, '2026-05-05'); // Mayıs ekstresi
      await env.expense(c, 70000, '2026-05-12'); // Haziran ekstresi
      await env.transfer(bank, c, 60000, '2026-05-08'); // kesimden önce
      var s = (await env.accounts.watchCard(c).first)!;
      expect(s.totalDebt, 160000);
      expect(s.dueStatement!.remaining, 90000);
      expect(s.openStatement!.remaining, 70000);
      await env.transfer(bank, c, 100000, '2026-05-15');
      s = (await env.accounts.watchCard(c).first)!;
      expect((s.dueStatement!.remaining, s.openStatement!.remaining), (0, 60000));
    });
    test('iade borcu düşürür, fazla ödeme borcu eksiye çeker', () async {
      final bank = await env.bank();
      final c = await env.card();
      await env.expense(c, 10000, '2026-05-05');
      await env.income(c, 4000, '2026-05-06', category: 'cat-income-refund');
      await env.transfer(bank, c, 10000, '2026-05-14');
      final s = (await env.accounts.watchCard(c).first)!;
      expect((s.totalDebt, s.dueStatement!.remaining), (-4000, 0));
    });
    test('kesim günü değişince dönemler yenilenir', () async {
      final c = await env.card();
      final id = await env.expense(c, 100000, '2026-05-11');
      await env.expense(c, 90000, '2026-05-11', installments: 3);
      await env.accounts.update(c,
          name: 'Kart', openingBalance: 0, color: 'x', icon: 'y',
          card: const CardDraft(statementDay: 12));
      expect((await env.transactions.watchById(id).first)!.tx.statementMonth, ym('2026-05'));
      final inst = (await allTx()).where((t) => t.installmentPlanId != null).toList()
        ..sort((a, b) => a.installmentNo!.compareTo(b.installmentNo!));
      expect(inst.map((t) => t.occurredOn.iso), ['2026-05-12', '2026-06-12', '2026-07-12']);
      expect(inst.map((t) => t.status), [TxStatus.posted, TxStatus.planned, TxStatus.planned]);
    });
    test('taksit: tekini sil, tümünü sil, geri al, düzenle', () async {
      final c = await env.card();
      final id = await env.expense(c, 90000, '2026-05-11', installments: 3);
      final one = await env.transactions.delete(id);
      expect(one, [id]);
      expect(await env.balance(c), -60000);
      await env.transactions.restore(one);
      final all = await env.transactions.delete(id, wholePlan: true);
      expect(all.length, 3);
      expect(await env.balance(c), 0);
      await env.transactions.restore(all);
      expect(await env.balance(c), -90000);
      final newer = await env.transactions.update(
          id,
          TxDraft(
              kind: TxKind.expense, amount: 50000, accountId: c,
              categoryId: grocery, date: d('2026-05-11'), installments: 2));
      expect((await allTx()).length, 2);
      expect(await env.balance(c), -50000);
      expect((await env.transactions.watchById(newer).first)!.plan!.count, 2);
    });
  });

  test('taksitte yalnızca not değişince silinmiş taksit geri gelmez', () async {
    final c = await env.card();
    final id = await env.expense(c, 30000, '2026-05-02', installments: 3);
    final other = (await allTx()).firstWhere((t) => t.id != id).id;
    await env.transactions.delete(other);
    TxDraft draft(int amount) => TxDraft(
        kind: TxKind.expense, amount: amount, accountId: c, categoryId: otherExpense,
        date: d('2026-05-02'), installments: 3, note: 'yeni not');
    expect(await env.transactions.update(id, draft(30000)), id);
    expect(await env.balance(c), -20000);
    expect((await allTx()).map((t) => (t.note, t.categoryId)).toSet(),
        {('yeni not', otherExpense)});
    expect(await env.transactions.update(id, draft(60000)), isNot(id));
    expect(await env.balance(c), -60000);
  });

  group('tekrarlayan (US-05)', () {
    RuleDraft rent(String account, {RecurringMode mode = RecurringMode.auto, String start = '2026-01-31'}) =>
        RuleDraft(
          template: TxDraft(
              kind: TxKind.expense, amount: 1000, accountId: account,
              categoryId: 'cat-expense-housing', date: d(start)),
          frequency: Frequency.monthly,
          mode: mode,
        );

    test('kaçırılan dönemler oluşur, iki kez oluşmaz', () async {
      env.today = d('2026-01-31');
      final a = await env.bank();
      await env.recurring.add(rent(a));
      expect((await allTx()).length, 1);
      env.today = d('2026-04-30');
      expect(await env.recurring.generateDue(), 3);
      expect(await env.recurring.generateDue(), 0);
      expect((await allTx()).map((t) => t.occurredOn.iso).toSet(),
          {'2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30'});
      // lastGeneratedOn sıfırlansa bile benzersiz indeks korur.
      await env.db.customStatement('UPDATE recurring_rules SET last_generated_on = NULL');
      expect(await env.recurring.generateDue(), 0);
      expect((await allTx()).length, 4);
    });
    test('onaylı mod: 3 bekleyen, toplamlara girmez; onayla / reddet', () async {
      env.today = d('2026-01-31');
      final a = await env.bank();
      await env.recurring.add(rent(a, mode: RecurringMode.confirm));
      expect(await env.balance(a), -1000, reason: 'ilk dönem kullanıcının girdisi');
      env.today = d('2026-04-30');
      await env.recurring.generateDue();
      var pending = await env.transactions.watchPending().first;
      expect(pending.length, 3);
      expect((await month('2026-02')).expense, 0);
      await env.transactions.confirmPending(pending.first.tx.id);
      await env.transactions.delete(pending[1].tx.id);
      expect(await env.balance(a), -2000);
      await env.db.customStatement('UPDATE recurring_rules SET last_generated_on = NULL');
      await env.recurring.generateDue();
      pending = await env.transactions.watchPending().first;
      expect(pending.length, 1, reason: 'reddedilen yeniden oluşmaz');
    });
    test('duraklat/devam: aradaki dönemler atlanır', () async {
      env.today = d('2026-01-31');
      final a = await env.bank();
      final id = await env.recurring.add(rent(a));
      await env.recurring.setPaused(id, true);
      env.today = d('2026-04-15');
      expect(await env.recurring.generateDue(), 0);
      await env.recurring.setPaused(id, false);
      expect((await allTx()).length, 1);
      expect((await env.recurring.watch().first).single.next, d('2026-04-30'));
    });
    test('düzenleme geçmişi değiştirmez; silme bekleyenleri kaldırır', () async {
      env.today = d('2026-01-31');
      final a = await env.bank();
      final id = await env.recurring.add(rent(a, mode: RecurringMode.confirm));
      await env.recurring.update(id, RuleDraft(
          template: TxDraft(kind: TxKind.expense, amount: 2000, accountId: a,
              categoryId: 'cat-expense-housing', date: d('2026-01-31')),
          frequency: Frequency.monthly, mode: RecurringMode.confirm));
      env.today = d('2026-02-28');
      await env.recurring.generateDue();
      expect((await allTx()).map((t) => t.amount).toList()..sort(), [1000, 2000]);
      await env.recurring.delete(id);
      expect((await allTx()).length, 1);
    });
    test('bugüne taşınan kural bugünün işlemini oluşturur, ikincisini oluşturmaz', () async {
      env.today = d('2026-05-15');
      final a = await env.bank();
      final id = await env.recurring.add(rent(a, start: '2026-05-20'));
      expect(await allTx(), isEmpty);
      await env.recurring.update(id, rent(a, start: '2026-05-15'));
      expect(await allTx(), hasLength(1));
      await env.recurring.update(id, rent(a, start: '2026-05-15'));
      expect(await allTx(), hasLength(1));
    });
    test('kart kuralı ekstre ayı alır; hesap arşivlenince durur', () async {
      final c = await env.card();
      await env.recurring.add(rent(c, start: '2026-05-11'));
      expect((await allTx()).single.statementMonth, ym('2026-06'));
      await env.accounts.setArchived(c, true);
      expect((await env.recurring.watch().first).single.rule.isPaused, isTrue);
    });
  });

  group('bütçe (US-06)', () {
    test('%80 bir kez, %100 bir kez; kalan', () async {
      final a = await env.bank();
      await env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 500000);
      await env.expense(a, 399999, '2026-05-01');
      expect(await env.budgets.takeAlerts(), isEmpty);
      await env.expense(a, 1, '2026-05-01');
      final s = (await env.budgets.takeAlerts()).single;
      expect((s.threshold, s.status.remaining, s.status.level), (80, 100000, BudgetLevel.warning));
      expect(await env.budgets.takeAlerts(), isEmpty);
      await env.expense(a, 100001, '2026-05-01');
      final e = (await env.budgets.takeAlerts()).single;
      expect((e.threshold, e.status.remaining, e.status.level), (100, -1, BudgetLevel.exceeded));
      expect(await env.budgets.takeAlerts(), isEmpty);
    });
    test('günlük harcanabilir aşağı yuvarlanır', () {
      expect(BudgetRepo.dailyAllowance(100000, ym('2026-05'), d('2026-05-15')), 100000 ~/ 17);
      expect(BudgetRepo.dailyAllowance(100, ym('2026-05'), d('2026-05-31')), 100);
      expect(BudgetRepo.dailyAllowance(-5, ym('2026-05'), d('2026-05-31')), 0);
      expect(BudgetRepo.dailyAllowance(100, ym('2026-06'), d('2026-05-31')), isNull);
    });
    test('limit değişikliği geçmiş ayı etkilemez; 0 kaldırır; toplam önce gelir', () async {
      final b = env.budgets;
      await b.setLimit(month: ym('2026-04'), amount: 100);
      await b.setLimit(month: ym('2026-06'), amount: 200);
      await b.setLimit(month: ym('2026-06'), amount: 300);
      await b.setLimit(categoryId: grocery, month: ym('2026-06'), amount: 50);
      expect(await b.watch(ym('2026-03')).first, isEmpty);
      expect((await b.watch(ym('2026-05')).first).single.limit, 100);
      expect((await b.watch(ym('2026-07')).first).map((e) => e.limit), [300, 50]);
      await b.setLimit(month: ym('2026-07'), amount: 0);
      expect((await b.watch(ym('2026-07')).first).map((e) => e.limit), [50]);
      expect((await b.watch(ym('2026-06')).first).length, 2);
    });
    test('bütçe kaldırılınca ileri aya konmuş limit de kalkar', () async {
      final b = env.budgets;
      await b.setLimit(month: ym('2026-04'), amount: 100);
      await b.setLimit(month: ym('2026-06'), amount: 200);
      await b.setLimit(categoryId: grocery, month: ym('2026-06'), amount: 50);
      await b.setLimit(month: ym('2026-05'), amount: 0);
      expect((await b.watch(ym('2026-04')).first).single.budget.amount, 100);
      expect((await b.watch(ym('2026-06')).first).single.budget.categoryId, grocery);
    });
    test('öneri: seyrek kategori de veri olan aylara bölünür', () async {
      final a = await env.bank();
      for (final day in ['2026-02-05', '2026-03-05', '2026-04-05']) {
        await env.expense(a, 1000, day);
      }
      await env.transactions.add(TxDraft(
          kind: TxKind.expense, amount: 900000, accountId: a, categoryId: otherExpense,
          date: d('2026-03-10')));
      expect(await env.budgets.suggestion(categoryId: otherExpense, month: ym('2026-05')), 300000);
    });
    test('öneri: son 3 ay ortalaması', () async {
      final a = await env.bank();
      expect(await env.budgets.suggestion(month: ym('2026-05')), isNull);
      await env.expense(a, 10000, '2026-04-01');
      await env.expense(a, 20000, '2026-03-01');
      await env.expense(a, 90000, '2026-05-01');
      expect(await env.budgets.suggestion(month: ym('2026-05')), 15000);
      expect(await env.budgets.suggestion(categoryId: otherExpense, month: ym('2026-05')), isNull);
    });
  });

  group('arama, rapor, varsayılanlar', () {
    test('Türkçe arama (US-10) ve filtreler', () async {
      final a = await env.bank();
      final b = await env.cash();
      await env.expense(a, 100, '2026-05-01', note: "İKEA'dan raf");
      await env.expense(b, 200, '2026-05-02', note: 'IĞDIR', category: otherExpense);
      await env.transfer(a, b, 300, '2026-05-03');
      Future<int> n(TxFilter f) async => (await env.transactions.watch(f).first).length;
      expect(await n(const TxFilter(text: 'ikea')), 1);
      expect(await n(const TxFilter(text: "ikea'")), 1);
      expect(await n(const TxFilter(text: 'ığdır')), 1);
      expect(await n(const TxFilter(text: 'market')), 1);
      expect(await n(const TxFilter(text: 'yok')), 0);
      expect(await n(TxFilter(accountIds: {b})), 2);
      expect(await n(const TxFilter(minAmount: 200, maxAmount: 300)), 2);
      expect(await n(TxFilter(from: d('2026-05-02'), to: d('2026-05-02'))), 1);
      expect(await n(const TxFilter(categoryIds: {grocery}, kinds: {TxKind.expense})), 1);
    });
    test('kategori dağılımı ve 6 aylık trend', () async {
      final a = await env.bank();
      await env.expense(a, 3000, '2026-05-01');
      await env.expense(a, 1000, '2026-05-01', category: otherExpense);
      await env.income(a, 9000, '2026-02-01');
      final c = await env.reports
          .watchCategories(ym('2026-05'), ym('2026-05'), CategoryKind.expense).first;
      expect(c.map((e) => (e.category.id, e.amount, e.perMille)),
          [(grocery, 3000, 750), (otherExpense, 1000, 250)]);
      final t = await env.reports.watchTrend(ym('2026-05')).first;
      expect(t.map((e) => e.month.iso).first, '2025-12');
      expect(t.map((e) => e.net), [0, 0, 9000, 0, 0, -4000]);
    });
    test('son kullanılan kategori ve hesap (US-01)', () async {
      expect(await env.transactions.lastUsedAccountId(), isNull);
      final a = await env.bank();
      final b = await env.cash();
      expect(await env.transactions.lastUsedAccountId(), a);
      expect(await env.transactions.lastUsedCategoryId(CategoryKind.expense), otherExpense);
      await env.expense(b, 100, '2026-05-01');
      expect(await env.transactions.lastUsedCategoryId(CategoryKind.expense), grocery);
      expect(await env.transactions.lastUsedAccountId(), b);
      await env.categories.setArchived(grocery, true);
      expect(await env.transactions.lastUsedCategoryId(CategoryKind.expense), otherExpense);
    });
    test('kategori silme ve koruma', () async {
      final a = await env.bank();
      await env.expense(a, 100, '2026-05-01');
      await expectLater(env.categories.delete(grocery), fails(DomainError.categoryInUse));
      await expectLater(env.categories.delete(otherExpense), fails(DomainError.categoryProtected));
      final id = await env.categories.create(
          name: 'Kedi', kind: CategoryKind.expense, icon: 'pets', color: 'amber');
      await env.categories.delete(id);
      expect((await env.categories.watch().first).any((c) => c.id == id), isFalse);
    });
    test('ayarlar', () async {
      await env.settings.setOnboardingDone();
      await env.settings.setCardReminderDays(5);
      final s = await env.settings.get();
      expect((s.onboardingDone, s.cardReminderDays, s.dailyReminderMinute), (true, 5, 1260));
    });
  });

  test('akışlar değişiklikte yenilenir', () async {
    final a = await env.bank();
    final seen = <int>[];
    final sub = env.accounts.watchBalances().listen((l) => seen.add(l.single.balance));
    await pumpEventQueue();
    await env.expense(a, 100, '2026-05-01');
    await pumpEventQueue();
    await sub.cancel();
    expect(seen.first, 0);
    expect(seen.last, -100);
  });
}
