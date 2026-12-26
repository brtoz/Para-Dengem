import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pending_fixture.dart';
import '../support/pump.dart';

Future<void> _seed(TestEnv env) async {
  final bank = await env.bank(name: 'Maaş hesabı', opening: 1850000);
  final cash = await env.cash(opening: 75000);
  final card = await env.card(name: 'Bonus kart');
  await env.card(name: 'Aile kartı', settings: const CardDraft(statementDay: 2));
  await env.income(bank, 6250000, '2026-05-01');
  await env.expense(bank, 1800000, '2026-05-02', category: 'cat-expense-housing');
  await env.expense(card, 486075, '2026-05-06', note: 'Haftalık alışveriş');
  await env.expense(card, 125050, '2026-05-12', category: 'cat-expense-food', note: 'Doğum günü yemeği');
  await env.expense(cash, 4500, '2026-05-14', category: 'cat-expense-transport');
  await env.transfer(bank, cash, 50000, '2026-05-13');
  await env.budgets.setLimit(month: ym('2026-05'), amount: 3000000);
  for (final (amount, day, category, note) in [
    (22999, '2026-05-08', 'cat-expense-subscriptions', 'Müzik üyeliği'),
    (89000, '2026-05-11', 'cat-expense-bills', 'İnternet faturası'),
  ]) {
    await addPending(env, bank, amount, day, category: category, note: note);
  }
}

Future<void> _exceeded(TestEnv env) async {
  final bank = await env.bank(name: 'Maaş hesabı');
  final card = await env.card(name: 'Bonus kart', settings: const CardDraft(statementDay: 2));
  await env.settings.setLastBackupAt(DateTime(2026, 3, 20, 12));
  await env.budgets.setLimit(month: ym('2026-05'), amount: 1000000);
  await env.expense(bank, 1245000, '2026-05-04', category: 'cat-expense-shopping');
  await env.expense(card, 325000, '2026-04-18', category: 'cat-expense-health');
}

void main() {
  goldens('ozet', (_) => Routes.dashboard, seed: _seed);
  goldens('ozet_asim', (_) => Routes.dashboard, seed: _exceeded);
  goldens('ozet_bos', (_) => Routes.dashboard, seed: (env) => env.cash(opening: 75000));

  // Kaydırılan alt bölümler tek karede.
  for (final (name, theme, scale, height) in const [
    ('acik', AppThemeMode.light, 1.0, 1700.0),
    ('buyuk', AppThemeMode.light, 2.0, 3400.0),
  ]) {
    testApp('ozet_tam ($name)', (tester, env) async {
      await tester.runAsync(() => _seed(env));
      await pumpApp(tester, env, theme: theme, textScale: scale, size: Size(390, height));
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/ozet_tam_$name.png'));
    });
  }
}
