import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/app.dart';
import 'package:para_dengem/app/providers.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/core/security/biometrics.dart';
import 'package:para_dengem/core/security/lock_store.dart';
import 'package:para_dengem/data/backup/backup_service.dart';
import 'package:para_dengem/data/backup/sealed_box.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:para_dengem/features/lock/lock_controller.dart';
import 'package:para_dengem/features/recovery/file_gateway.dart';
import 'package:para_dengem/data/vault/vault.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures.dart';
import 'pump.dart' show settle;

export 'fixtures.dart';
export 'pump.dart' show settle;

const fastPin = PinCost(memoryKib: 64, iterations: 1);
const fastKdf = KdfCost(memoryKib: 64, iterations: 1);

class FakeClock extends LockClock {
  DateTime wall = DateTime(2026, 5, 15, 12);
  Duration up = Duration.zero;
  @override
  DateTime now() => wall;
  @override
  Duration uptime() => up;

  void advance(Duration d) {
    wall = wall.add(d);
    up += d;
  }
}

class FakeBiometrics implements Biometrics {
  bool enrolled = false;
  BiometricResult result = BiometricResult.cancelled;
  int prompts = 0;

  /// İstem açıkken olanlar (ör. uygulamanın arka plana düşmesi).
  Future<void> Function()? during;

  @override
  Future<bool> available() async => enrolled;
  @override
  Future<BiometricResult> authenticate(
      {required String title, required String reason, required String cancel}) async {
    prompts++;
    await during?.call();
    return result;
  }
}

class FakeFiles implements FileGateway {
  final Map<String, Uint8List> saved = {};
  Uint8List? toPick;
  bool cancelSave = false;
  bool fail = false;

  @override
  Future<bool> save(
      {required String name, required Uint8List bytes, required String mimeType}) async {
    if (fail) throw const FormatException('disk dolu');
    if (cancelSave) return false;
    saved[name] = bytes;
    return true;
  }

  @override
  Future<Uint8List?> pick() async {
    if (fail) throw const FormatException('okunamadı');
    return toPick;
  }
}

class _Today extends TodayNotifier {
  _Today(this._day);
  final LocalDate _day;
  @override
  LocalDate build() => _day;
}

/// Gerçek [DatabaseController], [Vault] ve kilit deposuyla çalışan uygulama.
class LockEnv {
  LockEnv(this.tester, this.data);
  final WidgetTester tester;
  final TestEnv data;
  final clock = FakeClock();
  final biometrics = FakeBiometrics();
  final files = FakeFiles();
  final channel = <MethodCall>[];
  ProviderContainer? container;

  /// Uygulama açılmadan hemen önce (veritabanı kapalıyken) çalışır.
  void Function()? beforeOpen;

  LockStore get store => LockStore(data.vault.secrets, cost: fastPin);
  AppDatabase get db => container!.read(dbProvider);
  BackupService get service =>
      BackupService(vault: data.vault, tempDirectory: data.dir, cost: fastKdf);

  Future<T> real<T>(Future<T> Function() f) async => (await tester.runAsync(f)) as T;

  Future<void> setPin(String pin,
          {bool biometrics = false, LockTimeout timeout = LockTimeout.oneMinute}) =>
      real(() async => store.write(
          (await store.create(pin)).copyWith(biometrics: biometrics, timeout: timeout)));

  Future<void> pump({
    String? location,
    AppThemeMode theme = AppThemeMode.light,
    double textScale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    tester.platformDispatcher
      ..textScaleFactorTestValue = textScale
      ..platformBrightnessTestValue =
          theme == AppThemeMode.dark ? Brightness.dark : Brightness.light;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('para_dengem/window'), (c) async {
      channel.add(c);
      return null;
    });
    await real(() async {
      await data.settings.setOnboardingDone();
      await data.settings.setThemeMode(theme);
      await data.db.close();
      beforeOpen?.call();
    });
    container = ProviderContainer(overrides: [
      todayProvider.overrideWith(() => _Today(data.today)),
      secretStoreProvider.overrideWithValue(data.vault.secrets),
      vaultProvider.overrideWith((_) => data.vault),
      backupServiceProvider.overrideWith((_) => service),
      lockStoreProvider.overrideWithValue(store),
      lockClockProvider.overrideWithValue(clock),
      biometricsProvider.overrideWithValue(biometrics),
      fileGatewayProvider.overrideWithValue(files),
    ]);
    await tester.pumpWidget(
        UncontrolledProviderScope(container: container!, child: const ParaDengemApp()));
    await settle(tester);
    if (location != null) {
      container!.read(routerProvider).push<void>(location).ignore();
      await settle(tester);
    }
  }

  /// İzolat işleri gerçek zamanda ilerler; [finder] görünene kadar bekler.
  Future<void> waitFor(Finder finder) async {
    for (var i = 0; i < 300; i++) {
      if (finder.evaluate().isNotEmpty) return settle(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    fail('Görünmedi: $finder');
  }

  Future<void> waitUntil(bool Function() done) async {
    for (var i = 0; i < 300 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
    await settle(tester);
  }

  Future<void> tap(Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pump();
  }

  Future<void> tapText(String text) => tap(find.text(text).last);

  Future<void> type(String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(find.bySemanticsLabel(d));
      await tester.pump();
    }
  }

  void background() {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  void foreground() {
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  Future<void> _close() async {
    await tester.pumpWidget(const SizedBox());
    final db = container?.read(databaseProvider).value;
    container?.dispose();
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(() async {
      await db?.close();
      if (container == null) await data.db.close();
      data.dir.deleteSync(recursive: true);
    });
  }
}

void lockTest(String description, Future<void> Function(LockEnv env) body) =>
    testWidgets(description, (tester) async {
      final env = LockEnv(tester, (await tester.runAsync(TestEnv.create))!);
      try {
        await body(env);
      } finally {
        await env._close();
      }
    });

/// Açık, koyu ve %200 yazı ölçeğinde görüntüler. [open] uygulamayı ilgili duruma getirir.
void lockGoldens(
        String name,
        Future<void> Function(
                LockEnv env, Future<void> Function({String? location, Size? size}) pump)
            open) {
  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    lockTest('$name ($variant)', (env) async {
      await open(
          env,
          ({location, size}) => env.pump(
              location: location,
              theme: theme,
              textScale: scale,
              size: size ?? const Size(390, 844)));
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/${name}_$variant.png'));
    });
  }
}
