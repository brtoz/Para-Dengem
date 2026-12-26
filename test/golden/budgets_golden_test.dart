import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> _seed(TestEnv env) async {
  final bank = await env.bank(opening: 5000000);
  final m = ym('2026-05');
  await env.budgets.setLimit(month: m, amount: 3500000);
  for (final (category, limit, spent) in const [
    (grocery, 500000, 410000),
    ('cat-expense-food', 300000, 327550),
    ('cat-expense-transport', 200000, 84000),
    ('cat-expense-fun', 150000, 45000),
  ]) {
    await env.budgets.setLimit(categoryId: category, month: m, amount: limit);
    await env.expense(bank, spent, '2026-05-08', category: category);
    await env.expense(bank, spent, '2026-04-08', category: category);
  }
  await env.expense(bank, 1200000, '2026-05-01', category: 'cat-expense-housing');
}

void main() {
  goldens('butce', (_) => Routes.budgets, seed: _seed);
  goldens('butce_bos', (_) => Routes.budgets, seed: (env) async {
    final bank = await env.bank();
    await env.expense(bank, 1845000, '2026-03-08');
    await env.expense(bank, 2210000, '2026-04-08');
  });

  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    testApp('limit sayfası ($variant)', (tester, env) async {
      await tester.runAsync(() => _seed(env));
      await pumpApp(tester, env, location: Routes.budgets, theme: theme, textScale: scale);
      final row = find.text('Market');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await settle(tester);
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/butce_limit_$variant.png'));
    });
  }

  testApp('bütçe tam sayfa', (tester, env) async {
    await tester.runAsync(() => _seed(env));
    await pumpApp(tester, env, location: Routes.budgets, size: const Size(390, 1150));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/butce_tam_acik.png'));
  });
}
