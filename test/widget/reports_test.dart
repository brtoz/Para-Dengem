import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/app/theme/tokens.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/features/reports/charts.dart';
import 'package:para_dengem/features/reports/reports_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

CategoryTotal _total(String id, String color, int amount) => CategoryTotal(
      category: Category(
          id: id,
          name: id,
          kind: CategoryKind.expense,
          icon: 'more',
          color: color,
          sortOrder: 0,
          isArchived: false,
          createdAt: '',
          updatedAt: '',
          version: 1),
      amount: amount,
      perMille: 0,
    );

void main() {
  test('pasta: en çok 6 dilim + Diğer, renkler benzersiz', () {
    final slices = pieSlices([
      for (var i = 0; i < 9; i++) _total('k$i', i.isEven ? 'pink' : 'slate', 900 - i),
      _total(otherExpense, 'slate', 10),
    ]);
    expect(slices, hasLength(7));
    expect(slices.last.isOther, isTrue);
    expect(slices.last.totals, hasLength(4));
    expect(slices.map((s) => s.color).toSet(), hasLength(7));
    expect(slices.first.color, 'pink');
  });

  test('aynı renkli iki kategori ayrı renk alır; ikincinin kendi rengi korunur', () {
    final s = pieSlices([_total('a', 'pink', 3), _total('b', 'pink', 2), _total('c', 'blue', 1)]);
    expect(s.map((e) => e.color), ['pink', 'teal', 'blue']);
  });

  test('eksen adımı en çok 4 aralık verir', () {
    expect([1, 4, 5, 40000, 40001, 999].map(axisStep), [1, 1, 2, 10000, 20000, 500]);
  });

  testApp('hiç kayıt yoksa', (tester, env) async {
    await pumpApp(tester, env, location: Routes.reports);
    expect(find.text('Rapor için en az 1 kayıt gerekli'), findsOneWidget);
    expect(find.text('Ay'), findsNothing);
  });

  testApp('ay: toplamlar, liste yüzdeleri, ekran okuyucu özeti; transfer sayılmaz',
      (tester, env) async {
    final semantics = tester.ensureSemantics();
    await tester.runAsync(() async {
      final bank = await env.bank();
      final cash = await env.cash();
      await env.income(bank, 4000000, '2026-12-01');
      await env.expense(bank, 2125000, '2026-12-02');
      await env.expense(bank, 1000000, '2026-12-03', category: 'cat-expense-food');
      await env.transfer(bank, cash, 700000, '2026-12-04');
    });
    await pumpApp(tester, env, location: Routes.reports, size: const Size(390, 3000));
    expect(find.text('8.750,00\u00A0₺'), findsNWidgets(2));
    expect(find.text('%68,0'), findsOneWidget);
    expect(find.text('%32,0'), findsOneWidget);
    // Grafik ve altındaki liste aynı cümleyi okur.
    expect(
        find.bySemanticsLabel('Aralık: gelir 40000 lira, gider 31250 lira, net 8750 lira'),
        findsNWidgets(2));
    expect(
        find.bySemanticsLabel(
            'Gider dağılımı. Market: 21250 lira, %68,0. Yeme içme: 10000 lira, %32,0'),
        findsOneWidget);

    await tester.tap(find.widgetWithText(SegmentedButton<CategoryKind>, 'Gelir'));
    await settle(tester);
    expect(find.text('Maaş'), findsOneWidget);
    expect(find.text('%100,0'), findsOneWidget);
    semantics.dispose();
  }, today: '2026-12-26');

  testApp('kalan para ve tavsiyeler; "Birikime aktar" tutarı ve hesabı taşır', (tester, env) async {
    final savings = (await tester.runAsync(() async {
      final bank = await env.bank();
      await env.income(bank, 1000000, '2026-04-01');
      return env.accounts.create(
          name: 'Kenar', type: AccountType.savings, openingBalance: 0,
          color: 'green', icon: 'savings');
    }))!;
    await pumpApp(tester, env,
        location: Routes.reportsOf(YearMonth(2026, 4)), size: const Size(390, 2400));
    expect(find.text('Nisan 2026'), findsWidgets);
    expect(find.text('Ay sonunda elinizde kalan'), findsOneWidget);
    expect(find.text('Gelirinize oranı %100,0'), findsOneWidget);
    expect(find.text('5.000,00\u00A0₺ birikime ayırabilirsiniz'), findsOneWidget);
    expect(find.textContaining('yatırım tavsiyesi değildir'), findsOneWidget);
    await tester.tap(find.text('Birikime aktar'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Kaydet'));
    await settle(tester);
    expect(await tester.runAsync(() => env.balance(savings)), 500000);

    await tester.tap(find.text('Yıl'));
    await settle(tester);
    expect(find.text('Kalan para ve tavsiyeler'), findsNothing);
  }, today: '2026-05-03');

  testApp('aşılan bütün bütçeler tek tavsiyede tutarlarıyla listelenir', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank(opening: 1000000);
      await env.expense(bank, 100000, '2026-05-02');
      await env.expense(bank, 90000, '2026-05-02', category: 'cat-expense-food');
      for (final (id, limit) in [(null, 150000), (grocery, 80000), ('cat-expense-food', 50000)]) {
        await env.budgets.setLimit(
            categoryId: id, month: YearMonth(2026, 5), amount: limit);
      }
    });
    await pumpApp(tester, env, location: Routes.reports, size: const Size(390, 2400));
    expect(find.text('3 bütçe aşıldı'), findsOneWidget);
    expect(
        find.textContaining('Toplam bütçe: 400,00\u00A0₺\nYeme içme: 400,00\u00A0₺\n'
            'Market: 200,00\u00A0₺\n'),
        findsOneWidget);
    expect(find.text('Bütçeyi aç'), findsOneWidget);
  }, today: '2026-05-20');

  testApp('Özet: ayın ilk günlerinde biten ayın tavsiyesi; dokununca o ay açılır',
      (tester, env) async {
    await tester.runAsync(() async => env.income(await env.bank(), 1000000, '2026-04-01'));
    await pumpApp(tester, env);
    expect(find.text('Nisan 2026 analizi'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('birikime ayırabilirsiniz'));
    await tester.tap(find.textContaining('birikime ayırabilirsiniz'));
    await settle(tester);
    expect(find.byType(ReportsScreen), findsOneWidget);
    expect(find.text('Nisan 2026'), findsWidgets);
  }, today: '2026-05-03');

  testApp('Özet: biten ayda gösterilecek tavsiye yoksa bu aya geçer', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank(opening: 100000);
      await env.income(bank, 100000, '2026-04-01');
      await env.expense(bank, 100000, '2026-04-02');
      await env.expense(bank, 1000, '2026-05-01');
    });
    await pumpApp(tester, env);
    expect(find.text('Mayıs 2026 analizi'), findsOneWidget);
    expect(find.text('Gelir kaydı yok'), findsOneWidget);
  }, today: '2026-05-03');

  test('dilim yazısı en az 4,5:1 okunur', () {
    for (final c in [...AppColors.light.palette.values, ...AppColors.dark.palette.values]) {
      final on = onSlice(c).computeLuminance(), bg = c.computeLuminance();
      final (hi, lo) = on > bg ? (on, bg) : (bg, on);
      expect((hi + .05) / (lo + .05), greaterThanOrEqualTo(4.5));
    }
  });

  testApp('boş dönem sakin bir mesaj gösterir; yıl görünümü 12 ayı toplar', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.expense(bank, 100000, '2026-01-02');
      await env.expense(bank, 50000, '2026-04-02');
      await env.expense(bank, 7000, '2025-12-31');
    });
    await pumpApp(tester, env, location: Routes.reports, size: const Size(390, 3000));
    expect(find.text('Bu dönemde gelir ya da gider yok.'), findsOneWidget);
    expect(find.text('Son 6 ay'), findsOneWidget);

    await tester.tap(find.text('Yıl'));
    await settle(tester);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('−\u00A01.500,00\u00A0₺'), findsNWidgets(2)); // net ve gider
    expect(find.text('Kayıt yok'), findsNWidgets(10));

    await tester.tap(find.widgetWithText(SegmentedButton<CategoryKind>, 'Gelir'));
    await settle(tester);
    expect(find.text('Bu dönemde gelir yok.'), findsOneWidget);

    await tester.tap(find.byTooltip('Sonraki yıl'));
    await settle(tester);
    expect(find.text('Bu dönemde gelir ya da gider yok.'), findsOneWidget);
    expect(find.text('Aylara göre'), findsNothing);
  });

  testApp('"Hareketi azalt" açıkken grafik beklemeden çizilir', (tester, env) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.runAsync(() async => env.expense(await env.bank(), 100000, '2026-05-02'));
    await pumpApp(tester, env, location: Routes.reports);
    final grow = tester.widgetList<TweenAnimationBuilder<double>>(find.descendant(
        of: find.byType(CategoryPie), matching: find.byType(TweenAnimationBuilder<double>)));
    expect(grow.single.duration, Duration.zero);
  });

  testApp('küçük ekranda %200 yazı ve büyük tutarlarla taşmaz', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.income(bank, 987654321099, '2026-05-02');
      await env.expense(bank, 1234567890, '2026-05-02');
      await env.expense(bank, 1, '2026-04-02');
    });
    await pumpApp(tester, env, location: Routes.reports, textScale: 2, size: const Size(360, 640));
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });
}
