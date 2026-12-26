import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

late String _txId;

Future<void> _seed(TestEnv env) async {
  final bank = await env.bank(name: 'Garanti maaş');
  final cash = await env.cash();
  final card = await env.card(name: 'Bonus kart');
  await env.income(bank, 6250000, '2026-05-01');
  await env.expense(bank, 2500000, '2026-05-01', category: 'cat-expense-housing');
  await env.expense(card, 1200000, '2026-04-20',
      category: 'cat-expense-shopping', note: 'Çamaşır makinesi', installments: 12);
  await env.expense(card, 184575, '2026-05-13', note: 'Haftalık alışveriş');
  await env.transfer(bank, cash, 200000, '2026-05-14');
  await env.expense(cash, 28000, '2026-05-14',
      category: 'cat-expense-food', note: 'Öğle yemeği, ofis arkadaşlarıyla');
  await env.expense(cash, 6500, '2026-05-15', category: 'cat-expense-transport');
  _txId = await env.expense(card, 125050, '2026-05-15', note: 'İKEA kitaplık');
}

Future<void> _seedInstallment(TestEnv env) async {
  _txId = await env.expense(await env.card(name: 'Bonus kart'), 1200000, '2026-03-20',
      category: 'cat-expense-shopping', note: 'Çamaşır makinesi', installments: 6);
}

Future<void> _seedPending(TestEnv env) async {
  final bank = await env.bank(name: 'Garanti maaş');
  env.today = d('2026-04-15');
  await env.recurring.add(RuleDraft(
    template: TxDraft(
        kind: TxKind.expense,
        amount: 2500000,
        accountId: bank,
        categoryId: 'cat-expense-housing',
        date: d('2026-04-15'),
        note: 'Ev kirası'),
    frequency: Frequency.monthly,
    mode: RecurringMode.confirm,
  ));
  env.today = d('2026-05-15');
  await env.recurring.generateDue();
  _txId = (await env.transactions.watchPending().first).single.tx.id;
}

void main() {
  goldens('islemler', (_) => Routes.transactions, seed: _seed);
  goldens('islemler_bos', (_) => Routes.transactions);
  goldens('islem_detay', (_) => Routes.tx(_txId), seed: _seed);
  goldens('islem_detay_taksit', (_) => Routes.tx(_txId), seed: _seedInstallment);
  goldens('islem_detay_onay', (_) => Routes.tx(_txId), seed: _seedPending);

  testApp('taksit takvimi ve silme sorusu', (tester, env) async {
    await tester.runAsync(() => _seedInstallment(env));
    await pumpApp(tester, env, location: Routes.tx(_txId));
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await settle(tester);
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/islem_detay_takvim.png'));
    await tester.tap(find.byTooltip('Sil'));
    await settle(tester);
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/islem_detay_sil.png'));
  });

  for (final (variant, scale) in const [('acik', 1.0), ('buyuk', 2.0)]) {
    testApp('filtre ($variant)', (tester, env) async {
      await tester.runAsync(() => _seed(env));
      await pumpApp(tester, env, location: Routes.transactions, textScale: scale);
      await tester.tap(find.byIcon(Icons.tune));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilterChip, 'Gider'));
      await settle(tester);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/islemler_filtre_$variant.png'));
      for (final f in [find.widgetWithText(FilterChip, 'Yeme içme'), find.text('Uygula')]) {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await settle(tester);
      }
      await tester.enterText(find.byType(TextField), 'öğle');
      await tester.pump(const Duration(milliseconds: 260));
      await settle(tester);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/islemler_arama_$variant.png'));
    });
  }
}
