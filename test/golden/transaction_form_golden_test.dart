import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';

import '../support/pump.dart';

void main() {
  late String id;

  goldens('islem_formu_gider', (_) => Routes.txNew(), seed: (env) async {
    final bank = await env.bank(name: 'Ziraat vadesiz', opening: 2450000);
    await env.cash(opening: 85000);
    await env.expense(bank, 48590, '2026-05-14');
  });

  goldens('islem_formu_taksit', (_) => Routes.txEdit(id), seed: (env) async {
    final card = await env.card(name: 'Bonus kart');
    id = await env.expense(card, 100000, '2026-05-14',
        category: 'cat-expense-shopping', installments: 3, note: 'Kulaklık');
  });

  goldens('islem_formu_transfer', (_) => Routes.txNew(kind: TxKind.transfer, toAccountId: id, amount: 324990),
      seed: (env) async {
    await env.bank(name: 'Ziraat vadesiz', opening: 2450000);
    id = await env.card(name: 'Bonus kart');
  });

  goldens('islem_formu_bos', (_) => Routes.txNew());

  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    testApp('mesajdan_doldur ($variant)', (tester, env) async {
      await tester.runAsync(env.bank);
      await pumpApp(tester, env, location: Routes.txNew(), theme: theme, textScale: scale);
      await tester.ensureVisible(find.text('Mesajdan doldur'));
      await tester.tap(find.text('Mesajdan doldur'));
      await settle(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'Mesaj'),
          '14.05.2026 14:35 MIGROS işyerinden 1.245,90 TL harcama yapıldı. Kalan limit 9.000,00 TL.\n'
          '14.05.2026 18:10 KAFE işyerinden 54,10 TL harcama yapıldı.');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/mesajdan_doldur_$variant.png'));
    });
  }
}
