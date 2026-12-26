import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/app/widgets/tx_tile.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/features/transactions/detail/transaction_detail_screen.dart';
import 'package:para_dengem/features/transactions/add_edit/transaction_form_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 260));
  await settle(tester);
}

Future<void> _openFilter(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.tune));
  await settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

/// [count] gideri, bugünden geriye günde [perDay] adet olacak biçimde toplu ekler.
Future<void> _bulk(TestEnv env, String account, int count, {required int perDay}) =>
    env.db.batch((b) {
      final now = nowUtc();
      for (var i = 0; i < count; i++) {
        b.insert(
            env.db.transactions,
            TransactionsCompanion.insert(
              id: 'tx-${i.toString().padLeft(6, '0')}',
              kind: TxKind.expense,
              amount: 1000,
              accountId: account,
              categoryId: const Value(grocery),
              occurredOn: env.today.addDays(-(i ~/ perDay)),
              note: const Value('Toplu'),
              status: TxStatus.posted,
              createdAt: now,
              updatedAt: now,
            ));
      }
    });

void main() {
  testApp('güne göre gruplar; transfer tek satır ve gün netinin dışında', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      final cash = await env.cash();
      await env.expense(bank, 125050, '2026-05-15', note: 'Haftalık alışveriş');
      await env.income(bank, 200000, '2026-05-15');
      await env.transfer(bank, cash, 50000, '2026-05-15');
      await env.transfer(cash, bank, 7000, '2026-05-14');
      await env.expense(bank, 9900, '2026-04-30', note: 'Geçen ay');
    });
    await pumpApp(tester, env, location: Routes.transactions);

    expect(find.text('15 Mayıs 2026, Cuma'), findsOneWidget);
    expect(find.text('749,50\u00A0₺'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Günün neti: 749 lira 50 kuruş')), findsOneWidget);
    expect(find.text('Banka → Nakit'), findsOneWidget);
    // Yalnızca transfer olan günde net gösterilmez.
    expect(find.text('14 Mayıs 2026, Perşembe'), findsOneWidget);
    expect(find.text('0,00\u00A0₺'), findsNothing);
    expect(find.text('Geçen ay'), findsNothing);

    await tester.tap(find.byTooltip('Önceki ay'));
    await settle(tester);
    expect(find.text('Nisan 2026'), findsOneWidget);
    expect(find.text('Geçen ay'), findsOneWidget);
    expect(find.text('Banka → Nakit'), findsNothing);

    await tester.tap(find.text('Geçen ay'));
    await settle(tester);
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
  });

  testApp('boş ayda "Ekle" formu açar', (tester, env) async {
    await pumpApp(tester, env, location: Routes.transactions);
    expect(find.text('Bu ayda kayıt yok'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Ekle'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TransactionFormScreen), findsOneWidget);
  });

  testApp('"ikea" araması tüm aylarda "İKEA" notunu bulur (US-10)', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.expense(bank, 450000, '2026-02-10', note: 'İKEA kitaplık');
      await env.expense(bank, 1000, '2026-05-10', note: 'Ekmek');
    });
    await pumpApp(tester, env, location: Routes.transactions);

    await tester.enterText(find.byType(TextField), 'ikea');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Mayıs 2026'), findsOneWidget, reason: 'gecikme dolmadan aranmaz');
    await tester.pump(const Duration(milliseconds: 60));
    await settle(tester);
    expect(find.text('İKEA kitaplık'), findsOneWidget);
    expect(find.text('Ekmek'), findsNothing);
    expect(find.text('Tüm aylarda aranıyor'), findsOneWidget);
    expect(find.text('Mayıs 2026'), findsNothing);

    // Kategori adıyla da bulunur.
    await _search(tester, 'MARKET');
    expect(find.byType(TxTile), findsNWidgets(2));

    await tester.tap(find.byTooltip('Aramayı temizle'));
    await settle(tester);
    expect(find.text('Mayıs 2026'), findsOneWidget);
    expect(find.text('Ekmek'), findsOneWidget);
    expect(find.text('İKEA kitaplık'), findsNothing);
  });

  testApp('sonuç yoksa filtre temizlenir', (tester, env) async {
    await tester.runAsync(() async {
      await env.expense(await env.bank(), 1000, '2026-05-10', note: 'Ekmek');
    });
    await pumpApp(tester, env, location: Routes.transactions);
    await _search(tester, 'yok böyle');
    expect(find.text('Sonuç yok'), findsOneWidget);
    await tester.tap(find.text('Filtreyi temizle'));
    await settle(tester);
    expect(find.text('Ekmek'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testApp('filtre: tür, arşivli hesap, tutar; sayı görünür ve tek tek kaldırılır',
      (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      final old = await env.cash(name: 'Eski cüzdan');
      await env.expense(bank, 1000, '2026-05-10', note: 'Ekmek');
      await env.expense(old, 9000, '2026-05-10', note: 'Peynir');
      await env.expense(old, 50000, '2026-05-09', note: 'Ayakkabı');
      await env.income(old, 9000, '2026-05-08');
      await env.accounts.setArchived(old, true);
    });
    await pumpApp(tester, env, location: Routes.transactions);
    await _openFilter(tester);
    await _tap(tester, find.widgetWithText(FilterChip, 'Gider'));
    expect(find.text('Gelir kategorileri'), findsNothing);
    await _tap(tester, find.widgetWithText(FilterChip, 'Eski cüzdan (arşivde)'));

    final min = find.widgetWithText(TextField, 'En az');
    final max = find.widgetWithText(TextField, 'En çok');
    await tester.ensureVisible(min);
    await tester.enterText(min, '200');
    await tester.enterText(max, '100');
    await tester.pump();
    expect(find.text('En çok tutarı, en az tutarından küçük olamaz.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Uygula')).enabled,
        isFalse);
    await tester.enterText(min, '');
    await tester.pump();
    await _tap(tester, find.text('Uygula'));

    expect(find.text('Peynir'), findsOneWidget);
    expect(find.byType(TxTile), findsOneWidget);
    expect(find.byTooltip('Filtrele, 3 filtre etkin'), findsOneWidget);
    expect(find.text('Mayıs 2026'), findsOneWidget, reason: 'tarih yoksa ay geçerlidir');

    await tester.tap(find.descendant(
        of: find.widgetWithText(InputChip, 'En çok 100,00\u00A0₺'),
        matching: find.byTooltip('Filtreyi kaldır')));
    await settle(tester);
    expect(find.byType(TxTile), findsNWidgets(2));
    expect(find.byTooltip('Filtrele, 2 filtre etkin'), findsOneWidget);

    await tester.tap(find.text('Tümünü temizle'));
    await settle(tester);
    expect(find.byType(TxTile), findsNWidgets(4));
    expect(find.byTooltip('Filtrele'), findsOneWidget);
  });

  testApp('tür değişince görünmeyen kategori seçimi düşer', (tester, env) async {
    await tester.runAsync(() async {
      await env.expense(await env.bank(), 1000, '2026-05-10', note: 'Ekmek');
    });
    await pumpApp(tester, env, location: Routes.transactions);
    await _openFilter(tester);
    await _tap(tester, find.widgetWithText(FilterChip, 'Maaş'));
    await _tap(tester, find.widgetWithText(FilterChip, 'Gider'));
    await _tap(tester, find.text('Uygula'));
    expect(find.byTooltip('Filtrele, 1 filtre etkin'), findsOneWidget);
    expect(find.text('Ekmek'), findsOneWidget);
  });

  testApp('tarih aralığı ay seçiminin yerine geçer', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.expense(bank, 1000, '2026-04-02', note: 'Nisan ekmeği');
      await env.expense(bank, 1000, '2026-05-02', note: 'Erken');
      await env.expense(bank, 1000, '2026-05-12', note: 'Geç');
    });
    await pumpApp(tester, env, location: Routes.transactions);
    await _openFilter(tester);
    await _tap(tester, find.text('Bitiş'));
    await tester.tap(find.text('5').last);
    await tester.tap(find.text('Tamam'));
    await settle(tester);
    expect(find.text('5 Mayıs 2026, Salı'), findsOneWidget);
    await _tap(tester, find.text('Uygula'));

    expect(find.text('Seçilen tarih aralığı gösteriliyor'), findsOneWidget);
    expect(find.text('05.05.2026 ve öncesi'), findsOneWidget);
    expect(find.text('Nisan ekmeği'), findsOneWidget);
    expect(find.text('Erken'), findsOneWidget);
    expect(find.text('Geç'), findsNothing);
  });

  testApp('5.000 kayıtta yalnızca görünen satırlar kurulur, devamı kaydırınca gelir',
      (tester, env) async {
    await tester.runAsync(() async {
      await _bulk(env, await env.bank(), 5000, perDay: 50);
    });
    int built() => find.byType(TxTile, skipOffstage: false).evaluate().length;
    // Bu büyüklükte sorgu, `settle`in tanıdığı gerçek süreyi aşabilir.
    Future<void> loaded(Finder f) async {
      for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(f, findsWidgets);
    }

    final c = await pumpApp(tester, env);
    c.read(routerProvider).go(Routes.transactions);
    await tester.pump();
    await loaded(find.byType(TxTile));
    expect(built(), inInclusiveRange(1, 30));

    await tester.enterText(find.byType(TextField), 'toplu');
    await tester.pump(const Duration(milliseconds: 260));
    await loaded(find.text('Tüm aylarda aranıyor'));
    await loaded(find.byType(TxTile));
    expect(built(), inInclusiveRange(1, 30));

    // İlk sayfa 200 satırdır; 8 Mayıs ancak sonraki sayfalarda gelir.
    final target = find.text('8 Mayıs 2026, Cuma');
    for (var i = 0; i < 120 && target.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(built(), lessThan(40));
    }
    expect(target, findsOneWidget);
    expect(find.text('−\u00A0500,00\u00A0₺'), findsWidgets, reason: 'tam yüklenen günün neti');
  });

  for (final size in const [Size(390, 844), Size(360, 640)]) {
    testApp('%200 yazıda taşma yok (${size.width.toInt()}x${size.height.toInt()})',
        (tester, env) async {
      await tester.runAsync(() async {
        final bank = await env.bank(name: 'Uzun isimli maaş hesabı');
        await env.expense(bank, 9999999999999, '2026-05-15', note: 'Çok uzun bir not ' * 5);
      });
      await pumpApp(tester, env, location: Routes.transactions, textScale: 2, size: size);
      await _openFilter(tester);
      await _tap(tester, find.widgetWithText(FilterChip, 'Gider'));
      await _tap(tester, find.widgetWithText(FilterChip, 'Uzun isimli maaş hesabı'));
      await _tap(tester, find.text('Uygula'));
      expect(find.byTooltip('Filtrele, 2 filtre etkin'), findsOneWidget);
      await _search(tester, 'hiç yok');
      expect(find.text('Sonuç yok', skipOffstage: false), findsOneWidget);
    });
  }
}
