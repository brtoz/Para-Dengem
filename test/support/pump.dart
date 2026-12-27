import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/app.dart';
import 'package:para_dengem/app/providers.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures.dart';

export 'fixtures.dart';

class FixedToday extends TodayNotifier {
  FixedToday(this.actual);

  /// Telefonun tarihi; uygulama bunu ancak [refresh] ile öğrenir.
  LocalDate actual;
  @override
  LocalDate build() => actual;
  @override
  void refresh() => state = actual;
}

class _FixedDatabase extends DatabaseController {
  _FixedDatabase(this._db);
  final AppDatabase _db;
  @override
  Future<AppDatabase> build() async => _db;
}

ProviderContainer? _container;

/// Gerçek (şifreli, dosyada) veritabanı kuran widget testi.
///
/// ```dart
/// testApp('gider ekler', (tester, env) async {
///   final bank = await tester.runAsync(() => env.bank());
///   await pumpApp(tester, env, location: Routes.txNew());
///   ...
/// });
/// ```
/// Depo çağrılarını testin içinde `tester.runAsync` ile sarın.
void testApp(
  String description,
  Future<void> Function(WidgetTester tester, TestEnv env) body, {
  String today = '2026-05-15',
}) =>
    testWidgets(description, (tester) async {
      final env = (await tester.runAsync(() => TestEnv.create(today: today)))!;
      try {
        await body(tester, env);
      } finally {
        // Önce arayüz, sonra akış abonelikleri, en son veritabanı kapanır. Drift
        // abonelik iptalinde zamanlayıcı kurar; pump onu tamamlar.
        await tester.pumpWidget(const SizedBox());
        _container?.dispose();
        _container = null;
        await tester.pump(const Duration(seconds: 6));
        await tester.runAsync(() => env.dispose().timeout(const Duration(seconds: 2), onTimeout: () => fail('Veritabanı kapanamadı: açık kalan bir akış var')));
      }
    });

/// Uygulamanın tamamını [location] ekranında açar. Karşılama tamamlanmış sayılır.
Future<ProviderContainer> pumpApp(
  WidgetTester tester,
  TestEnv env, {
  String location = Routes.dashboard,
  AppThemeMode theme = AppThemeMode.light,
  double textScale = 1,
  Size size = const Size(390, 844),
  bool onboarded = true,
  List<Override> overrides = const [],
}) async {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  // Yerel eklentiler testte yoktur.
  tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('para_dengem/window'), (_) async => null);

  await tester.runAsync(() async {
    if (onboarded) await env.settings.setOnboardingDone();
    await env.settings.setThemeMode(theme);
  });
  final container = ProviderContainer(overrides: [
    todayProvider.overrideWith(() => FixedToday(env.today)),
    databaseProvider.overrideWith(() => _FixedDatabase(env.db)),
    secretStoreProvider.overrideWithValue(env.vault.secrets),
    ...overrides,
  ]);
  _container = container;
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const ParaDengemApp()));
  await settle(tester);
  if (location != Routes.dashboard) {
    final router = container.read(routerProvider);
    if (const [Routes.transactions, Routes.budgets, Routes.more].contains(location)) {
      router.go(location);
    } else {
      router.push<void>(location).ignore();
    }
    await settle(tester);
  }
  return container;
}

/// Veritabanı akışlarının gerçek zamanda ilerlemesine izin vererek bekler.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// Açık, koyu ve %200 yazı ölçeğinde ekran görüntüsü karşılaştırması (§11/5).
/// Taşma (overflow) olursa test zaten düşer.
void goldens(String name, String Function(TestEnv env) location,
    {Future<void> Function(TestEnv env)? seed,
    String today = '2026-05-15',
    bool onboarded = true,
    List<Override> Function()? overrides}) {
  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    testApp('$name ($variant)', today: today, (tester, env) async {
      if (seed != null) await tester.runAsync(() => seed(env));
      await pumpApp(tester, env,
          location: location(env),
          theme: theme,
          textScale: scale,
          onboarded: onboarded,
          overrides: overrides?.call() ?? const []);
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/${name}_$variant.png'));
    });
  }
}
