import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/features/transactions/add_edit/transaction_form_screen.dart';
import 'package:para_dengem/features/transactions/detail/transaction_detail_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

/// İşlemler sekmesinden satıra dokunarak detaya gider.
Future<void> _openFromList(WidgetTester tester, TestEnv env, String text) async {
  await pumpApp(tester, env, location: Routes.transactions);
  await _tap(tester, find.text(text));
}

Future<List<TxView>> _all(WidgetTester tester, TestEnv env) async =>
    (await tester.runAsync(() => env.transactions.watch(const TxFilter()).first))!;

/// Kira: 1 Mayıs'ta başlayan, onaylı aylık kural; 1 Haziran kaydı onay bekler.
Future<String> _pendingRent(TestEnv env) async {
  final bank = await env.bank();
  env.today = d('2026-05-01');
  await env.recurring.add(RuleDraft(
    template: TxDraft(
        kind: TxKind.expense,
        amount: 2500000,
        accountId: bank,
        categoryId: 'cat-expense-housing',
        date: d('2026-05-01'),
        note: 'Ev kirası'),
    frequency: Frequency.monthly,
    mode: RecurringMode.confirm,
  ));
  env.today = d('2026-06-02');
  await env.recurring.generateDue();
  return (await env.transactions.watchPending().first).single.tx.id;
}

void main() {
  testApp('kart harcamasının tüm alanları, ekstresi ve son ödeme günü', (tester, env) async {
    final id = await tester.runAsync(() async =>
        env.expense(await env.card(name: 'Bonus'), 100000, '2026-05-11', note: 'Haftalık'));
    await pumpApp(tester, env, location: Routes.tx(id!));
    for (final t in [
      '−\u00A01.000,00\u00A0₺',
      'Gider',
      'Market',
      'Bonus',
      '11 Mayıs 2026, Pazartesi',
      'Haftalık',
      'Haziran 2026',
      '20 Haziran 2026, Cumartesi',
      'Gerçekleşti',
    ]) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('Taksit planı'), findsNothing);
  });

  testApp('transferde kaynak ve hedef hesap görünür', (tester, env) async {
    final id = await tester.runAsync(
        () async => env.transfer(await env.bank(), await env.cash(), 50000, '2026-05-15'));
    await pumpApp(tester, env, location: Routes.tx(id!));
    expect(find.text('Banka → Nakit'), findsOneWidget);
    expect(find.text('Kaynak hesap'), findsOneWidget);
    expect(find.text('Hedef hesap'), findsOneWidget);
    expect(find.text('Kategori'), findsNothing);
  });

  testApp('silme onaylanır, ekran kapanır, "Geri al" kaydı döndürür', (tester, env) async {
    await tester.runAsync(
        () async => env.expense(await env.bank(), 1000, '2026-05-10', note: 'Ekmek'));
    await _openFromList(tester, env, 'Ekmek');

    await _tap(tester, find.byTooltip('Sil'));
    await _tap(tester, find.text('Vazgeç'));
    expect(await _all(tester, env), hasLength(1));

    await _tap(tester, find.byTooltip('Sil'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sil'));
    await settle(tester);
    expect(find.byType(TransactionDetailScreen), findsNothing);
    expect(find.text('İşlem silindi'), findsOneWidget);
    expect(find.text('Ekmek'), findsNothing);
    expect(await _all(tester, env), isEmpty);

    await _tap(tester, find.text('Geri al'));
    expect(find.text('Ekmek'), findsOneWidget);
    expect(await _all(tester, env), hasLength(1));
  });

  testApp('taksit planı, takvimi ve durumları', (tester, env) async {
    final id = await tester.runAsync(() async =>
        env.expense(await env.card(), 100000, '2026-04-05', note: 'Kulaklık', installments: 3));
    await pumpApp(tester, env, location: Routes.tx(id!));
    expect(find.text('1/3 taksit'), findsOneWidget);
    expect(find.text('1.000,00\u00A0₺'), findsOneWidget);
    expect(find.text('5 Nisan 2026, Pazar'), findsOneWidget);
    await tester.ensureVisible(find.text('3. taksit'));
    expect(find.text('333,34\u00A0₺'), findsOneWidget);
    expect(find.text('333,33\u00A0₺'), findsNWidgets(2));
    // 10 Nisan ve 10 Mayıs ekstreleri kesildi, Haziran bekliyor.
    expect(find.text('Ekstreye yansıdı'), findsNWidgets(2));
    expect(find.text('Gelecek'), findsOneWidget);
  });

  testApp('taksitte "Sadece bu taksit" yalnızca birini siler', (tester, env) async {
    await tester.runAsync(() async =>
        env.expense(await env.card(), 300000, '2026-04-05', note: 'Kulaklık', installments: 3));
    await _openFromList(tester, env, '2/3 taksit · Kulaklık');
    await _tap(tester, find.byTooltip('Sil'));
    await _tap(tester, find.text('Sadece bu taksit'));
    expect(find.text('Taksit silindi'), findsOneWidget);
    expect((await _all(tester, env)).map((v) => v.tx.installmentNo), [3, 1]);
    await _tap(tester, find.text('Geri al'));
    expect(await _all(tester, env), hasLength(3));
  });

  testApp('taksitte "Tüm taksitler" planı siler ve geri alınabilir', (tester, env) async {
    await tester.runAsync(() async =>
        env.expense(await env.card(), 300000, '2026-04-05', note: 'Kulaklık', installments: 3));
    await _openFromList(tester, env, '2/3 taksit · Kulaklık');
    await _tap(tester, find.byTooltip('Sil'));
    await _tap(tester, find.text('Tüm taksitler'));
    expect(find.byType(TransactionDetailScreen), findsNothing);
    expect(await _all(tester, env), isEmpty);
    await _tap(tester, find.text('Geri al'));
    expect(await _all(tester, env), hasLength(3));
  });

  testApp('bekleyen işlem onaylanır', (tester, env) async {
    final id = await tester.runAsync(() => _pendingRent(env));
    await pumpApp(tester, env, location: Routes.tx(id!));
    expect(find.text('Onay bekliyor'), findsWidgets);
    expect(find.text('Her ay'), findsOneWidget);
    await _tap(tester, find.text('Onayla'));
    expect(find.text('Onayla'), findsNothing);
    expect(find.text('Gerçekleşti'), findsOneWidget);
    expect((await _all(tester, env)).map((v) => v.tx.id), contains(id));
  });

  testApp('bekleyen işlem reddedilir ve geri alınabilir', (tester, env) async {
    final id = await tester.runAsync(() => _pendingRent(env));
    await pumpApp(tester, env, location: Routes.tx(id!));
    await _tap(tester, find.text('Reddet'));
    expect(find.byType(TransactionDetailScreen), findsNothing);
    expect(find.text('İşlem reddedildi'), findsOneWidget);
    Future<int> pending() async =>
        (await tester.runAsync(() => env.transactions.watchPending().first))!.length;
    expect(await pending(), 0);
    await _tap(tester, find.text('Geri al'));
    expect(await pending(), 1);
  });

  testApp('silinen kuraldan gelen işlem de açılır', (tester, env) async {
    final id = await tester.runAsync(() async {
      final id = await _pendingRent(env);
      await env.transactions.confirmPending(id);
      final rules = await env.recurring.watch().first;
      await env.recurring.delete(rules.single.rule.id);
      return id;
    });
    await pumpApp(tester, env, location: Routes.tx(id!));
    expect(find.text('Tekrarlayan işlemden oluştu, kural silinmiş'), findsOneWidget);
  });

  testApp('düzenle ve kopyala doğru formu açar', (tester, env) async {
    final id = await tester.runAsync(() async => env.expense(await env.bank(), 1000, '2026-05-10'));
    final c = await pumpApp(tester, env, location: Routes.tx(id!));
    for (final (tooltip, check) in <(String, bool Function(TransactionFormScreen))>[
      ('Düzenle', (f) => f.editId == id),
      ('Kopyala', (f) => f.copyOf == id),
    ]) {
      await tester.tap(find.byTooltip(tooltip));
      await settle(tester);
      expect(check(tester.widget(find.byType(TransactionFormScreen))), isTrue, reason: tooltip);
      c.read(routerProvider).pop();
      await settle(tester);
      expect(find.byType(TransactionDetailScreen), findsOneWidget);
    }
  });

  testApp('taksitli kayıt düzenlenince yeni kaydın detayına geçer', (tester, env) async {
    final (id, card) = (await tester.runAsync(() async {
      final card = await env.card();
      return (await env.expense(card, 300000, '2026-04-05', installments: 3), card);
    }))!;
    final c = await pumpApp(tester, env, location: Routes.tx(id));
    await tester.tap(find.byTooltip('Düzenle'));
    await settle(tester);
    final next = await tester.runAsync(() => env.transactions.update(
        id,
        TxDraft(
            kind: TxKind.expense,
            amount: 600000,
            accountId: card,
            categoryId: grocery,
            date: d('2026-04-05'),
            installments: 6)));
    c.read(routerProvider).pop(next);
    await settle(tester);
    expect(find.text('1/6 taksit'), findsOneWidget);
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
  });

  testApp('formdan taksit planı değişince yeni detay açık kalır', (tester, env) async {
    final id = (await tester.runAsync(() async {
      final card = await env.card();
      return env.expense(card, 300000, '2026-04-05', installments: 3);
    }))!;
    await pumpApp(tester, env, location: Routes.accounts);
    final router = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(routerProvider);
    router.push<void>(Routes.tx(id)).ignore();
    await settle(tester);
    await tester.tap(find.byTooltip('Düzenle'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Tutar'), '6000');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Kaydet'));
    // Geçiş sürerken kare kare: eski ekran arada yenisini kapatmamalı.
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 17));
    }
    await settle(tester);
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(tester.widget<TransactionDetailScreen>(find.byType(TransactionDetailScreen)).id,
        isNot(id));
    expect(tester.takeException(), isNull);
  });

  testApp('olmayan kayıt mesajla karşılanır ve geri dönülür', (tester, env) async {
    await pumpApp(tester, env, location: Routes.tx('yok'));
    expect(find.text('Bu işlem bulunamadı. Silinmiş olabilir.'), findsOneWidget);
    expect(find.byTooltip('Sil'), findsNothing);
    await _tap(tester, find.text('Geri dön'));
    expect(find.byType(TransactionDetailScreen), findsNothing);
  });

  testApp('%200 yazıda 360x640 ekranda taşma yok', (tester, env) async {
    final id = await tester.runAsync(() async => env.expense(
        await env.card(name: 'Uzun isimli kredi kartı'), 9999999999999, '2026-04-05',
        note: 'Çok uzun bir not ' * 6, installments: 36));
    await pumpApp(tester, env, location: Routes.tx(id!), textScale: 2, size: const Size(360, 640));
    await tester.tap(find.byTooltip('Sil'));
    await settle(tester);
    expect(find.text('Tüm taksitler'), findsOneWidget);
    await _tap(tester, find.text('Vazgeç'));
    await tester.drag(find.byType(ListView), const Offset(0, -20000));
    await settle(tester);
    expect(find.text('36. taksit'), findsOneWidget);
  });
}
