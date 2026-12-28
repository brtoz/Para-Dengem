import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/providers.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/notifications/notification_plan.dart';
import 'package:para_dengem/core/notifications/notification_service.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:para_dengem/data/vault/vault.dart';
import 'package:para_dengem/features/accounts/accounts_screen.dart';
import 'package:para_dengem/features/budgets/budgets_screen.dart';
import 'package:para_dengem/features/categories/categories_screen.dart';
import 'package:para_dengem/features/credit_cards/card_detail_screen.dart';
import 'package:para_dengem/features/lock/lock_controller.dart';
import 'package:para_dengem/features/onboarding/onboarding_screen.dart';
import 'package:para_dengem/features/recurring/recurring_screen.dart';
import 'package:para_dengem/features/reports/reports_screen.dart';
import 'package:para_dengem/features/settings/backup_screen.dart';
import 'package:para_dengem/features/settings/privacy_screen.dart';
import 'package:para_dengem/features/settings/publisher.dart';
import 'package:para_dengem/features/settings/reminders_screen.dart';
import 'package:para_dengem/features/settings/security_screen.dart';
import 'package:para_dengem/features/settings/settings_screen.dart';
import 'package:para_dengem/features/transactions/add_edit/transaction_form_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../support/fake_notifications.dart';
import '../support/pump.dart';

class _FailingVault extends Vault {
  _FailingVault(Vault v) : super(directory: v.directory, secrets: v.secrets, background: false);
  @override
  Future<void> destroy() => throw const FileSystemException('silinemedi');
}

void main() {
  late FakeNotifications fake;
  setUp(() {
    fake = FakeNotifications();
    PackageInfo.setMockInitialValues(
        appName: 'Para Dengem', packageName: 'k', version: '1.2.0', buildNumber: '34', buildSignature: '');
  });

  Future<ProviderContainer> open(WidgetTester tester, TestEnv env, String location,
          {double textScale = 1, Size size = const Size(390, 844), bool onboarded = true}) =>
      pumpApp(tester, env,
          location: location,
          textScale: textScale,
          size: size,
          onboarded: onboarded,
          overrides: [notificationServiceProvider.overrideWithValue(fake)]);

  Future<AppSettings> settings(WidgetTester tester, TestEnv env) async =>
      (await tester.runAsync(env.settings.get))!;

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await settle(tester);
  }

  /// Eşitleme gecikmesini geçer.
  Future<void> sync(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
  }

  testApp('Daha fazla ve Ayarlar satırları doğru ekranı açar', (tester, env) async {
    await open(tester, env, Routes.dashboard);
    await tap(tester, find.text('Daha fazla'));
    for (final (text, type) in [
      ('Hesaplar', AccountsScreen),
      ('Raporlar', ReportsScreen),
      ('Kategoriler', CategoriesScreen),
      ('Tekrarlayanlar', RecurringScreen),
      ('Yedek ve dışa aktarma', BackupScreen),
      ('Ayarlar', SettingsScreen),
    ]) {
      await tap(tester, find.widgetWithText(ListTile, text));
      expect(find.byType(type), findsOneWidget, reason: text);
      if (type == SettingsScreen) break;
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(tester);
    }
    for (final (text, type) in [
      ('Hatırlatmalar', RemindersScreen),
      ('Uygulama kilidi', SecurityScreen),
      ('Yedek ve dışa aktarma', BackupScreen),
      ('Gizlilik ve KVKK', PrivacyScreen),
    ]) {
      await tap(tester, find.widgetWithText(ListTile, text).last);
      expect(find.byType(type), findsOneWidget, reason: text);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(tester);
    }
    expect(find.text('1.2.0 (34)'), findsOneWidget);
    expect(find.text('Türk lirası (₺)'), findsOneWidget);
    expect(find.text('Pazartesi'), findsOneWidget);
  });

  testApp('son yedek tarihi', (tester, env) async {
    await open(tester, env, Routes.more);
    expect(find.text('Henüz yedek alınmadı'), findsOneWidget);
    await tester.runAsync(() => env.settings.setLastBackupAt(DateTime(2026, 5, 3, 12)));
    await settle(tester);
    expect(find.text('Son yedek: 03.05.2026'), findsOneWidget);
  });

  testApp('tema seçimi hemen uygulanır', (tester, env) async {
    await open(tester, env, Routes.settings);
    await tap(tester, find.text('Tema'));
    await tap(tester, find.text('Koyu'));
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);
    expect((await settings(tester, env)).themeMode, AppThemeMode.dark);
  });

  testApp('hatırlatmalar kapalı gelir; açılınca izin istenir ve bildirim kurulur',
      (tester, env) async {
    fake.allowed = false;
    await open(tester, env, Routes.reminders);
    expect(tester.widgetList<Switch>(find.byType(Switch)).map((s) => s.value),
        [false, false, false]);
    expect(find.text('Bildirim izni kapalı'), findsNothing);
    expect(fake.requests, 0);
    await sync(tester);
    expect(fake.plan, isEmpty);

    await tap(tester, find.text('Günlük kayıt hatırlatması'));
    expect(fake.requests, 1);
    expect((await settings(tester, env)).dailyReminder, isTrue);
    expect(find.text('21:00'), findsOneWidget);
    await sync(tester);
    expect(fake.plan!.single.channel, NotificationChannel.daily);

    await tap(tester, find.text('Kart son ödeme günü'));
    expect(fake.requests, 1);
    await tap(tester, find.text('Ne zaman hatırlatılsın?'));
    await tap(tester, find.text('5 gün önce'));
    expect((await settings(tester, env)).cardReminderDays, 5);

    await tap(tester, find.text('Saat'));
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tap(tester, find.text('Tamam').evaluate().isEmpty ? find.text('TAMAM') : find.text('Tamam'));

    await tap(tester, find.text('Günlük kayıt hatırlatması'));
    await sync(tester);
    expect(fake.plan, isEmpty);
  });

  testApp('izin reddedilirse anahtar kapalı kalır ve açıklama çıkar (US-14)', (tester, env) async {
    fake
      ..allowed = false
      ..grants = false;
    await open(tester, env, Routes.reminders);
    await tap(tester, find.text('Kart son ödeme günü'));
    expect((await settings(tester, env)).cardReminder, isFalse);
    expect(find.text('Bildirim izni kapalı'), findsOneWidget);
    await tap(tester, find.text('Telefon ayarlarını aç'));
    expect(fake.settingsOpened, 1);

    // Ayarlardan izin verip dönünce uyarı kalkar.
    fake.allowed = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('Bildirim izni kapalı'), findsNothing);
  });

  testApp('izin sonradan kaldırıldıysa uyarır', (tester, env) async {
    fake.allowed = false;
    await tester.runAsync(() => env.settings.setBudgetAlerts(true));
    await open(tester, env, Routes.reminders);
    expect(find.text('Bildirim izni kapalı'), findsOneWidget);
  });

  testApp('bütçe eşiği bir kez bildirilir; uyarı kapalıyken ya da izin yokken harcanmaz (US-06)',
      (tester, env) async {
    final bank = (await tester.runAsync(() async {
      final id = await env.bank();
      await env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 500000);
      await env.expense(id, 400000, '2026-05-10');
      return id;
    }))!;
    await open(tester, env, Routes.dashboard);
    expect(fake.shown, isEmpty);

    fake.allowed = false;
    await tester.runAsync(() => env.settings.setBudgetAlerts(true));
    await settle(tester);
    expect(fake.shown, isEmpty);

    fake.allowed = true;
    await tester.runAsync(() => env.expense(bank, 100, '2026-05-11'));
    await settle(tester);
    expect(fake.shown.single.title, "Market: aylık limitin %80'i kullanıldı");
    await tester.runAsync(() => env.expense(bank, 100, '2026-05-11'));
    await settle(tester);
    expect(fake.shown, hasLength(1));
    await tester.runAsync(() => env.expense(bank, 200000, '2026-05-11'));
    await settle(tester);
    expect(fake.shown.last.title, 'Market: aylık limit doldu');
    expect(fake.shown, hasLength(2));
  });

  testApp('gün dönünce ileri tarihli işlem gerçekleşir', (tester, env) async {
    final id = (await tester.runAsync(() async {
      final bank = await env.bank(opening: 10000);
      await env.expense(bank, 1000, '2026-05-16');
      return bank;
    }))!;
    final app = await open(tester, env, Routes.dashboard);
    expect(await tester.runAsync(() => env.balance(id)), 10000);
    env.today = d('2026-05-16');
    app.read(todayProvider.notifier).state = env.today;
    // Bakım arka planda çalışır; bitmesi bir settle'dan uzun sürebilir.
    for (var i = 0; i < 20 && await tester.runAsync(() => env.balance(id)) != 9000; i++) {
      await settle(tester);
    }
    expect(await tester.runAsync(() => env.balance(id)), 9000);
  });

  testApp('ekran güvenliği ayarı pencereye uygulanır', (tester, env) async {
    await open(tester, env, Routes.dashboard);
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('para_dengem/window'), (c) async {
      if (c.method == 'setSecure') calls.add(c.arguments);
      return null;
    });
    await tester.runAsync(() => env.settings.setSecureScreen(true));
    await settle(tester);
    await tester.runAsync(() => env.settings.setSecureScreen(false));
    await settle(tester);
    expect(calls, [true, false]);
  });

  testApp('kapalı uygulamayı açan kart bildirimi karta götürür', (tester, env) async {
    final card = (await tester.runAsync(env.card))!;
    fake.launch = NotificationTarget(NotificationChannel.card, card);
    await open(tester, env, Routes.dashboard);
    expect(tester.widget<CardDetailScreen>(find.byType(CardDetailScreen)).accountId, card);

    // Uygulama açıkken: günlük hatırlatma formu bir kez açılır, bütçe sekmesi gelir.
    fake.onOpen!(const NotificationTarget(NotificationChannel.daily));
    await settle(tester);
    fake.onOpen!(const NotificationTarget(NotificationChannel.daily));
    await settle(tester);
    expect(find.byType(TransactionFormScreen, skipOffstage: false), findsOneWidget);
    fake.onOpen!(const NotificationTarget(NotificationChannel.budget));
    await settle(tester);
    expect(find.byType(BudgetsScreen), findsOneWidget);
  });

  testApp('dünden beri arka planda duran uygulamada bildirim formu bugünle açar', (tester, env) async {
    await tester.runAsync(env.bank);
    final app = await open(tester, env, Routes.dashboard);
    final today = app.read(todayProvider.notifier) as FixedToday..actual = env.today.addDays(1);
    // Android dokunuşu, uygulama öne gelmeden önce iletir.
    fake.onOpen!(const NotificationTarget(NotificationChannel.daily));
    await settle(tester);
    today.refresh();
    await settle(tester);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Bugün')).selected, isTrue);
  });

  testApp('bütçe bildirimi yarım kalmış formu kapatmaz', (tester, env) async {
    await tester.runAsync(env.bank);
    await open(tester, env, Routes.txNew());
    await tester.enterText(find.widgetWithText(TextField, 'Tutar'), '55');
    await tester.pump();
    fake.onOpen!(const NotificationTarget(NotificationChannel.budget));
    await settle(tester);
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    expect(find.text('55'), findsOneWidget);
  });

  testApp('karşılama bitmeden bildirim ekran açmaz', (tester, env) async {
    fake.launch = const NotificationTarget(NotificationChannel.daily);
    await open(tester, env, Routes.dashboard, onboarded: false);
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  group('tüm verileri sil', () {
    late AppDatabase old;

    Future<ProviderContainer> start(WidgetTester tester, TestEnv env,
        {bool fails = false, double textScale = 1, Size size = const Size(390, 844)}) async {
      old = env.db;
      await tester.runAsync(env.bank);
      final app = await pumpApp(tester, env,
          location: Routes.settings,
          textScale: textScale,
          size: size,
          overrides: [
            notificationServiceProvider.overrideWithValue(fake),
            vaultProvider.overrideWith((_) => fails ? _FailingVault(env.vault) : env.vault),
          ]);
      await tester.scrollUntilVisible(find.text('Tüm verileri sil'), 200);
      await tap(tester, find.text('Tüm verileri sil'));
      return app;
    }

    final button = find.widgetWithText(FilledButton, 'Kalıcı olarak sil');

    /// Silmeyi onaylar; yeniden açılan veritabanını kapanması için [env]'e bırakır.
    Future<void> wipe(WidgetTester tester, TestEnv env, ProviderContainer app) async {
      await tester.tap(button);
      for (var i = 0; i < 100 && identical(app.read(databaseProvider).value, old); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      env.db = app.read(databaseProvider).requireValue;
      addTearDown(old.close);
      expect(env.db, isNot(same(old)));
    }

    testApp('SİL yazılmadan silinmez; silinince boş uygulama karşılamayla açılır',
        (tester, env) async {
      final app = await start(tester, env);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'si');
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      for (final ok in ['sil', 'SIL', 'SİL ']) {
        await tester.enterText(find.byType(TextField), ok);
        await tester.pump();
        expect(tester.widget<FilledButton>(button).onPressed, isNotNull, reason: ok);
      }
      await tester.runAsync(() => app.read(lockProvider.notifier).setPin('4829'));
      await wipe(tester, env, app);
      await settle(tester);
      expect(app.read(lockProvider).requireValue.enabled, isFalse);
      expect(await env.vault.secrets.read('app_lock'), isNull, reason: 'eski PIN kalmamalı');
      expect(fake.cancelled, 1);
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(await tester.runAsync(() => env.db.select(env.db.accounts).get()), isEmpty);
    });

    testApp('vazgeçilirse dokunulmaz; dar ekranda %200 yazıyla taşmaz', (tester, env) async {
      final app = await start(tester, env, textScale: 2, size: const Size(360, 640));
      await tap(tester, find.text('Vazgeç'));
      expect(fake.cancelled, 0);
      expect(app.read(databaseProvider).value, same(old));
    });

    testApp('silme başarısız olursa söyler, veriler durur', (tester, env) async {
      final app = await start(tester, env, fails: true);
      await tester.enterText(find.byType(TextField), 'sil');
      await tester.pump();
      await wipe(tester, env, app);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Veriler silinemedi. Lütfen yeniden deneyin.'), findsOneWidget);
      expect(await tester.runAsync(() => env.db.select(env.db.accounts).get()), hasLength(1));
    });
  });

  testApp('gizlilik metni zorunlu bölümleri içerir', (tester, env) async {
    await open(tester, env, Routes.privacy);
    for (final t in [
      'Gizlilik politikası', 'KVKK aydınlatma metni', 'Haklarınız (KVKK m.11)', Publisher.name,
      'İletişim: ${Publisher.email}',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Yer tutucuyla yayımlanmasın.
    expect(find.textContaining('['), findsNothing);
    expect(find.textContaining('CSV dosyası ise şifresizdir'), findsOneWidget);
  });

  for (final route in [Routes.more, Routes.settings, Routes.reminders, Routes.privacy]) {
    testApp('360x640, %200: $route taşmaz', (tester, env) async {
      fake.allowed = false;
      await tester.runAsync(() async {
        await env.settings.setDailyReminder(true);
        await env.settings.setCardReminder(true);
      });
      await open(tester, env, route, textScale: 2, size: const Size(360, 640));
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -6000));
      await settle(tester);
    });
  }

  testApp('360x640, %200: seçim listesi taşmaz', (tester, env) async {
    await tester.runAsync(() => env.settings.setCardReminder(true));
    await open(tester, env, Routes.reminders, textScale: 2, size: const Size(360, 640));
    await tester.scrollUntilVisible(find.text('Ne zaman hatırlatılsın?'), 200);
    await tap(tester, find.text('Ne zaman hatırlatılsın?'));
    await tap(tester, find.text('7 gün önce'));
    expect((await settings(tester, env)).cardReminderDays, 7);
  });
}
