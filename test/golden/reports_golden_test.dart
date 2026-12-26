import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> _seed(TestEnv env) async {
  final bank = await env.bank(opening: 5000000);
  for (final (i, month) in const ['01', '02', '03', '04', '05'].indexed) {
    await env.income(bank, 4000000 + i * 150000, '2026-$month-01');
    if (i.isOdd) await env.income(bank, 650000, '2026-$month-12', category: 'cat-income-extra');
    for (final (category, amount) in const [
      ('cat-expense-housing', 1400000),
      (grocery, 684575),
      ('cat-expense-food', 327550),
      ('cat-expense-bills', 218040),
      ('cat-expense-shopping', 189990),
      ('cat-expense-fun', 124000),
      ('cat-expense-subscriptions', 52997),
      ('cat-expense-health', 41000),
      (otherExpense, 23500),
    ]) {
      await env.expense(bank, amount + i * 9000, '2026-$month-05', category: category);
    }
  }
}

void main() {
  goldens('rapor', (_) => Routes.reports, seed: _seed);
  goldens('rapor_bos', (_) => Routes.reports);

  // Sayfanın tamamı tek görüntüde: grafiklerin altındaki listeler de denetlensin.
  for (final (variant, theme, scale, height, yearly) in const [
    ('acik', AppThemeMode.light, 1.0, 1900.0, false),
    ('koyu', AppThemeMode.dark, 1.0, 1900.0, false),
    ('buyuk', AppThemeMode.light, 2.0, 3600.0, false),
    ('yil', AppThemeMode.light, 1.0, 2300.0, true),
    ('yil_buyuk', AppThemeMode.light, 2.0, 4300.0, true),
  ]) {
    testApp('rapor tam sayfa ($variant)', (tester, env) async {
      await tester.runAsync(() => _seed(env));
      await pumpApp(tester, env,
          location: Routes.reports, theme: theme, textScale: scale, size: Size(390, height));
      if (yearly) {
        await tester.tap(find.text('Yıl'));
        await settle(tester);
      }
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/rapor_tam_$variant.png'));
    });
  }
}
