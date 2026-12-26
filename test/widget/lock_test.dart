import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/security/biometrics.dart';
import 'package:para_dengem/core/security/lock_store.dart';
import 'package:para_dengem/features/lock/lock_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../support/lock_env.dart';

void main() {
  final content = find.text('Yedek ve CSV');
  final pinTitle = find.text("PIN'inizi girin");

  bool locked(LockEnv env) => env.container!.read(lockProvider).requireValue.locked;

  lockTest('kilit kapalıyken içerik doğrudan açılır, örtü çıkmaz', (env) async {
    await env.pump(location: Routes.backup);
    expect(content, findsOneWidget);
    env.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await env.tester.pump();
    expect(content, findsOneWidget);
    env.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(env.channel.singleWhere((c) => c.method == 'setHideInRecents').arguments, false);
  });

  lockTest('soğuk açılış: içerik hiç kurulmaz, PIN ile açılır', (env) async {
    await env.setPin('4829');
    await env.pump();
    expect(pinTitle, findsOneWidget);
    expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
    expect(env.channel.single.method, 'setHideInRecents');
    expect(env.channel.single.arguments, true);

    await env.type('1111');
    await env.waitFor(find.text('PIN yanlış. Kalan deneme: 4'));
    await env.type('48');
    await env.tap(find.bySemanticsLabel('Son haneyi sil'));
    await env.type('829');
    await env.waitFor(find.byType(NavigationBar));
    expect(pinTitle, findsNothing);
  });

  lockTest('ilk karede ve kayıt okunamazsa içerik görünmez; tekrar dene çalışır', (env) async {
    env.data.vault.secrets.write('app_lock', 'bozuk');
    await env.pump();
    expect(find.textContaining('Kilit bilgisi okunamadı'), findsOneWidget);
    expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
    await env.setPin('4829');
    await env.tapText('Tekrar dene');
    await env.waitFor(pinTitle);
  });

  lockTest('5 hatalı PIN: geri sayım, tuşlar kapalı, süre bitince açılır', (env) async {
    await env.setPin('4829');
    await env.pump();
    for (var i = 1; i <= 5; i++) {
      await env.type('0000');
      await env.waitFor(find.textContaining(i < 5 ? 'Kalan deneme: ${5 - i}' : 'Kalan süre: 0:30'));
    }
    await env.type('48');
    expect(find.bySemanticsLabel('Girilen hane: 0 / 4'), findsOneWidget);
    env.clock.advance(const Duration(seconds: 12));
    await env.tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Kalan süre: 0:18'), findsOneWidget);
    env.clock.advance(const Duration(seconds: 18));
    await env.tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Kalan süre'), findsNothing);
    await env.type('4829');
    await env.waitFor(find.byType(NavigationBar));
  });

  lockTest('biyometrik istem kendiliğinden açılır', (env) async {
    await env.setPin('4829', biometrics: true);
    env.biometrics
      ..enrolled = true
      ..result = BiometricResult.success;
    await env.pump();
    expect(env.biometrics.prompts, 1);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  lockTest('istemden vazgeçilince PIN kalır; istem döngüye girmez', (env) async {
    await env.setPin('4829', biometrics: true);
    env.biometrics
      ..enrolled = true
      ..during = () async => env.background();
    await env.pump();
    expect(env.biometrics.prompts, 1);
    env.foreground();
    await settle(env.tester);
    expect(env.biometrics.prompts, 1, reason: 'istemin kendisi arka plana attı');
    expect(pinTitle, findsOneWidget);

    env.biometrics.during = null;
    env.background();
    env.foreground();
    await settle(env.tester);
    expect(env.biometrics.prompts, 2, reason: 'gerçekten arka plandan dönüldü');

    env.biometrics.result = BiometricResult.success;
    await env.tap(find.bySemanticsLabel('Parmak izi veya yüz kullan'));
    await env.waitFor(find.byType(NavigationBar));
  });

  lockTest('biyometri kapatılmışsa ya da kayıt yoksa yalnızca PIN', (env) async {
    await env.setPin('4829', biometrics: true);
    await env.pump();
    expect(env.biometrics.prompts, 0);
    expect(find.bySemanticsLabel('Parmak izi veya yüz kullan'), findsNothing);
  });

  lockTest('örtü, arka planda kilitlenme, durumun korunması ve geri tuşu', (env) async {
    await env.setPin('4829');
    await env.pump();
    await env.type('4829');
    await env.waitFor(find.byType(NavigationBar));
    env.container!.read(routerProvider).push<void>(Routes.backup).ignore();
    await settle(env.tester);
    final state = env.tester.state(find.byType(Scrollable).last);

    env.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await env.tester.pump();
    expect(content, findsNothing);
    expect(find.text('Para Dengem'), findsOneWidget);
    env.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await env.tester.pump();
    expect(content, findsOneWidget);

    env.background();
    env.clock.advance(const Duration(seconds: 61));
    env.foreground();
    await settle(env.tester);
    expect(locked(env), isTrue);
    expect(content, findsNothing);
    expect(find.semantics.byLabel('Yedek ve CSV'), findsNothing);

    // Geri tuşu alttaki ekranı kapatmaz, uygulamadan çıkar.
    final platform = <String>[];
    env.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (c) async {
      platform.add(c.method);
      return null;
    });
    await env.tester.binding.handlePopRoute();
    await settle(env.tester);
    env.tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    expect(platform, contains('SystemNavigator.pop'));
    expect(pinTitle, findsOneWidget);
    expect(content, findsNothing);

    await env.type('4829');
    await env.waitFor(content);
    expect(env.tester.state(find.byType(Scrollable).last), same(state));
  });

  lockTest('kilitlenince alttaki alan odağı kaybeder', (env) async {
    await env.setPin('4829', timeout: LockTimeout.immediate);
    await env.pump();
    await env.type('4829');
    await env.waitFor(find.byType(NavigationBar));
    env.container!.read(routerProvider).push<void>(Routes.backup).ignore();
    await settle(env.tester);
    await env.tapText('Yedek al');
    await env.tester.pumpAndSettle();
    await env.tester.enterText(find.byType(TextField).first, 'gizliparola');
    expect(env.tester.testTextInput.isVisible, isTrue);
    env.background();
    env.foreground();
    await settle(env.tester);
    expect(pinTitle, findsOneWidget);
    expect(env.tester.testTextInput.isVisible, isFalse);
    await env.type('4829');
    await env.waitFor(find.byType(TextField));
    expect(find.widgetWithText(TextField, 'gizliparola'), findsOneWidget);
  });

  lockTest('PIN unutuldu yardımı Overlay olmadan açılır', (env) async {
    await env.setPin('4829');
    await env.pump(size: const Size(360, 640));
    await env.tapText("PIN'imi unuttum");
    await env.tester.pumpAndSettle();
    expect(find.textContaining('PIN sıfırlanamaz'), findsOneWidget);
  });

  lockTest('ayarlar: kilidi aç, PIN değiştir, süre, kapat', (env) async {
    await env.pump(location: Routes.security);
    expect(find.textContaining('unutursanız sıfırlanamaz'), findsOneWidget);
    expect(find.text("PIN'i değiştir"), findsNothing);

    await env.tapText('Kilidi kullan');
    await env.tester.pumpAndSettle();
    await env.type('123');
    expect(env.tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await env.type('4');
    await env.tapText('Devam et');
    await env.tester.pumpAndSettle();
    await env.type('1235');
    await env.tester.pumpAndSettle();
    expect(find.text("PIN'ler aynı değil. Baştan girin."), findsOneWidget);
    await env.type('1234');
    await env.tapText('Devam et');
    await env.tester.pumpAndSettle();
    await env.type('1234');
    await env.waitFor(find.text('Uygulama kilidi açıldı.'));
    expect(env.channel.last.arguments, true);
    expect(find.text('Parmak izi veya yüz ile aç'), findsNothing);

    await env.tapText('5 dakika');
    await settle(env.tester);
    expect((await env.real(env.store.read))!.timeout, LockTimeout.fiveMinutes);

    await env.tapText("PIN'i değiştir");
    await env.tester.pumpAndSettle();
    await env.type('9999');
    await env.waitFor(find.text('PIN yanlış. Kalan deneme: 4'));
    await env.type('1234');
    await env.waitFor(find.text('Yeni bir PIN seçin'));
    await env.type('567890');
    await env.tapText('Devam et');
    await env.tester.pumpAndSettle();
    await env.type('567890');
    await env.waitFor(find.text('PIN değiştirildi.'));

    await env.tapText('Kilidi kullan');
    await env.tester.pumpAndSettle();
    expect((await env.real(env.store.read)), isNotNull, reason: 'PIN sorulmadan kapanmaz');
    await env.type('567890');
    await env.waitFor(find.text('Uygulama kilidi kapatıldı.'));
    expect(await env.real(env.store.read), isNull);
    expect(env.channel.last.arguments, false);
  });

  lockTest('ayarlar: biyometri doğrulanınca açılır; ekran görüntüsü ayarı', (env) async {
    await env.setPin('4829');
    env.biometrics.enrolled = true;
    await env.pump();
    await env.type('4829');
    await env.waitFor(find.byType(NavigationBar));
    env.container!.read(routerProvider).push<void>(Routes.security).ignore();
    await settle(env.tester);

    await env.tapText('Parmak izi veya yüz ile aç');
    await settle(env.tester);
    expect((await env.real(env.store.read))!.biometrics, isFalse);
    env.biometrics.result = BiometricResult.success;
    await env.tapText('Parmak izi veya yüz ile aç');
    await settle(env.tester);
    expect((await env.real(env.store.read))!.biometrics, isTrue);

    await env.tapText('Ekran görüntüsünü engelle');
    await settle(env.tester);
    expect(
        env.tester
            .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'Ekran görüntüsünü engelle'))
            .value,
        isTrue);
  });
}
