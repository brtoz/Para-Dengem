import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/features/dashboard/dashboard_cards.dart';
import 'package:para_dengem/features/transactions/add_edit/transaction_form_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pending_fixture.dart';
import '../support/pump.dart';

String nb(String s) => s.replaceAll(' ₺', '\u00A0₺').replaceAll('− ', '−\u00A0').replaceAll('+ ', '+\u00A0');

Future<void> tapText(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

void main() {
  testApp('işlem yokken yalnızca ilk harcama çağrısı görünür', (tester, env) async {
    await tester.runAsync(() => env.cash());
    await pumpApp(tester, env);
    expect(find.text('İlk harcamanızı ekleyin'), findsOneWidget);
    expect(find.textContaining('Örneğin market'), findsOneWidget);
    expect(find.textContaining('0,00'), findsNothing);
    expect(find.text('Son işlemler'), findsNothing);

    await tester.tap(find.text('İlk harcamanızı ekleyin'));
    await settle(tester);
    final form = tester.widget<TransactionFormScreen>(find.byType(TransactionFormScreen));
    expect(form.initialKind, TxKind.expense);
  });

  testApp('ayın neti, gelir ve gider; transfer sayılmaz', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank(), cash = await env.cash();
      await env.income(bank, 1200000, '2026-05-01');
      await env.expense(bank, 125050, '2026-05-10');
      await env.expense(bank, 999900, '2026-04-10');
      await env.transfer(bank, cash, 50000, '2026-05-11');
    });
    await pumpApp(tester, env);
    expect(find.text('Mayıs 2026 neti'), findsOneWidget);
    expect(find.text(nb('10.749,50 ₺')), findsOneWidget);
    expect(find.text(nb('+ 12.000,00 ₺')), findsWidgets);
    expect(find.text(nb('− 1.250,50 ₺')), findsWidgets);
    expect(find.text('Aylık bütçe belirleyin'), findsOneWidget);
  });

  testApp('harcama pastası: ilk dört kategori ve Diğer; dokununca rapor açılır', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      for (final (amount, category) in [
        (40000, 'cat-expense-housing'),
        (30000, 'cat-expense-food'),
        (15000, 'cat-expense-transport'),
        (10000, 'cat-expense-bills'),
        (3000, 'cat-expense-health'),
        (2000, 'cat-expense-shopping'),
      ]) {
        await env.expense(bank, amount, '2026-05-10', category: category);
      }
      await env.expense(bank, 999900, '2026-04-10', category: 'cat-expense-health');
    });
    await pumpApp(tester, env);
    final card = find.byType(SpendingCard);
    Finder inCard(String t) => find.descendant(of: card, matching: find.text(t));
    for (final t in ['Harcama dağılımı', 'Kira', '%40,0', '%30,0', '%15,0', '%10,0', 'Diğer', '%5,0']) {
      expect(inCard(t), findsOneWidget, reason: t);
    }
    expect(inCard('Sağlık'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Gider dağılımı. Kira: 400 lira, %40,0')), findsOneWidget);

    await tapText(tester, card);
    expect(find.text('Raporlar'), findsOneWidget);
  });

  testApp('bu ay gider yoksa pasta görünmez', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.income(bank, 1200000, '2026-05-01');
      await env.expense(bank, 5000, '2026-04-10');
    });
    await pumpApp(tester, env);
    expect(find.text('Mayıs 2026 neti'), findsOneWidget);
    expect(find.byType(SpendingCard), findsNothing);
  });

  testApp('pasta kartı dar ekranda ve büyük yazıda taşmaz', (tester, env) async {
    await tester.runAsync(() async => env.expense(await env.bank(), 125050, '2026-05-10'));
    for (final scale in [1.3, 2.0]) {
      await pumpApp(tester, env, size: const Size(320, 568), textScale: scale);
      expect(tester.takeException(), isNull);
      expect(find.byType(SpendingCard), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testApp('kalan bütçe ve günlük harcanabilir tutar (US-06)', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.budgets.setLimit(month: ym('2026-05'), amount: 500000);
      await env.expense(bank, 400000, '2026-05-10');
    });
    await pumpApp(tester, env);
    expect(find.text(nb('1.000,00 ₺ kaldı')), findsOneWidget);
    expect(find.text('Günlük harcayabileceğiniz'), findsOneWidget);
    expect(find.text(nb('58,82 ₺')), findsOneWidget); // 1000 ₺ / 17 gün, aşağı yuvarlanır
    expect(find.text('Aylık bütçe belirleyin'), findsNothing);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, .8);
  });

  testApp('aşılan bütçe metin ve ikonla belirtilir', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.budgets.setLimit(month: ym('2026-05'), amount: 100000);
      await env.expense(bank, 150000, '2026-05-10');
    });
    await pumpApp(tester, env);
    expect(find.text(nb('500,00 ₺ aşıldı')), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text(nb('0,00 ₺')), findsOneWidget);
  });

  testApp('bekleyen işlem onaylanır; reddedilen geri alınabilir (US-05)', (tester, env) async {
    late String bank;
    await tester.runAsync(() async {
      bank = await env.bank();
      await addPending(env, bank, 10000, '2026-03-05', note: 'Abonelik');
    });
    await pumpApp(tester, env);
    expect(find.text('3 bekleyen işlem'), findsOneWidget);

    await tapText(tester, find.text('Onayla').first);
    expect(find.text('2 bekleyen işlem'), findsOneWidget);
    expect(await tester.runAsync(() => env.balance(bank)), -10000);

    await tapText(tester, find.text('Reddet').first);
    expect(find.text('1 bekleyen işlem'), findsOneWidget);
    await tester.tap(find.text('Geri al'));
    await settle(tester);
    expect(find.text('2 bekleyen işlem'), findsOneWidget);
    expect(await tester.runAsync(() => env.balance(bank)), -10000);
  });

  testApp('tek kayıt olan bekleyen reddedilince de geri alınabilir', (tester, env) async {
    await tester.runAsync(() async => addPending(env, await env.bank(), 10000, '2026-05-05', note: 'Abonelik'));
    await pumpApp(tester, env);
    await tapText(tester, find.text('Reddet'));
    expect(find.text('İlk harcamanızı ekleyin'), findsOneWidget);
    await tester.tap(find.text('Geri al'));
    await settle(tester);
    expect(find.text('1 bekleyen işlem'), findsOneWidget);
  });

  testApp('tümünü onayla sorar, gizli kayıtları da işler', (tester, env) async {
    late String bank;
    await tester.runAsync(() async {
      bank = await env.bank();
      await addPending(env, bank, 10000, '2026-01-05', note: 'Abonelik');
    });
    await pumpApp(tester, env);
    expect(find.text('5 bekleyen işlem'), findsOneWidget);
    expect(find.text('Onayla'), findsNWidgets(3));
    await tapText(tester, find.text('Diğer 2 işlemi göster'));
    expect(find.text('Onayla'), findsNWidgets(5));

    await tapText(tester, find.text('Tümünü onayla'));
    expect(await tester.runAsync(() => env.balance(bank)), 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Tümünü onayla'));
    await settle(tester);
    expect(find.textContaining('bekleyen'), findsNothing);
    expect(find.text('5 işlem onaylandı'), findsOneWidget);
    expect(await tester.runAsync(() => env.balance(bank)), -50000);
  });

  testApp('kart ödemeleri tarihe göre sıralı; borç öde transferi doldurur', (tester, env) async {
    late String early;
    await tester.runAsync(() async {
      final late_ = await env.card(name: 'Uzak kart'); // kesim 10, son ödeme 20 Mayıs
      early = await env.card(
          name: 'Geciken kart', settings: const CardDraft(statementDay: 2)); // 12 Mayıs
      await env.card(name: 'Borçsuz kart');
      await env.expense(late_, 20000, '2026-05-05');
      await env.expense(early, 75000, '2026-04-20');
    });
    await pumpApp(tester, env);
    expect(find.text('3 gün gecikti'), findsOneWidget);
    expect(find.text('5 gün kaldı'), findsOneWidget);
    expect(find.text('Borcu öde'), findsNWidgets(2));
    expect(tester.getTopLeft(find.text('3 gün gecikti')).dy,
        lessThan(tester.getTopLeft(find.text('5 gün kaldı')).dy));

    await tapText(tester, find.text('Borcu öde').first);
    final form = tester.widget<TransactionFormScreen>(find.byType(TransactionFormScreen));
    expect((form.initialKind, form.toAccountId, form.amount), (TxKind.transfer, early, 75000));
  });

  testApp('son beş işlem ve İşlemler sekmesine geçiş', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      for (var i = 1; i <= 6; i++) {
        await env.expense(bank, 1000 * i, '2026-05-0$i', note: 'kayıt $i');
      }
    });
    await pumpApp(tester, env);
    expect(find.textContaining('kayıt'), findsNWidgets(5));
    expect(find.textContaining('kayıt 1'), findsNothing);
    await tapText(tester, find.text('Tümü').last);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
  });

  group('yedek hatırlatması', () {
    Future<void> seed(TestEnv env, int count) async {
      final bank = await env.bank();
      for (var i = 0; i < count; i++) {
        await env.expense(bank, 1000, i.isEven ? '2026-05-05' : '2026-04-05');
      }
    }

    testApp('az kayıt varken çıkmaz', (tester, env) async {
      await tester.runAsync(() => seed(env, 19));
      await pumpApp(tester, env);
      expect(find.text('Kayıtlarınızı yedekleyin'), findsNothing);
    });

    testApp('20 kayıtta çıkar ve oturum boyunca kapatılır', (tester, env) async {
      await tester.runAsync(() => seed(env, 20));
      await pumpApp(tester, env);
      expect(find.text('Kayıtlarınızı yedekleyin'), findsOneWidget);
      await tapText(tester, find.text('Şimdi değil'));
      expect(find.text('Kayıtlarınızı yedekleyin'), findsNothing);
    });

    testApp('30 günden eski yedekte çıkar, yenisinde çıkmaz', (tester, env) async {
      await tester.runAsync(() async {
        await seed(env, 1);
        await env.settings.setLastBackupAt(DateTime(2026, 4, 14, 12));
      });
      await pumpApp(tester, env);
      expect(find.textContaining('31 gün geçti'), findsOneWidget);
      await tester.runAsync(() => env.settings.setLastBackupAt(DateTime(2026, 4, 15, 12)));
      await settle(tester);
      expect(find.text('Kayıtlarınızı yedekleyin'), findsNothing);
    });
  });

  testApp('dar ekranda %200 yazıyla taşmaz', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank(name: 'Uzun adlı bir maaş hesabı', opening: 123456789);
      final card = await env.card();
      await env.expense(card, 1234567, '2026-05-05');
      await env.income(bank, 1234567890, '2026-05-05');
      await env.budgets.setLimit(month: ym('2026-05'), amount: 1000000);
      await addPending(env, bank, 10000, '2026-02-05', note: 'Uzun bir abonelik açıklaması');
    });
    await pumpApp(tester, env,
        location: Routes.dashboard, textScale: 2, size: const Size(360, 640));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Son işlemler'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testApp('dokunma alanları ve etiketler erişilebilirlik ölçütlerini karşılar',
      (tester, env) async {
    final handle = tester.ensureSemantics();
    await tester.runAsync(() async {
      final bank = await env.bank(), card = await env.card();
      await env.expense(card, 20000, '2026-05-05');
      await addPending(env, bank, 10000, '2026-04-05');
    });
    await pumpApp(tester, env, size: const Size(390, 1600));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(find.bySemanticsLabel('Onayla: Market'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Borcu öde: Kart'), findsOneWidget);
    handle.dispose();
  });
}
