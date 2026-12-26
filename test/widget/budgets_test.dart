import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/app/theme/icons.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Finder _text(String s) => find.textContaining(s, findRichText: true);

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

void main() {
  testApp('%80 eşiği: kalan tutar, ⚠ ve metin; transfer ve kart ödemesi sayılmaz',
      (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank(opening: 5000000);
      final card = await env.card();
      await env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 500000);
      await env.expense(bank, 400000, '2026-05-03');
      await env.transfer(bank, card, 300000, '2026-05-04');
    });
    await pumpApp(tester, env, location: Routes.budgets);
    expect(_text('1.000,00\u00A0₺ kaldı'), findsOneWidget);
    expect(find.text('Limite yaklaşıldı'), findsOneWidget);
    expect(find.byIcon(AppIcons.warning), findsOneWidget);
    expect(find.textContaining('Transferler ve kart borcu'), findsOneWidget);
  });

  testApp('%80 altında uyarı yok, aşımda "aşıldı", limit tam dolunca aşım sayılmaz',
      (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      final m = ym('2026-05');
      await env.budgets.setLimit(month: m, amount: 1000000);
      await env.budgets.setLimit(categoryId: grocery, month: m, amount: 100000);
      await env.budgets.setLimit(categoryId: 'cat-expense-food', month: m, amount: 50000);
      await env.expense(bank, 125000, '2026-05-03');
      await env.expense(bank, 50000, '2026-05-03', category: 'cat-expense-food');
    });
    await pumpApp(tester, env, location: Routes.budgets);
    expect(_text('8.250,00\u00A0₺ kaldı'), findsOneWidget);
    expect(_text('250,00\u00A0₺ aşıldı'), findsOneWidget);
    expect(find.text('Bütçe aşıldı'), findsOneWidget);
    expect(find.text('Limit doldu'), findsOneWidget);
    expect(find.text('Limite yaklaşıldı'), findsNothing);
  });

  testApp('günlük harcanabilir yalnızca içinde bulunulan ayda', (tester, env) async {
    await tester.runAsync(() => env.budgets.setLimit(month: ym('2026-04'), amount: 1700000));
    await pumpApp(tester, env, location: Routes.budgets);
    expect(find.text('Günlük harcayabileceğiniz'), findsOneWidget);
    expect(find.text('1.000,00\u00A0₺'), findsOneWidget); // 17.000 / 17 gün
    await tester.tap(find.byTooltip('Önceki ay'));
    await settle(tester);
    expect(find.text('Nisan 2026'), findsOneWidget);
    expect(_text('17.000,00\u00A0₺ kaldı'), findsOneWidget);
    expect(find.text('Günlük harcayabileceğiniz'), findsNothing);
  });

  testApp('boş durumdan öneriyle toplam bütçe kurulur', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.expense(bank, 300000, '2026-03-03');
      await env.expense(bank, 500000, '2026-04-03');
    });
    await pumpApp(tester, env, location: Routes.budgets);
    expect(find.text('Son 3 ay ortalama gideriniz'), findsOneWidget);
    expect(find.text('4.000,00\u00A0₺'), findsOneWidget);
    await tester.tap(find.text('Bütçe oluştur'));
    await settle(tester);

    await tester.tap(find.text('Kaydet'));
    await settle(tester);
    expect(find.text('Tutar girin'), findsOneWidget);

    expect(find.textContaining('Mayıs 2026 ve sonrası'), findsOneWidget);
    await tester.tap(find.text('Son 3 ay ortalamasını kullan: 4.000,00\u00A0₺'));
    await tester.pump();
    expect(find.text('Tutar girin'), findsNothing);
    await tester.tap(find.text('Kaydet'));
    await settle(tester);
    expect(find.text('Aylık limit'), findsNothing);
    expect(_text('4.000,00\u00A0₺ kaldı'), findsOneWidget);
  });

  testApp('kategori seçilir; bütçesi olan kategori tekrar sunulmaz', (tester, env) async {
    await tester.runAsync(
        () => env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 100000));
    await pumpApp(tester, env, location: Routes.budgets);
    await tester.tap(find.text('Kategori bütçesi ekle'));
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'Market'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Ulaşım'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '750');
    await tester.tap(find.text('Kaydet'));
    await settle(tester);
    expect(_text('750,00\u00A0₺ kaldı'), findsOneWidget);
  });

  testApp('düzenleme ve kaldırma önceki ayı değiştirmez', (tester, env) async {
    await tester.runAsync(() => env.budgets.setLimit(month: ym('2026-04'), amount: 100000));
    await pumpApp(tester, env, location: Routes.budgets);
    await tester.tap(find.byTooltip('Toplam bütçeyi düzenle'));
    await settle(tester);
    expect(find.text('1.000'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2000');
    await tester.tap(find.text('Kaydet'));
    await settle(tester);
    expect(_text('2.000,00\u00A0₺ kaldı'), findsOneWidget);

    await tester.tap(find.byTooltip('Toplam bütçeyi düzenle'));
    await settle(tester);
    await _scrollTo(tester, find.text('Bütçeyi kaldır'));
    await tester.tap(find.text('Bütçeyi kaldır'));
    await settle(tester);
    await tester.tap(find.text('Vazgeç'));
    await settle(tester);
    await tester.tap(find.text('Bütçeyi kaldır'));
    await settle(tester);
    await tester.tap(find.text('Kaldır'));
    await settle(tester);
    expect(find.text('Bütçe oluştur'), findsOneWidget);

    await tester.tap(find.byTooltip('Önceki ay'));
    await settle(tester);
    expect(_text('1.000,00\u00A0₺ kaldı'), findsOneWidget);
  });

  testApp('küçük ekranda %200 yazıyla sayfa ve bütçe ekranı taşmaz', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.expense(bank, 1234567890, '2026-04-03');
      await env.expense(bank, 1234567890, '2026-05-03');
      await env.budgets.setLimit(month: ym('2026-05'), amount: 1100000000);
      await env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 1300000000);
    });
    await pumpApp(tester, env,
        location: Routes.budgets, textScale: 2, size: const Size(360, 640));
    await tester.tap(find.byTooltip('Toplam bütçeyi düzenle'));
    await settle(tester);
    await _scrollTo(tester, find.text('Bütçeyi kaldır'));
    expect(tester.takeException(), isNull);
  });
}
