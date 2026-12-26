import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

late String _bank;
late String _card;

Future<void> _seed(TestEnv env) async {
  await env.cash(name: 'Cüzdan', opening: 85000);
  _bank = await env.bank(name: 'Maaş hesabı', opening: 1500000);
  await env.accounts.create(
      name: 'Tatil birikimi',
      type: AccountType.savings,
      openingBalance: 4250000,
      color: 'green',
      icon: 'savings');
  _card = await env.card(name: 'Bonus Kart');
  await env.card(
      name: 'Market kartı', settings: const CardDraft(statementDay: 25, creditLimit: 1500000));
  final old = await env.bank(name: 'Eski banka', opening: 12050);
  await env.accounts.setArchived(old, true);

  await env.income(_bank, 4200000, '2026-05-01');
  await env.expense(_card, 124590, '2026-04-22', note: 'Haftalık market');
  await env.expense(_card, 48000, '2026-05-03', category: 'cat-expense-food');
  await env.expense(_card, 1200000, '2026-05-02',
      category: 'cat-expense-shopping', note: 'Buzdolabı', installments: 12);
  await env.expense(_card, 87550, '2026-05-12', note: 'Haftalık market');
  await env.expense(_card, 21500, '2026-05-14', category: 'cat-expense-transport');
}

Future<void> _seedPaid(TestEnv env) async {
  await _seed(env);
  await env.transfer(_bank, _card, 272590, '2026-05-13');
}

/// Kaydırılan ekranların tamamı.
void _full(String name, String Function() location, double height, {double scale = 1}) =>
    testApp('$name (tam)', (tester, env) async {
      await tester.runAsync(() => _seed(env));
      await pumpApp(tester, env,
          location: location(), size: Size(390, height), textScale: scale);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${name}_tam.png'));
    });

void main() {
  goldens('hesaplar', (_) => Routes.accounts, seed: _seed);
  goldens('hesaplar_bos', (_) => Routes.accounts);
  goldens('hesap_formu', (_) => Routes.accountNew());
  goldens('kart_formu', (_) => Routes.accountEdit(_card), seed: _seed);
  goldens('kart_detay', (_) => Routes.card(_card), seed: _seed);
  goldens('kart_detay_odendi', (_) => Routes.card(_card), seed: _seedPaid);
  goldens('kart_detay_bos', (_) => Routes.card(_card), seed: (env) async {
    _card = await env.card(name: 'Bonus Kart');
  });

  _full('hesaplar', () => Routes.accounts, 1000);
  _full('kart_formu', () => Routes.accountEdit(_card), 1500);
  _full('kart_detay', () => Routes.card(_card), 1900);
  _full('kart_detay_buyuk', () => Routes.card(_card), 3600, scale: 2);
}
