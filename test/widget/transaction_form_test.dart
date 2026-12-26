import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/features/transactions/add_edit/category_grid.dart';
import 'package:para_dengem/features/transactions/add_edit/transaction_form_screen.dart';
import 'package:para_dengem/features/transactions/detail/transaction_detail_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

final _amount = find.widgetWithText(TextField, 'Tutar');
final _note = find.widgetWithText(TextField, 'Not');
final _save = find.widgetWithText(FilledButton, 'Kaydet');
final _saveNew = find.widgetWithText(OutlinedButton, 'Kaydet ve yeni');

void main() {
  Future<List<Tx>> rows(WidgetTester t, TestEnv env) async =>
      (await t.runAsync(() => (env.db.select(env.db.transactions)
            ..where((x) => x.deletedAt.isNull()))
          .get()))!;

  bool enabled(WidgetTester t, Finder f) => t.widget<ButtonStyleButton>(f).onPressed != null;

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await settle(t);
  }

  Future<void> choose(WidgetTester t, String field, String option) async {
    await tap(t, find.widgetWithText(InputDecorator, field));
    final o = find.descendant(of: find.byType(BottomSheet), matching: find.text(option));
    await t.scrollUntilVisible(o, 200,
        scrollable:
            find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).last);
    await t.tap(o);
    await settle(t);
  }

  bool selectedTile(WidgetTester t, String label) => t
      .widgetList<Semantics>(find.ancestor(
          of: find.descendant(of: find.byType(CategoryGrid), matching: find.text(label)),
          matching: find.byType(Semantics)))
      .any((s) => s.properties.selected ?? false);

  String amountText(WidgetTester t) => t.widget<TextField>(_amount).controller!.text;

  testApp('US-01: "+" → tutar → kategori → Kaydet; 1.250,50 kuruş olarak yazılır', (t, env) async {
    await t.runAsync(() => env.bank());
    await pumpApp(t, env);
    await t.tap(find.byTooltip('İşlem ekle'));
    await settle(t);

    expect(t.widget<EditableText>(find.descendant(of: _amount, matching: find.byType(EditableText)))
        .focusNode.hasFocus, isTrue);
    expect(t.testTextInput.isVisible, isTrue);
    expect(t.testTextInput.setClientArgs!['inputType']['name'], 'TextInputType.number');
    expect(find.text('Tutar girin'), findsOneWidget);
    expect(enabled(t, _save), isFalse);
    expect(enabled(t, _saveNew), isFalse);
    expect(selectedTile(t, 'Diğer'), isTrue);

    await t.enterText(_amount, '0');
    await t.pumpAndSettle();
    expect(enabled(t, _save), isFalse);
    expect(find.text('Tutar girin'), findsOneWidget);

    await t.enterText(_amount, '1.250,50');
    await t.pumpAndSettle();
    expect(find.text('Tutar girin'), findsNothing);
    await t.tap(find.text('Market'));
    await t.pump();
    await t.tap(_save);
    await settle(t);

    final tx = (await rows(t, env)).single;
    expect((tx.amount, tx.kind, tx.categoryId, tx.occurredOn),
        (125050, TxKind.expense, grocery, d('2026-05-15')));
    expect(find.byType(TransactionFormScreen), findsNothing);
  });

  testApp('son kullanılan kategori ve hesap önseçili, ilk sırada', (t, env) async {
    await t.runAsync(() async {
      await env.bank();
      final cash = await env.cash();
      await env.expense(cash, 1000, '2026-05-01', category: 'cat-expense-gift');
    });
    await pumpApp(t, env, location: Routes.txNew());
    expect(selectedTile(t, 'Hediye'), isTrue);
    expect(t.getTopLeft(find.text('Hediye')).dy, t.getTopLeft(find.text('Market')).dy);
    expect(t.getTopLeft(find.text('Hediye')).dx, lessThan(t.getTopLeft(find.text('Market')).dx));
    expect(find.text('Nakit'), findsOneWidget);
  });

  testApp('çok kategori: seçili olan görünür, gerisi "Tümü" ile açılır', (t, env) async {
    final last = (await t.runAsync(() async {
      final bank = await env.bank();
      String id = '';
      for (final n in ['Kahve', 'Spor', 'Evcil hayvan']) {
        id = await env.categories
            .create(name: n, kind: CategoryKind.expense, icon: 'coffee', color: 'amber');
      }
      await env.expense(bank, 100, '2026-05-01', category: id);
      return id;
    }))!;
    await pumpApp(t, env, location: Routes.txNew());
    expect(selectedTile(t, 'Evcil hayvan'), isTrue);
    expect(find.text('Spor'), findsNothing);
    await tap(t, find.text('Tümü'));
    expect(find.text('Spor'), findsOneWidget);
    await t.enterText(_amount, '5');
    await t.pump();
    await tap(t, _save);
    expect((await rows(t, env)).map((x) => x.categoryId), everyElement(last));
  });

  testApp('US-02: gelir', (t, env) async {
    await t.runAsync(() => env.bank());
    await pumpApp(t, env, location: Routes.txNew());
    await t.tap(find.text('Gelir'));
    await settle(t);
    await t.enterText(_amount, '40000');
    await tap(t, find.text('Maaş'));
    await tap(t, find.text('Dün'));
    await tap(t, _save);
    final tx = (await rows(t, env)).single;
    expect((tx.kind, tx.amount, tx.categoryId, tx.occurredOn),
        (TxKind.income, 4000000, salary, d('2026-05-14')));
  });

  testApp('US-04: aynı hesaba transfer pasif, farklı hesapta kaydedilir', (t, env) async {
    final (bank, cash) = (await t.runAsync(() async {
      final b = await env.bank(opening: 100000);
      final c = await env.cash();
      await env.accounts.create(
          name: 'Birikim', type: AccountType.savings, openingBalance: 0, color: 'green', icon: 'savings');
      return (b, c);
    }))!;
    await pumpApp(t, env, location: Routes.txNew(kind: TxKind.transfer));
    await t.enterText(_amount, '500');
    await t.pump();
    expect(find.text('Hesap seçin'), findsOneWidget);
    expect(enabled(t, _save), isFalse);
    expect(find.byType(CategoryGrid), findsNothing);

    await choose(t, 'Nereye', 'Banka');
    expect(find.text('Kaynak ve hedef hesap aynı olamaz.'), findsOneWidget);
    expect(enabled(t, _save), isFalse);

    await choose(t, 'Nereye', 'Nakit');
    expect(find.text('Kaynak ve hedef hesap aynı olamaz.'), findsNothing);
    await tap(t, _save);
    expect(await t.runAsync(() => env.balance(bank)), 50000);
    expect(await t.runAsync(() => env.balance(cash)), 50000);
  });

  testApp('tek hesapla transfer: hesap ekleme önerilir', (t, env) async {
    await t.runAsync(() => env.bank());
    await pumpApp(t, env, location: Routes.txNew(kind: TxKind.transfer));
    await t.enterText(_amount, '500');
    await t.pump();
    expect(find.text('Transfer için en az iki hesap gerekir.'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Hesap ekle'), findsOneWidget);
    expect(enabled(t, _save), isFalse);
    await t.runAsync(() => env.cash());
    await settle(t);
    expect(find.text('Transfer için en az iki hesap gerekir.'), findsNothing);
    expect(enabled(t, _save), isTrue);
  });

  testApp('hesap yoksa boş durum; hesap eklenince form gelir', (t, env) async {
    await pumpApp(t, env, location: Routes.txNew());
    expect(find.text('İşlem eklemek için önce bir hesap ekleyin.'), findsOneWidget);
    expect(_save, findsNothing);
    await t.runAsync(() => env.cash());
    await settle(t);
    expect(find.text('Nakit'), findsOneWidget);
    await t.enterText(_amount, '10');
    await t.pump();
    expect(enabled(t, _save), isTrue);
  });

  testApp('US-08: 1.000 TL 3 taksit önizlemesi ve kaydı', (t, env) async {
    await t.runAsync(() => env.card());
    await pumpApp(t, env, location: Routes.txNew());
    // Kesim ayın 10'u, bugün 15 Mayıs → Haziran ekstresi.
    expect(find.text('Haziran 2026 ekstresi'), findsOneWidget);
    await t.enterText(_amount, '1000');
    await choose(t, 'Taksit', '3 taksit');
    expect(find.text('3 taksit: ilk 333,34 ₺, sonra 333,33 ₺'.replaceAll(' ₺', '\u00A0₺')),
        findsOneWidget);
    expect(find.text('İlk taksit: Haziran 2026 ekstresi'), findsOneWidget);
    expect(find.text('Tekrarlayan işlem taksitli olamaz.'), findsOneWidget);

    await t.enterText(_amount, '0,02');
    await t.pump();
    expect(find.text('Tutar bu kadar taksite bölünemeyecek kadar küçük.'), findsOneWidget);
    expect(enabled(t, _save), isFalse);

    await t.enterText(_amount, '1000');
    await t.pump();
    await tap(t, _save);
    final all = await rows(t, env)
      ..sort((a, b) => a.installmentNo!.compareTo(b.installmentNo!));
    expect(all.map((x) => x.amount), [33334, 33333, 33333]);
    expect(all.first.statementMonth, ym('2026-06'));
  });

  testApp('birden çok artan kuruş ve eşit taksit metni', (t, env) async {
    await t.runAsync(() => env.card());
    await pumpApp(t, env, location: Routes.txNew());
    await t.enterText(_amount, '0,05');
    await choose(t, 'Taksit', '3 taksit');
    expect(find.text('3 taksit: ilk 2 taksit 0,02\u00A0₺, sonra 0,01\u00A0₺'), findsOneWidget);
    await t.enterText(_amount, '12000');
    await choose(t, 'Taksit', '12 taksit');
    expect(find.text('12 taksit: her biri 1.000,00\u00A0₺'), findsOneWidget);
  });

  testApp('US-09: "Borcu öde" öndolumu; kaynak kart değil banka olur', (t, env) async {
    final (bank, card) = (await t.runAsync(() async {
      final b = await env.bank(opening: 500000);
      final c = await env.card();
      await env.expense(c, 100000, '2026-05-02'); // son kullanılan hesap: kart
      return (b, c);
    }))!;
    await pumpApp(t, env,
        location: Routes.txNew(kind: TxKind.transfer, toAccountId: card, amount: 100000));
    expect(amountText(t), '1.000');
    await tap(t, _save);
    final tx = (await rows(t, env)).singleWhere((x) => x.kind == TxKind.transfer);
    expect((tx.accountId, tx.toAccountId, tx.amount), (bank, card, 100000));
  });

  testApp('US-09: son kullanılan hesap başka bir kartsa kaynak yine banka olur', (t, env) async {
    final (bank, card) = (await t.runAsync(() async {
      final b = await env.bank(opening: 500000);
      final c = await env.card();
      final other = await env.card(name: 'İkinci kart');
      await env.expense(c, 100000, '2026-05-02');
      await env.expense(other, 1000, '2026-05-03');
      return (b, c);
    }))!;
    await pumpApp(t, env,
        location: Routes.txNew(kind: TxKind.transfer, toAccountId: card, amount: 100000));
    await tap(t, _save);
    final tx = (await rows(t, env)).singleWhere((x) => x.kind == TxKind.transfer);
    expect((tx.accountId, tx.toAccountId), (bank, card));
  });

  testApp('taksit seçip bankada tekrarı açınca karta dönüş formu kilitlemez', (t, env) async {
    await t.runAsync(() async {
      await env.bank(name: 'Banka');
      await env.card(name: 'Kart');
    });
    await pumpApp(t, env, location: Routes.txNew());
    await t.enterText(_amount, '300');
    await choose(t, 'Hesap', 'Kart');
    await choose(t, 'Taksit', '3 taksit');
    await choose(t, 'Hesap', 'Banka');
    await tap(t, find.byType(Switch));
    await choose(t, 'Hesap', 'Kart');
    expect(t.widget<Switch>(find.byType(Switch)).onChanged, isNotNull);
    await tap(t, _save);
    expect(find.byType(TransactionFormScreen), findsNothing);
  });

  testApp('"Kaydet ve yeni" tür/hesap/tarihi korur, tutar ve notu temizler', (t, env) async {
    await t.runAsync(() => env.bank());
    await pumpApp(t, env, location: Routes.txNew());
    await t.enterText(_amount, '10');
    await tap(t, find.text('Dün'));
    await t.enterText(_note, 'ekmek');
    await tap(t, _saveNew);
    expect(find.text('Kaydedildi. Yeni işlemi girebilirsiniz.'), findsOneWidget);
    expect(amountText(t), isEmpty);
    expect(t.widget<TextField>(_note).controller!.text, isEmpty);
    expect(t.widget<TextField>(_amount).focusNode!.hasFocus, isTrue);
    expect(enabled(t, _save), isFalse);
    await t.enterText(_amount, '20');
    await t.pump();
    await tap(t, _save);
    final all = await rows(t, env);
    expect(all.map((x) => x.amount).toSet(), {1000, 2000});
    expect(all.map((x) => x.occurredOn).toSet(), {d('2026-05-14')});
  });

  testApp('US-05: tekrarla → kural, ilk dönem gerçekleşmiş', (t, env) async {
    await t.runAsync(() => env.bank());
    await pumpApp(t, env, location: Routes.txNew());
    await t.enterText(_amount, '15000');
    await t.pump();
    await tap(t, find.byType(Switch));
    expect(find.text('Her ay'), findsOneWidget);
    expect(find.textContaining('Sonraki: 15 Haziran 2026'), findsOneWidget);
    await tap(t, find.text('Haftalık'));
    await tap(t, find.byTooltip('Aralığı artır'));
    expect(find.text('2 haftada bir'), findsOneWidget);
    await tap(t, find.text('Onay iste'));
    await tap(t, find.text('Bitiş tarihi seç'));
    await tap(t, find.text('29'));
    await tap(t, find.text('Tamam'));
    await tap(t, _save);

    final rule = (await t.runAsync(() => env.db.select(env.db.recurringRules).get()))!.single;
    expect((rule.frequency, rule.interval, rule.mode, rule.endOn),
        (Frequency.weekly, 2, RecurringMode.confirm, d('2026-05-29')));
    expect((await rows(t, env)).single.status, TxStatus.posted);
    expect(find.text('Tekrarlayan işlem kaydedildi.'), findsOneWidget);
  });

  testApp('kartta tekrar açıkken taksit seçilemez', (t, env) async {
    await t.runAsync(() => env.card());
    await pumpApp(t, env, location: Routes.txNew());
    await tap(t, find.byType(Switch));
    expect(find.text('Tekrarlayan işlem taksitli olamaz.'), findsOneWidget);
    await tap(t, find.widgetWithText(InputDecorator, 'Taksit'));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testApp('düzenleme: arşivli hesap ve kategori seçili kalır', (t, env) async {
    final id = (await t.runAsync(() async {
      final old = await env.cash(name: 'Eski cüzdan');
      await env.bank();
      final tx = await env.expense(old, 5000, '2026-04-02', note: 'fiş');
      await env.accounts.setArchived(old, true);
      await env.categories.setArchived(grocery, true);
      return tx;
    }))!;
    await pumpApp(t, env, location: Routes.txEdit(id));
    expect(find.text('Eski cüzdan · Arşivde'), findsOneWidget);
    expect(selectedTile(t, 'Market'), isTrue);
    expect(find.text('02.04.2026'), findsOneWidget);
    expect(amountText(t), '50');
    expect(_saveNew, findsNothing);
    expect(find.byType(Switch), findsNothing);
    await t.enterText(_amount, '60');
    await t.pump();
    await tap(t, _save);
    final tx = (await rows(t, env)).single;
    expect((tx.id, tx.amount, tx.note), (id, 6000, 'fiş'));
  });

  testApp('taksit düzenleme planın tamamını açar; detay yeni kimliğe geçer', (t, env) async {
    final id = (await t.runAsync(() async {
      final c = await env.card();
      await env.expense(c, 120000, '2026-05-02', installments: 12, note: 'telefon');
      final all = await env.db.select(env.db.transactions).get();
      return all.firstWhere((x) => x.installmentNo == 4).id;
    }))!;
    final container = await pumpApp(t, env, location: Routes.tx(id));
    container.read(routerProvider).push<void>(Routes.txEdit(id)).ignore();
    await settle(t);
    expect(find.textContaining('planın tamamına uygulanır'), findsOneWidget);
    expect(amountText(t), '1.200');
    expect(find.text('12 taksit'), findsOneWidget);
    expect(find.text('02.05.2026'), findsOneWidget);
    await choose(t, 'Taksit', '6 taksit');
    await tap(t, _save);

    expect(find.byType(TransactionFormScreen), findsNothing);
    final all = await rows(t, env);
    expect(all.map((x) => x.amount), List.filled(6, 20000));
    final detail = t.widget<TransactionDetailScreen>(find.byType(TransactionDetailScreen));
    expect(all.map((x) => x.id), contains(detail.id));
    // Geri: eski detay altta kalmamalı.
    container.read(routerProvider).pop();
    await settle(t);
    expect(find.byType(TransactionDetailScreen), findsNothing);
  });

  testApp('onay bekleyen kayıt düzenlenince onaylanır', (t, env) async {
    final id = (await t.runAsync(() async {
      final b = await env.bank();
      await env.recurring.add(RuleDraft(
          template: TxDraft(
              kind: TxKind.expense,
              amount: 900,
              accountId: b,
              categoryId: grocery,
              date: d('2026-04-15')),
          frequency: Frequency.monthly,
          mode: RecurringMode.confirm));
      final all = await env.db.select(env.db.transactions).get();
      return all.singleWhere((x) => x.status == TxStatus.pending).id;
    }))!;
    await pumpApp(t, env, location: Routes.txEdit(id));
    expect(find.textContaining('onay bekliyor'), findsOneWidget);
    await tap(t, _save);
    expect((await rows(t, env)).map((x) => x.status), everyElement(TxStatus.posted));
  });

  testApp('silinmiş kayıt düzenlenemez', (t, env) async {
    await pumpApp(t, env, location: Routes.txEdit('yok'));
    expect(find.text('Seçilen kayıt bulunamadı.'), findsOneWidget);
  });

  testApp('kopyalama: alanlar aynı, tarih bugün', (t, env) async {
    final id = (await t.runAsync(() async {
      final b = await env.bank();
      return env.expense(b, 7550, '2026-03-01', note: 'pazar');
    }))!;
    await pumpApp(t, env, location: Routes.txNew(copyOf: id));
    expect(amountText(t), '75,50');
    await tap(t, _save);
    final all = await rows(t, env);
    final copy = all.singleWhere((x) => x.id != id);
    expect((copy.amount, copy.note, copy.occurredOn, copy.categoryId),
        (7550, 'pazar', d('2026-05-15'), grocery));
  });

  testApp('çıkış uyarısı yalnızca değişiklik varsa', (t, env) async {
    await t.runAsync(() => env.bank());
    final container = await pumpApp(t, env, location: Routes.txNew());
    await t.tap(find.byType(BackButton));
    await settle(t);
    expect(find.byType(TransactionFormScreen), findsNothing);

    container.read(routerProvider).push<void>(Routes.txNew()).ignore();
    await settle(t);
    await t.enterText(_amount, '5');
    await t.pump();
    await t.tap(find.byType(BackButton));
    await settle(t);
    expect(find.text('Kaydetmeden çıkılsın mı?'), findsOneWidget);
    await t.tap(find.text('Vazgeç'));
    await settle(t);
    expect(amountText(t), '5');
    await t.tap(find.byType(BackButton));
    await settle(t);
    await t.tap(find.text('Çık'));
    await settle(t);
    expect(find.byType(TransactionFormScreen), findsNothing);
    expect(await rows(t, env), isEmpty);
  });

  for (final (size, scale) in const [(Size(390, 844), 1.0), (Size(360, 640), 1.0), (Size(360, 640), 2.0)]) {
    testApp('Kaydet klavyenin üstünde: $size ×$scale', (t, env) async {
      await t.runAsync(() => env.card(name: 'Uzun adlı bir kredi kartı hesabı'));
      await pumpApp(t, env, location: Routes.txNew(), size: size, textScale: scale);
      t.view.viewInsets = const FakeViewPadding(bottom: 600); // 300 dp
      await t.pumpAndSettle();
      await t.enterText(_amount, '10');
      await t.pump();
      expect(t.getRect(_save).bottom, lessThanOrEqualTo(size.height - 300));
      expect(t.getTopLeft(_amount).dy, lessThan(size.height - 300));
      await choose(t, 'Taksit', '3 taksit');
      await choose(t, 'Taksit', 'Peşin');
      await tap(t, find.byType(Switch));
      await tap(t, _save);
      expect(await rows(t, env), hasLength(1));
    });
  }
}
