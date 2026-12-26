import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/features/accounts/account_form_screen.dart';
import 'package:para_dengem/features/transactions/add_edit/transaction_form_screen.dart';
import 'package:para_dengem/features/transactions/detail/transaction_detail_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

const _nb = '\u00a0';

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.pumpAndSettle(); // Odaklanan alan önce kendini görünür yapar.
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

Future<String> _seed(WidgetTester tester, Future<String> Function() f) async =>
    (await tester.runAsync(f))!;

TransactionFormScreen _form(WidgetTester tester) =>
    tester.widget(find.byType(TransactionFormScreen));

void main() {
  testApp('dönem borcu, son ödeme ve kalan gün; Borcu öde önerilen tutarı taşır (US-07, US-09)',
      (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card();
      await env.expense(id, 80000, '2026-05-10'); // Kesim günü: bu ekstrede.
      await env.expense(id, 100000, '2026-05-11'); // Haziran ekstresinde.
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('Dönem borcu'), findsOneWidget);
    expect(find.text('800,00$_nb₺'), findsOneWidget);
    expect(find.text('Son ödeme 20 Mayıs'), findsOneWidget);
    expect(find.text('5 gün kaldı'), findsOneWidget);
    expect(find.text('1.800,00$_nb₺'), findsOneWidget);
    expect(find.text('48.200,00$_nb₺'), findsOneWidget);
    expect(find.text('Kesim\u00a010 Haziran · Son\u00a0ödeme\u00a020 Haziran'), findsOneWidget);

    await _tap(tester, find.text('Borcu öde'));
    final f = _form(tester);
    expect((f.initialKind?.name, f.toAccountId, f.amount), ('transfer', id, 80000));
  });

  testApp('geciken ödeme metinle belirtilir', today: '2026-05-25', (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card();
      await env.expense(id, 80000, '2026-05-01');
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('5 gün gecikti'), findsOneWidget);
  });

  testApp('ödeme günü', today: '2026-05-20', (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card();
      await env.expense(id, 80000, '2026-05-01');
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('Bugün son gün'), findsOneWidget);
  });

  testApp('ödenen ekstrede açık dönem gösterilir; kalan borç ödenebilir', (tester, env) async {
    final id = await _seed(tester, () async {
      final bank = await env.bank(opening: 500000);
      final id = await env.card();
      await env.expense(id, 80000, '2026-05-01');
      await env.expense(id, 30000, '2026-05-12');
      await env.transfer(bank, id, 80000, '2026-05-13');
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('Son ekstre ödendi'), findsOneWidget);
    expect(find.text('Bu dönem, şu ana kadar'), findsOneWidget);
    await _tap(tester, find.text('Borcu öde'));
    expect(_form(tester).amount, 30000);
  });

  testApp('borçsuz kartta ödeme düğmesi yok, dönem boş', (tester, env) async {
    final id = await _seed(tester, () => env.card());
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('Borcu öde'), findsNothing);
    expect(find.text('Ödenecek dönem borcu yok'), findsOneWidget);
    expect(find.text('Bu dönem harcama yok'), findsOneWidget);
    expect(find.textContaining('Bankanızın ekstresi esastır'), findsOneWidget);
  });

  testApp('taksitler gelecek dönemlere dağılır, borç hemen artar (US-08)', (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card();
      await env.expense(id, 1200000, '2026-05-12', installments: 12, note: 'Buzdolabı');
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('Temmuz 2026'), findsOneWidget);
    expect(find.text('Mayıs 2027'), findsOneWidget);
    expect(find.text('12/12 taksit kaldı'), findsOneWidget);
    // Toplam borç ve planın kalanı.
    expect(find.text('12.000,00$_nb₺'), findsNWidgets(2));
    expect(find.text('38.000,00$_nb₺'), findsOneWidget);
    await _tap(tester, find.text('Buzdolabı'));
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
  });

  testApp('dönemler arasında gezilir', (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card();
      await env.expense(id, 80000, '2026-05-01', note: 'eski harcama');
      await env.expense(id, 30000, '2026-05-12', note: 'yeni harcama');
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.textContaining('yeni harcama'), findsOneWidget);
    // Sonraki dönemlerde hareket yok.
    expect(
        tester
            .widget<IconButton>(find.ancestor(
                of: find.byIcon(Icons.chevron_right), matching: find.byType(IconButton)))
            .onPressed,
        isNull);
    await _tap(tester, find.byTooltip('Önceki dönem'));
    expect(find.text('Mayıs 2026 ekstresi'), findsOneWidget);
    expect(find.textContaining('eski harcama'), findsOneWidget);
    await _tap(tester, find.byTooltip('Sonraki dönem'));
    expect(find.text('Bu dönem'), findsOneWidget);
  });

  testApp('ayarı eksik kart uyarır ve forma götürür', (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card(opening: -20000);
      await env.db.delete(env.db.creditCardSettings).go();
      return id;
    });
    await pumpApp(tester, env, location: Routes.accounts);
    expect(find.text('Hesap kesim günü girilmemiş'), findsOneWidget);
    await _tap(tester, find.text('Kart'));
    expect(find.text('200,00$_nb₺'), findsOneWidget);
    await _tap(tester, find.text('Ayarları tamamla'));
    expect(find.byType(AccountFormScreen), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Hesap kesim günü'), '10');
    await _tap(tester, find.text('Kaydet'));
    expect(find.text('Dönem borcu'), findsOneWidget);
    expect(find.text('Ayarları tamamla'), findsNothing);
    expect(id, isNotEmpty);
  });

  testApp('fazla ödeme ve arşiv: borç ödenmez', (tester, env) async {
    final id = await _seed(tester, () async {
      final bank = await env.bank(opening: 500000);
      final id = await env.card();
      await env.transfer(bank, id, 10000, '2026-05-13');
      await env.accounts.setArchived(id, true);
      return id;
    });
    await pumpApp(tester, env, location: Routes.card(id));
    expect(find.text('Fazla ödeme'), findsOneWidget);
    expect(find.text('Borcu öde'), findsNothing);
    await _tap(tester, find.text('Arşivden çıkar'));
    expect(find.text('Bu kart arşivde.'), findsNothing);
  });

  testApp('360x640 ve %200 yazıda taşma olmaz', (tester, env) async {
    final id = await _seed(tester, () async {
      final id = await env.card(name: 'Uzun adlı alışveriş kartı', opening: -123456789);
      await env.expense(id, 123456789, '2026-05-12', installments: 3, note: 'Uzun bir açıklama');
      return id;
    });
    await pumpApp(tester, env,
        location: Routes.card(id), size: const Size(360, 640), textScale: 2);
    await tester.ensureVisible(find.textContaining('Bankanızın ekstresi'));
    await tester.pumpAndSettle();
  });
}
