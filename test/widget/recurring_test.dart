import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

RuleDraft _rent(String account,
        {String start = '2026-06-01',
        TxKind kind = TxKind.expense,
        String? to,
        String? category = 'cat-expense-housing',
        Frequency frequency = Frequency.monthly,
        int interval = 1,
        int? day,
        String? end,
        RecurringMode mode = RecurringMode.auto}) =>
    RuleDraft(
      template: TxDraft(
          kind: kind,
          amount: 1500000,
          accountId: account,
          toAccountId: to,
          categoryId: to == null ? category : null,
          date: d(start)),
      frequency: frequency,
      interval: interval,
      byMonthDay: day,
      endOn: end == null ? null : d(end),
      mode: mode,
    );

Future<List<RecurringRule>> _rules(WidgetTester tester, TestEnv env) async =>
    (await tester.runAsync(() async => [
          for (final v in await env.recurring.watch().first) v.rule,
        ]))!;

/// Onay bekleyenler dâhil.
Future<List<Tx>> _txs(WidgetTester tester, TestEnv env) async =>
    (await tester.runAsync(() => env.db.select(env.db.transactions).get()))!;

/// Gün ile ay arasında bölünmez boşluk vardır.
Finder _dated(String prefix, String date) => find.text('$prefix${date.replaceAll(' ', '\u00A0')}');

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

Future<void> _choose(WidgetTester tester, String field, String option) async {
  await _tap(
      tester,
      find.descendant(
          of: find.ancestor(of: find.text(field), matching: find.byType(InputDecorator)),
          matching: find.byWidgetPredicate((w) => w is DropdownButton)));
  final item = find.text(option).last;
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await settle(tester);
}

/// Tarih seçiciyi metin girişiyle doldurur.
Future<void> _date(WidgetTester tester, String field, String value) async {
  await _tap(tester, find.text(field));
  await tester.tap(find.byIcon(Icons.edit_outlined));
  await tester.pumpAndSettle();
  await tester.enterText(
      find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), value);
  await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.byType(TextButton)).last);
  await settle(tester);
}

bool _canSave(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Kaydet')).enabled;

Finder get _amount => find.byType(TextField).first;

void main() {
  testApp('boş durumdan forma gidilir', (tester, env) async {
    await tester.runAsync(env.bank);
    await pumpApp(tester, env, location: Routes.recurring);
    expect(find.text('Kira, maaş gibi düzenli işlemler ekleyin'), findsOneWidget);
    await _tap(tester, find.text('Kural ekle'));
    expect(find.text('Yeni kural'), findsOneWidget);
    expect(_canSave(tester), isFalse);
    expect(find.text('Tutar girin'), findsOneWidget);
  });

  testApp('hesap yokken önce hesap ister', (tester, env) async {
    await pumpApp(tester, env, location: Routes.recurringNew);
    expect(find.text('Kural eklemek için önce bir hesap ekleyin'), findsOneWidget);
    expect(find.text('Hesap ekle'), findsOneWidget);
  });

  testApp('takvim sözle anlatılır; duraklatma, sona erme', (tester, env) async {
    final ids = await tester.runAsync(() async {
      final bank = await env.bank(), cash = await env.cash();
      return [
        await env.recurring.add(_rent(bank, start: '2026-05-31', day: 31)),
        await env.recurring.add(_rent(bank,
            kind: TxKind.transfer,
            to: cash,
            start: '2026-05-18',
            frequency: Frequency.weekly,
            interval: 2)),
        await env.recurring.add(_rent(bank,
            start: '2026-05-10', frequency: Frequency.yearly, mode: RecurringMode.confirm)),
        await env.recurring.add(
            _rent(bank, start: '2026-05-01', frequency: Frequency.daily, end: '2026-05-03')),
      ];
    });
    await pumpApp(tester, env, location: Routes.recurring, size: const Size(390, 1200));
    expect(find.text('Her ay, ayın 31. günü'), findsOneWidget);
    expect(_dated('Sonraki: ', '31 Mayıs'), findsOneWidget);
    expect(find.text('Banka → Nakit'), findsOneWidget);
    expect(find.text('2 haftada bir, Pazartesi'), findsOneWidget);
    expect(find.text('Her yıl, 10 Mayıs'), findsOneWidget);
    expect(_dated('Sonraki: ', '10 Mayıs 2027'), findsOneWidget);
    expect(find.text('Onay iste · Banka'), findsOneWidget);
    expect(find.text('Her gün'), findsOneWidget);
    expect(find.text('Sona erdi'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(3));

    await _tap(tester, find.byType(Switch).first);
    expect(find.text('Duraklatıldı'), findsOneWidget);
    final paused = (await _rules(tester, env)).where((r) => r.isPaused);
    expect(paused.single.id, ids!.first);
    await _tap(tester, find.byType(Switch).first);
    expect(_dated('Sonraki: ', '31 Mayıs'), findsOneWidget);
  });

  testApp('arşivdeki hesabın kuralı devam ettirilemez', (tester, env) async {
    await tester.runAsync(() async {
      final bank = await env.bank();
      await env.recurring.add(_rent(bank));
      await env.accounts.setArchived(bank, true);
    });
    await pumpApp(tester, env, location: Routes.recurring);
    await _tap(tester, find.byType(Switch));
    expect(find.text('Bu hesap arşivde. Önce arşivden çıkarın.'), findsOneWidget);
    expect((await _rules(tester, env)).single.isPaused, isTrue);
  });

  testApp('silinen kuralın işlemleri kalır', (tester, env) async {
    await tester.runAsync(() async =>
        env.recurring.add(_rent(await env.bank(), start: '2026-04-01')));
    await pumpApp(tester, env, location: Routes.recurring);
    await _tap(tester, find.byTooltip('Seçenekler: Kira'));
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Eklenmiş işlemleriniz kalır'), findsOneWidget);
    await tester.tap(find.text('Sil'));
    await settle(tester);
    expect(find.text('Kural silindi'), findsOneWidget);
    expect(find.text('Kira, maaş gibi düzenli işlemler ekleyin'), findsOneWidget);
    expect(await _txs(tester, env), hasLength(2));
  });

  testApp('geçmiş başlangıçta kaç işlem ekleneceğini söyler ve ekler', today: '2026-05-31',
      (tester, env) async {
    await tester.runAsync(env.bank);
    await pumpApp(tester, env, location: Routes.recurringNew);
    await tester.enterText(_amount, '1250,5');
    await settle(tester);
    expect(find.text('Kategori seçin'), findsOneWidget);
    expect(_canSave(tester), isFalse);
    await _choose(tester, 'Kategori', 'Kira');
    expect(find.text('Bugünün işlemi kaydedince hemen eklenir.'), findsOneWidget);

    await _date(tester, 'Başlangıç tarihi', '31.01.2026');
    expect(find.text('Her ay, ayın 31. günü'), findsOneWidget);
    expect(find.text('Daha kısa aylarda ayın son günü kullanılır.'), findsOneWidget);
    expect(find.text('Başlangıç geçmişte: kaydedince 5 işlem hemen eklenir.'), findsOneWidget);
    expect(_dated('Sonraki: ', '30 Haziran'), findsOneWidget);
    await _tap(tester, find.text('Onay iste'));
    expect(find.text('4 tanesi onayınızı bekler.'), findsOneWidget);

    await _tap(tester, find.text('Kaydet'));
    expect(find.text('5 işlem şimdi eklensin mi?'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await settle(tester);
    expect(await _rules(tester, env), isEmpty);
    expect(_canSave(tester), isTrue);

    await _tap(tester, find.text('Kaydet'));
    await tester.tap(find.text('Kaydet').last);
    await settle(tester);
    expect(find.text('Kural kaydedildi'), findsOneWidget);
    final r = (await _rules(tester, env)).single;
    expect((r.amount, r.byMonthDay, r.mode), (125050, 31, RecurringMode.confirm));
    final txs = await _txs(tester, env);
    expect({for (final t in txs) t.occurredOn.iso},
        {'2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31'});
    expect(txs.where((t) => t.status == TxStatus.pending), hasLength(4));
  });

  testApp('transfer: aynı hesap kaydedilemez', (tester, env) async {
    await tester.runAsync(() async {
      await env.bank();
      await env.cash();
    });
    await pumpApp(tester, env, location: Routes.recurringNew);
    await tester.enterText(_amount, '500');
    await _tap(tester, find.text('Gelir'));
    await _choose(tester, 'Kategori', 'Maaş');
    await _tap(tester, find.text('Gider'));
    expect(find.text('Kategori seçin'), findsOneWidget);
    await _tap(tester, find.text('Transfer'));
    expect(_canSave(tester), isTrue);
    await _choose(tester, 'Hedef hesap', 'Banka');
    expect(find.text('Kaynak ve hedef hesap aynı olamaz.'), findsNWidgets(2));
    expect(_canSave(tester), isFalse);
    await _choose(tester, 'Hedef hesap', 'Nakit');
    await _tap(tester, find.text('Haftalık'));
    await _date(tester, 'Başlangıç tarihi', '18.05.2026');
    final interval = find.widgetWithText(TextField, 'Kaç haftada bir?');
    await tester.enterText(interval, '0');
    await settle(tester);
    expect(find.text('1 ile 99 arasında bir sayı girin'), findsNWidgets(2));
    expect(_canSave(tester), isFalse);
    await tester.enterText(interval, '2');
    await settle(tester);
    expect(find.text('2 haftada bir, Pazartesi'), findsOneWidget);
    expect(_dated('İlk işlem: ', '18 Mayıs'), findsOneWidget);
    await _tap(tester, find.text('Kaydet'));
    final r = (await _rules(tester, env)).single;
    expect((r.templateKind, r.frequency, r.interval, r.byMonthDay, r.categoryId),
        (TxKind.transfer, Frequency.weekly, 2, null, null));
    expect(await _txs(tester, env), isEmpty);
  });

  testApp('tek hesapla transfer kaydedilemez', (tester, env) async {
    await tester.runAsync(env.bank);
    await pumpApp(tester, env, location: Routes.recurringNew);
    await tester.enterText(_amount, '500');
    await _tap(tester, find.text('Transfer'));
    expect(find.text('Transfer için en az iki hesap gerekir'), findsOneWidget);
    expect(_canSave(tester), isFalse);
  });

  testApp('bitiş başlangıçtan önce olamaz, kaldırılabilir', (tester, env) async {
    await tester.runAsync(env.bank);
    await pumpApp(tester, env, location: Routes.recurringNew);
    await tester.enterText(_amount, '100');
    await _choose(tester, 'Kategori', 'Kira');
    await _date(tester, 'Bitiş tarihi (isteğe bağlı)', '20.05.2026');
    await _date(tester, 'Başlangıç tarihi', '01.06.2026');
    expect(find.text('Bitiş tarihi başlangıçtan önce olamaz.'), findsNWidgets(2));
    expect(_canSave(tester), isFalse);
    await _tap(tester, find.byTooltip('Bitiş tarihini kaldır'));
    expect(_canSave(tester), isTrue);
  });

  testApp('düzenleme dolu gelir, yalnızca geleceği etkiler', (tester, env) async {
    final id = await tester.runAsync(() async =>
        env.recurring.add(_rent(await env.bank(), start: '2026-04-01', day: 1)));
    await pumpApp(tester, env, location: Routes.recurringEdit(id!));
    expect(find.text('Kuralı düzenle'), findsOneWidget);
    expect(find.textContaining('yalnızca gelecek dönemleri etkiler'), findsOneWidget);
    expect(tester.widget<TextField>(_amount).controller!.text, '15.000');
    expect(_dated('Sonraki: ', '1 Haziran'), findsOneWidget);
    await tester.enterText(_amount, '18000');
    await _choose(tester, 'Ayın günü', '5');
    expect(_dated('Sonraki: ', '5 Haziran'), findsOneWidget);
    await _tap(tester, find.text('Kaydet'));
    final r = (await _rules(tester, env)).single;
    expect((r.amount, r.byMonthDay), (1800000, 5));
    final txs = await _txs(tester, env);
    expect([for (final t in txs) t.amount], [1500000, 1500000]);
  });

  testApp('bulunmayan kural', (tester, env) async {
    await pumpApp(tester, env, location: Routes.recurringEdit('yok'));
    expect(find.text('Seçilen kayıt bulunamadı.'), findsOneWidget);
  });

  testApp('küçük ekranda %200 yazıyla taşmaz; hedefler etiketli ve 48 dp', (tester, env) async {
    final handle = tester.ensureSemantics();
    final id = await tester.runAsync(() async {
      final bank = await env.bank(name: 'Garanti maaş hesabı');
      final cash = await env.cash(name: 'Birikim hesabı');
      await env.recurring.add(_rent(bank, kind: TxKind.transfer, to: cash));
      return env.recurring.add(_rent(bank));
    });
    final c = await pumpApp(tester, env,
        location: Routes.recurring, textScale: 2, size: const Size(360, 640));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    c.read(routerProvider).push<void>(Routes.recurringEdit(id!)).ignore();
    await settle(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await _tap(tester, find.text('Onay iste'));
    await tester.ensureVisible(find.text('Kaydet'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testApp('işlem formundan bugün açılan kural sonraki ayı gösterir', (tester, env) async {
    final id = await tester.runAsync(() async => env.recurring.add(_rent(await env.bank(), start: '2026-05-15')));
    await pumpApp(tester, env, location: Routes.recurringEdit(id!));
    expect(_dated('Sonraki: ', '15 Haziran'), findsOneWidget);
  });
}
