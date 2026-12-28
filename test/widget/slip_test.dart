import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/database.dart';

import '../support/pump.dart';

const _message = '14.05.2026 14:35 MIGROS 1.245,90 TL harcama yapıldı. Kalan limit 9.000,00 TL.\n'
    '14.05.2026 18:10 KAFE 54,10 TL harcama yapıldı.';

void main() {
  String? clipboard;

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await settle(t);
  }

  Future<void> openSheet(WidgetTester t, TestEnv env, {double textScale = 1, Size size = const Size(390, 844)}) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async =>
        call.method == 'Clipboard.getData' && clipboard != null ? {'text': clipboard} : null);
    await t.runAsync(() => env.bank());
    await pumpApp(t, env, location: Routes.txNew(), textScale: textScale, size: size);
    await tap(t, find.text('Mesajdan doldur'));
  }

  final apply = find.widgetWithText(FilledButton, 'Forma aktar');

  testApp('yapıştırılan mesajların toplamı mesajın günüyle gider olarak kaydedilir', (t, env) async {
    clipboard = _message;
    await openSheet(t, env);
    expect(t.widget<FilledButton>(apply).onPressed, isNull);

    await tap(t, find.text('Panodan yapıştır'));
    expect(find.text('Toplam (2 tutar)'), findsOneWidget);
    expect(find.text('1.300,00\u00A0₺'), findsOneWidget);
    expect(find.textContaining('Limit, bakiye ya da borç'), findsOneWidget);

    await tap(t, apply);
    expect(t.widget<TextField>(find.widgetWithText(TextField, 'Tutar')).controller!.text, '1.300');
    await tap(t, find.widgetWithText(FilledButton, 'Kaydet'));

    final rows = (await t.runAsync(() => env.db.select(env.db.transactions).get()))!;
    expect(rows.single.kind, TxKind.expense);
    expect(rows.single.amount, 130000);
    expect(rows.single.occurredOn, d('2026-05-14'));
    expect(rows.single.note, isEmpty);
  });

  testApp('tutarın işareti kaldırılıp eklenebilir; ikinci mesaj alta eklenir', (t, env) async {
    clipboard = 'A 100 TL harcama';
    await openSheet(t, env);
    await tap(t, find.text('Panodan yapıştır'));
    clipboard = 'B 50 TL harcama, kalan limit 900 TL';
    await tap(t, find.text('Panodan yapıştır'));
    expect(find.text('150,00\u00A0₺'), findsOneWidget);

    await tap(t, find.byType(Checkbox).last);
    expect(find.text('1.050,00\u00A0₺'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tap(t, find.byType(Checkbox).at(i));
    }
    expect(t.widget<FilledButton>(apply).onPressed, isNull);
  });

  testApp('boş pano ve tutarsız metin açıklanır', (t, env) async {
    clipboard = null;
    await openSheet(t, env);
    await tap(t, find.text('Panodan yapıştır'));
    expect(find.text('Panoda metin yok. Önce mesajı kopyalayın.').hitTestable(), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Mesaj'), 'Onay kodunuz 123456');
    await t.pump();
    expect(find.text('Bu metinde TL tutarı bulunamadı.'), findsOneWidget);
  });

  testApp('gelirde düğme görünmez', (t, env) async {
    await t.runAsync(env.bank);
    await pumpApp(t, env, location: Routes.txNew(kind: TxKind.income));
    expect(find.text('Kaydet'), findsOneWidget);
    expect(find.text('Mesajdan doldur'), findsNothing);
  });

  testApp('düzenlemede düğme görünmez', (t, env) async {
    final id = await t.runAsync(() async => env.expense(await env.bank(), 1000, '2026-05-14'));
    await pumpApp(t, env, location: Routes.txEdit(id!));
    expect(find.text('Kaydet'), findsOneWidget);
    expect(find.text('Mesajdan doldur'), findsNothing);
  });

  testApp('küçük ekranda %200 yazı ve klavyeyle taşmaz', (t, env) async {
    clipboard = _message;
    await openSheet(t, env, textScale: 2, size: const Size(320, 568));
    await tap(t, find.text('Panodan yapıştır'));
    t.view.viewInsets = const FakeViewPadding(bottom: 500);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testApp('kaldırılan işaret yeni mesaj yapıştırılınca geri gelmez', (t, env) async {
    clipboard = 'A 100 TL harcama\nC 30 TL harcama';
    await openSheet(t, env);
    await tap(t, find.text('Panodan yapıştır'));
    await tap(t, find.byType(Checkbox).first);
    clipboard = 'B 50 TL harcama';
    await tap(t, find.text('Panodan yapıştır'));
    expect(find.text('Toplam (2 tutar)'), findsOneWidget);
    expect(find.text('80,00\u00A0₺'), findsOneWidget);
  });
}
