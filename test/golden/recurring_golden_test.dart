import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> _seed(TestEnv env) async {
  final bank = await env.bank(name: 'Maaş hesabı', opening: 4250000);
  final savings = await env.bank(name: 'Birikim');
  final card = await env.card(name: 'Bonus');
  Future<String> rule(TxKind kind, int amount, String account, String start,
          {String? category,
          String? to,
          String note = '',
          Frequency frequency = Frequency.monthly,
          int interval = 1,
          RecurringMode mode = RecurringMode.auto}) =>
      env.recurring.add(RuleDraft(
          template: TxDraft(
              kind: kind,
              amount: amount,
              accountId: account,
              toAccountId: to,
              categoryId: category,
              date: d(start),
              note: note),
          frequency: frequency,
          interval: interval,
          mode: mode));
  await rule(TxKind.expense, 2250000, bank, '2026-06-01',
      category: 'cat-expense-housing', note: 'Ev sahibine havale');
  await rule(TxKind.income, 6845075, bank, '2026-05-31', category: salary);
  final sub = await rule(TxKind.expense, 22999, card, '2026-05-20',
      category: 'cat-expense-subscriptions', mode: RecurringMode.confirm);
  await env.recurring.setPaused(sub, true);
  await rule(TxKind.transfer, 500000, bank, '2026-05-18',
      to: savings, frequency: Frequency.weekly, interval: 2);
}

void main() {
  goldens('tekrarlayanlar', (_) => Routes.recurring, seed: _seed);
  goldens('tekrarlayanlar_bos', (_) => Routes.recurring, seed: (env) => env.bank());
  goldens('tekrarlayan_form', (_) => Routes.recurringNew, seed: _seed);

  // Formun alt yarısı: takvim, ekleme şekli, özet.
  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    testApp('tekrarlayan_form_alt ($variant)', (tester, env) async {
      final id = await tester.runAsync(() async {
        await _seed(env);
        return (await env.recurring.watch().first)
            .firstWhere((r) => r.rule.templateKind == TxKind.income)
            .rule
            .id;
      });
      await pumpApp(tester, env,
          location: Routes.recurringEdit(id!), theme: theme, textScale: scale);
      await tester.ensureVisible(find.text('Kaydet'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/tekrarlayan_form_alt_$variant.png'));
    });
  }
}
