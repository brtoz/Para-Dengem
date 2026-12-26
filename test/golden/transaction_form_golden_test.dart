import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/tables.dart';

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
}
