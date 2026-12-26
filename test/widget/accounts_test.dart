import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/features/accounts/account_form_screen.dart';
import 'package:para_dengem/features/accounts/accounts_screen.dart';
import 'package:para_dengem/features/credit_cards/card_detail_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> tapOn(WidgetTester tester, Finder f) async {
  await tester.pumpAndSettle(); // Odaklanan alan önce kendini görünür yapar.
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

Finder field(String label) => find.widgetWithText(TextField, label);

/// Akış sorgusu; `first` drift zamanlayıcısı bırakmasın diye doğrudan okunur.
Future<List<Account>> accounts(WidgetTester tester, TestEnv env) async =>
    (await tester.runAsync(() => (env.db.select(env.db.accounts)
          ..where((a) => a.deletedAt.isNull()))
        .get()))!;

Future<T> read<T>(WidgetTester tester, Future<T> Function() f) async =>
    (await tester.runAsync(f)) as T;

void main() {
  group('Hesaplar', () {
    testApp('boş durum hesap eklemeye götürür', (tester, env) async {
      await pumpApp(tester, env, location: Routes.accounts);
      expect(find.byType(FloatingActionButton), findsNothing);
      await tapOn(tester, find.text('Hesap ekle'));
      expect(find.byType(AccountFormScreen), findsOneWidget);
    });

    testApp('toplam varlık ve kart borcu ayrı; arşiv toplamlara girmez', (tester, env) async {
      await tester.runAsync(() async {
        await env.cash(opening: 10000);
        await env.bank(opening: 250000);
        final card = await env.card(opening: -30000);
        await env.expense(card, 1200000, '2026-05-02', installments: 12);
        final old = await env.bank(name: 'Eski', opening: 999900);
        await env.accounts.setArchived(old, true);
      });
      await pumpApp(tester, env, location: Routes.accounts);
      expect(find.text('2.600,00\u00a0₺'), findsOneWidget);
      // Başlıkta ve kartın kendisinde.
      expect(find.text('12.300,00\u00a0₺'), findsNWidgets(2));
      expect(find.text('37.700,00\u00a0₺'), findsOneWidget);
      expect(find.text('Eski'), findsNothing);
    });

    testApp('arşivlenen hesap açılır bölümden geri alınır', (tester, env) async {
      final id = await read(tester, () async {
        await env.cash();
        final id = await env.bank(name: 'Eski');
        await env.accounts.setArchived(id, true);
        return id;
      });
      await pumpApp(tester, env, location: Routes.accounts);
      await tapOn(tester, find.text('Arşivlenen hesaplar (1)'));
      await tapOn(tester, find.text('Arşivden çıkar'));
      expect(find.text('Arşivlenen hesaplar (1)'), findsNothing);
      expect(find.text('Eski'), findsOneWidget);
      expect((await accounts(tester, env)).firstWhere((a) => a.id == id).isArchived, isFalse);
    });

    testApp('sıra oklarla değişir ve kalıcıdır', (tester, env) async {
      await tester.runAsync(() async {
        await env.cash(name: 'A');
        await env.bank(name: 'B');
        await env.bank(name: 'C');
      });
      await pumpApp(tester, env, location: Routes.accounts);
      await tapOn(tester, find.byTooltip('Sırala'));
      await tapOn(tester, find.byTooltip('Yukarı taşı: C'));
      await tapOn(tester, find.byTooltip('Yukarı taşı: C'));
      await tapOn(tester, find.text('Bitti'));
      final list = await accounts(tester, env)
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(list.map((a) => a.name), ['C', 'A', 'B']);
      expect(tester.getTopLeft(find.text('C')).dy, lessThan(tester.getTopLeft(find.text('A')).dy));
    });

    testApp('sıralama kipi basılı tutup sürüklemeyi de destekler', (tester, env) async {
      await tester.runAsync(() async {
        await env.cash(name: 'A');
        await env.bank(name: 'B');
      });
      await pumpApp(tester, env, location: Routes.accounts);
      await tapOn(tester, find.byTooltip('Sırala'));
      final g = await tester.startGesture(tester.getCenter(find.text('A')));
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(0, 25));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await g.up();
      await settle(tester);
      final list = await accounts(tester, env)
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(list.map((a) => a.name), ['B', 'A']);
    });

    testApp('karta dokununca kart detayı, diğerinde form açılır', (tester, env) async {
      await tester.runAsync(() async {
        await env.bank(name: 'Vadesiz');
        await env.card(name: 'Bonus');
      });
      await pumpApp(tester, env, location: Routes.accounts);
      await tapOn(tester, find.text('Vadesiz'));
      expect(find.byType(AccountFormScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      await tapOn(tester, find.text('Bonus'));
      expect(find.byType(CardDetailScreen), findsOneWidget);
    });

    testApp('360x640 ve %200 yazıda taşma olmaz', (tester, env) async {
      await tester.runAsync(() async {
        await env.bank(name: 'Uzun adlı maaş ve kira hesabı', opening: 123456789012);
        await env.card(name: 'Kart', opening: -9000000);
        final old = await env.bank(name: 'Eski banka hesabı', opening: 123456789);
        await env.accounts.setArchived(old, true);
      });
      await pumpApp(tester, env,
          location: Routes.accounts, size: const Size(360, 640), textScale: 2);
      await tester.scrollUntilVisible(find.text('Arşivlenen hesaplar (1)'), 200,
          scrollable: find.descendant(
              of: find.byType(AccountsScreen), matching: find.byType(Scrollable)).first);
      await tapOn(tester, find.text('Arşivlenen hesaplar (1)'));
      expect(find.text('Limit aşıldı'), findsOneWidget);
      await tapOn(tester, find.byTooltip('Sırala'));
    });
  });

  group('Form', () {
    testApp('eksi bakiyeli banka hesabı ekler', (tester, env) async {
      await pumpApp(tester, env, location: Routes.accountNew());
      await tapOn(tester, find.text('Kaydet'));
      expect(find.text('Hesap adı girin'), findsOneWidget);
      await tester.enterText(field('Hesap adı'), '  Ek hesap ');
      await tester.enterText(field('Açılış bakiyesi'), '1250,5');
      await tapOn(tester, find.text('Bakiye eksi'));
      await tapOn(tester, find.text('Kaydet'));
      expect(find.byType(AccountFormScreen), findsNothing);
      final a = (await accounts(tester, env)).single;
      expect((a.name, a.type, a.openingBalance, a.icon, a.color),
          ('Ek hesap', AccountType.bank, -125050, 'bank', 'blue'));
    });

    testApp('kart: kesim günü zorunlu, açılış borcu eksi saklanır', (tester, env) async {
      await pumpApp(tester, env, location: Routes.accountNew());
      await tapOn(tester, find.text('Kredi kartı'));
      expect(find.text('Bakiye eksi'), findsNothing);
      await tester.enterText(field('Hesap adı'), 'Bonus');
      await tester.enterText(field('Açılış borcu'), '500');
      await tapOn(tester, find.text('Kaydet'));
      expect(find.text('1 ile 31 arasında bir gün girin'), findsOneWidget);
      expect(await accounts(tester, env), isEmpty);

      await tester.enterText(field('Hesap kesim günü'), '32');
      await settle(tester);
      expect(find.text('1 ile 31 arasında bir gün girin'), findsOneWidget);
      await tester.enterText(field('Hesap kesim günü'), '31');
      await settle(tester);
      expect(find.text('Sıradaki kesim 31 Mayıs, son ödeme 10 Haziran'), findsOneWidget);
      await tapOn(tester, find.bySemanticsLabel('Pembe'));
      await tapOn(tester, find.text('Kaydet'));

      final a = (await accounts(tester, env)).single;
      expect((a.type, a.openingBalance, a.color, a.icon),
          (AccountType.creditCard, -50000, 'pink', 'card'));
      final s = (await read(tester, () => env.accounts.cardSettings(a.id)))!;
      expect((s.statementDay, s.dueOffsetDays, s.dueDay, s.creditLimit, s.cutoffInclusive),
          (31, 10, null, null, true));
    });

    testApp('kart: sabit son ödeme günü, limit ve kesim kuralı', (tester, env) async {
      await pumpApp(tester, env, location: Routes.accountNew(type: AccountType.creditCard));
      await tester.enterText(field('Hesap adı'), 'Bonus');
      await tester.enterText(field('Hesap kesim günü'), '20');
      await tapOn(tester, find.text('Ayın sabit günü'));
      await tester.enterText(field('Son ödeme günü'), '5');
      await tester.enterText(field('Kart limiti (isteğe bağlı)'), '50000');
      await tapOn(tester, find.text('Kesim günü harcaması o ekstreye girsin'));
      expect(find.text('Sıradaki kesim 20 Mayıs, son ödeme 5 Haziran'), findsOneWidget);
      await tapOn(tester, find.text('Kaydet'));
      final a = (await accounts(tester, env)).single;
      final s = (await read(tester, () => env.accounts.cardSettings(a.id)))!;
      expect((s.statementDay, s.dueDay, s.creditLimit, s.cutoffInclusive), (20, 5, 5000000, false));
    });

    testApp('kart ayarı değişince uyarır; vazgeçilince kaydetmez', (tester, env) async {
      final (id, tx) = await read(tester, () async {
        final id = await env.card();
        return (id, await env.expense(id, 1000, '2026-05-11'));
      });
      await pumpApp(tester, env, location: Routes.accountEdit(id));
      expect(find.byType(ChoiceChip), findsNWidgets(2)); // Tür seçimi yok.
      await tester.enterText(field('Hesap kesim günü'), '15');
      await tapOn(tester, find.text('Kaydet'));
      expect(find.text('Dönemler yeniden hesaplansın mı?'), findsOneWidget);
      await tapOn(tester, find.text('Vazgeç'));
      expect((await read(tester, () => env.accounts.cardSettings(id)))!.statementDay, 10);

      await tapOn(tester, find.text('Kaydet'));
      await tapOn(tester, find.text('Yeniden hesapla'));
      expect(find.byType(AccountFormScreen), findsNothing);
      final month = await read(
          tester,
          () => (env.db.select(env.db.transactions)..where((t) => t.id.equals(tx)))
              .map((t) => t.statementMonth)
              .getSingle());
      expect(month, ym('2026-05'));
    });

    testApp('yalnızca ad değişince uyarmaz, bakiyeyi korur', (tester, env) async {
      final id = await read(tester, () async {
        final id = await env.card(opening: -75000);
        await env.expense(id, 1000, '2026-05-11');
        return id;
      });
      await pumpApp(tester, env, location: Routes.accountEdit(id));
      await tester.enterText(field('Hesap adı'), 'Yeni ad');
      await tapOn(tester, find.text('Kaydet'));
      expect(find.byType(AccountFormScreen), findsNothing);
      final a = (await accounts(tester, env)).single;
      expect((a.name, a.openingBalance), ('Yeni ad', -75000));
    });

    testApp('işlemi olan hesapta silme yerine arşivleme önerilir (US-03)', (tester, env) async {
      final id = await read(tester, () async {
        final id = await env.bank();
        await env.expense(id, 1000, '2026-05-11');
        return id;
      });
      await pumpApp(tester, env, location: Routes.accountEdit(id));
      await tapOn(tester, find.text('Hesabı sil'));
      expect(find.text('Bu hesap silinemez'), findsOneWidget);
      await tapOn(tester, find.widgetWithText(FilledButton, 'Arşivle'));
      expect(find.byType(AccountFormScreen), findsNothing);
      expect((await accounts(tester, env)).single.isArchived, isTrue);
    });

    testApp('işlemsiz kart silinir ve detay da kapanır', (tester, env) async {
      final id = await read(tester, () => env.card(name: 'Bonus'));
      await pumpApp(tester, env, location: Routes.accounts);
      await tapOn(tester, find.text('Bonus'));
      await tapOn(tester, find.byTooltip('Kartı düzenle'));
      await tapOn(tester, find.text('Hesabı sil'));
      await tapOn(tester, find.widgetWithText(FilledButton, 'Sil'));
      expect(find.byType(AccountsScreen), findsOneWidget);
      expect(find.byType(CardDetailScreen), findsNothing);
      expect(await read<AccountBalance?>(tester, () => env.accounts.balanceOf(id)), isNull);
    });

    testApp('bulunamayan hesap', (tester, env) async {
      await pumpApp(tester, env, location: Routes.accountEdit('yok'));
      expect(find.text('Seçilen kayıt bulunamadı.'), findsOneWidget);
    });

    testApp('360x640 ve %200 yazıda taşma olmaz', (tester, env) async {
      final id = await read(tester,
          () => env.card(settings: const CardDraft(statementDay: 10, dueDay: 25)));
      await pumpApp(tester, env,
          location: Routes.accountEdit(id), size: const Size(360, 640), textScale: 2);
      await tester.ensureVisible(find.text('Hesabı sil'));
      await tester.pumpAndSettle();
    });
  });
}
