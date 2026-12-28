import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:para_dengem/app/router.dart';

import '../support/pump.dart';

/// Android 15+ uygulamayı üç düğmeli gezinme çubuğunun altına da çizer.
void main() {
  const size = Size(390, 844), bar = 48.0;

  Future<void> open(WidgetTester t, TestEnv env, String location) async {
    await pumpApp(t, env, location: location, size: size);
    t.view
      ..padding = const FakeViewPadding(bottom: bar * 2)
      ..viewPadding = const FakeViewPadding(bottom: bar * 2);
    await settle(t);
  }

  void aboveBar(WidgetTester t, Finder f) =>
      expect(t.getRect(f).bottom, lessThanOrEqualTo(size.height - bar));

  testApp('süzgeç düğmeleri çubuğun üstünde', (t, env) async {
    await t.runAsync(env.bank);
    await open(t, env, Routes.transactions);
    await t.tap(find.byTooltip('Filtrele'));
    await settle(t);
    aboveBar(t, find.widgetWithText(FilledButton, 'Uygula'));
  });

  testApp('kategori sayfasında Kaydet çubuğun üstünde', (t, env) async {
    await open(t, env, Routes.categories);
    await t.tap(find.byType(FloatingActionButton));
    await settle(t);
    final save = find.widgetWithText(FilledButton, 'Kaydet');
    await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -2000));
    await settle(t);
    aboveBar(t, save);
  });

  testApp('gizlilik metninin sonu çubuğun üstünde', (t, env) async {
    await open(t, env, Routes.privacy);
    for (var i = 0; i < 5; i++) {
      await t.drag(find.byType(Scrollable).last, const Offset(0, -2000));
      await settle(t);
    }
    aboveBar(t, find.textContaining('Son güncelleme'));
  });

  for (final (name, location) in [('hesap', Routes.accountNew()), ('kural', Routes.recurringNew)]) {
    testApp('$name formu değişiklikle geri dönerken sorar', (t, env) async {
      await t.runAsync(env.bank);
      await pumpApp(t, env, location: location);
      await t.enterText(find.byType(TextField).first, '12');
      await settle(t);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Kaydetmeden çıkılsın mı?'), findsOneWidget);
      await t.tap(find.text('Çık'));
      await settle(t);
      expect(find.byType(TextField), findsNothing);
    });

    testApp('$name formu değişiklik yokken sormadan kapanır', (t, env) async {
      await t.runAsync(env.bank);
      await pumpApp(t, env, location: location);
      expect(find.byType(TextField), findsWidgets);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Kaydetmeden çıkılsın mı?'), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });
  }

  testApp('çok emojili uzun hesap adı açıklanır, kaydedilmez', (t, env) async {
    await pumpApp(t, env, location: Routes.accountNew());
    await t.enterText(find.byType(TextField).first, '👨‍👩‍👧‍👦' * 6);
    await settle(t);
    final save = find.widgetWithText(FilledButton, 'Kaydet');
    await t.ensureVisible(save);
    await t.tap(save);
    await settle(t);
    expect(find.text('En çok 60 karakter olabilir'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testApp('uzun hesap adı işlem satırını taşırmaz', (t, env) async {
    await t.runAsync(() async {
      final bank = await env.bank();
      await env.accounts.update(bank,
          name: 'Garanti BBVA Bonus Platinum Kredi Kartı Uzun Adı',
          openingBalance: 0,
          color: 'blue',
          icon: 'bank');
      await env.expense(bank, 124590, '2026-05-14');
    });
    await pumpApp(t, env, location: Routes.transactions, size: const Size(360, 640), textScale: 1.3);
    expect(t.takeException(), isNull);
    expect(t.getSize(find.text('Market').last).width, greaterThan(40));
  });

  testApp('yazar yazmaz açılan süzgeç aramayı silmez', (t, env) async {
    await t.runAsync(() async {
      final bank = await env.bank();
      await env.expense(bank, 1000, '2026-05-14', note: 'ikea');
      await env.expense(bank, 2000, '2026-05-14', note: 'baska');
    });
    await pumpApp(t, env, location: Routes.transactions);
    await t.enterText(find.byType(TextField).first, 'ikea');
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byTooltip('Filtrele'));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, 'Uygula'));
    await settle(t);
    expect(find.text('baska'), findsNothing);
  });
}
