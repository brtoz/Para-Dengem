import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/features/dashboard/dashboard_screen.dart';
import 'package:para_dengem/features/onboarding/onboarding_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<void> toAccountStep(WidgetTester tester) async {
  await tester.tap(find.text('Başlayın'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Devam et'));
  await tester.pumpAndSettle();
}

Future<void> finish(WidgetTester tester) async {
  await tester.tap(find.text('Hesabı oluştur'));
  await settle(tester);
}

Future<List<AccountBalance>> balances(WidgetTester tester, TestEnv env) async =>
    (await tester.runAsync(() => env.accounts.watchBalances().first))!;

void main() {

  testApp('varsayılanlarla üç dokunuşta Özet açılır', (tester, env) async {
    await pumpApp(tester, env, onboarded: false);
    expect(find.text('Adım 1 / 3'), findsOneWidget);
    await tester.tap(find.text('Başlayın'));
    await tester.pumpAndSettle();
    expect(find.text('Türk lirası (₺)'), findsOneWidget);
    expect(find.textContaining('yalnızca Türk lirası'), findsOneWidget);
    await tester.tap(find.text('Devam et'));
    await tester.pumpAndSettle();
    await finish(tester);

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.text('İlk harcamanızı ekleyin'), findsOneWidget);
    final b = (await balances(tester, env)).single;
    expect((b.account.name, b.account.type, b.balance), ('Nakit', AccountType.cash, 0));
  });

  testApp('ekside banka hesabı negatif açılır', (tester, env) async {
    await pumpApp(tester, env, onboarded: false);
    await toAccountStep(tester);
    expect(find.text('Hesap ekside'), findsNothing);
    await tester.tap(find.text('Banka'));
    await tester.pumpAndSettle();
    expect(find.text('Banka hesabı'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '1250,50');
    await tester.tap(find.byType(Switch));
    await finish(tester);
    final b = (await balances(tester, env)).single;
    expect((b.account.type, b.balance), (AccountType.bank, -125050));
  });

  testApp('yazılan ad tür değişince korunur; boş ad ve geçersiz tutar uyarır',
      (tester, env) async {
    await pumpApp(tester, env, onboarded: false);
    await toAccountStep(tester);
    await tester.enterText(find.byType(TextField).first, 'Cüzdan');
    await tester.tap(find.text('Banka'));
    await tester.pumpAndSettle();
    expect(find.text('Cüzdan'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '  ');
    // Biçimlendirici geçersiz girişi zaten engeller; denetim yine de çalışmalı.
    tester.widget<TextField>(find.byType(TextField).last).controller!.text = '1,2,3';
    await finish(tester);
    expect(find.text('Hesap adı girin'), findsOneWidget);
    expect(find.textContaining('Geçerli bir tutar girin'), findsOneWidget);
    expect(await balances(tester, env), isEmpty);
  });

  testApp('çift dokunuş tek hesap oluşturur', (tester, env) async {
    await pumpApp(tester, env, onboarded: false);
    await toAccountStep(tester);
    await tester.tap(find.text('Hesabı oluştur'));
    await tester.tap(find.text('Hesabı oluştur'));
    await settle(tester);
    expect(await balances(tester, env), hasLength(1));
  });

  testApp('geri tuşu ve düğmesi önceki adıma döner', (tester, env) async {
    await pumpApp(tester, env, onboarded: false);
    await toAccountStep(tester);
    expect(find.text('Adım 3 / 3'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Adım 2 / 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Önceki adım'));
    await tester.pumpAndSettle();
    expect(find.text('Adım 1 / 3'), findsOneWidget);
    expect(find.byTooltip('Önceki adım'), findsNothing);
  });

  testApp('dar ekranda %200 yazı ve klavyeyle taşmaz', (tester, env) async {
    await pumpApp(tester, env, onboarded: false, textScale: 2, size: const Size(360, 640));
    await toAccountStep(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 560);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
