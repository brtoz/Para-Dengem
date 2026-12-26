import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/providers.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/backup/backup_service.dart';
import 'package:para_dengem/data/backup/sealed_box.dart';
import 'package:para_dengem/data/db/database.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:material_ui/material_ui.dart';

import '../support/lock_env.dart';

void main() {
  Future<void> fill(LockEnv env) => env.real(() async {
        final bank = await env.data.bank(opening: 1000000);
        final card = await env.data.card();
        await env.data.expense(bank, 125050, '2026-05-01', note: 'Pazar');
        await env.data.expense(card, 120000, '2026-05-02', installments: 12);
      });

  /// Başka bir telefonda alınmış yedek.
  Future<(Uint8List, String)> otherPhone(LockEnv env) => env.real(() async {
        final other = await TestEnv.create();
        await other.settings.setOnboardingDone();
        await other.bank(name: 'Eski telefon', opening: 555500);
        final hash = await contentHash(other.db);
        final data = await BackupService(
                vault: other.vault, tempDirectory: other.dir, cost: fastKdf)
            .create(other.db, 'parola123');
        await other.dispose();
        return (data, hash);
      });

  /// Geri yükleme yalnızca yedek tarihini değiştirir; gerisi birebir aynı olmalı.
  Future<String> restoredHash(LockEnv env) async {
    await env.waitUntil(() => env.container!.read(settingsProvider).value?.lastBackupAt != null);
    return env.real(() async {
      await env.db.customStatement("DELETE FROM settings WHERE key = 'last_backup_at'");
      return contentHash(env.db);
    });
  }

  Future<List<String>> accounts(LockEnv env) => env.real(() async =>
      [for (final a in await env.db.select(env.db.accounts).get()) a.name]);

  Future<void> enterPassword(LockEnv env, String p) async {
    await env.tester.enterText(find.byType(TextField).first, p);
    await env.tapText('Devam et');
  }

  void expectNoTempFiles(LockEnv env) => expect(
      env.data.dir.listSync().map((f) => f.path).where((p) => p.contains('yedek-')), isEmpty);

  lockTest('yedek al: parola denetimi, kaydetme ve son yedek tarihi', (env) async {
    await fill(env);
    await env.pump(location: Routes.backup);
    expect(find.text('Henüz yedek alınmadı'), findsOneWidget);
    await env.tap(find.widgetWithText(FilledButton, 'Yedek al'));
    await env.tester.pumpAndSettle();
    expect(find.textContaining('Parola kaybolursa yedek açılamaz'), findsOneWidget);

    final fields = find.byType(TextField);
    await env.tester.enterText(fields.first, 'kisa');
    await env.tapText('Yedeği hazırla');
    await env.tester.pumpAndSettle();
    expect(find.text('En az 8 karakter'), findsOneWidget);
    await env.tester.enterText(fields.first, 'parola123');
    await env.tester.enterText(fields.last, 'parola124');
    await env.tapText('Yedeği hazırla');
    await env.tester.pumpAndSettle();
    expect(find.text('Parolalar aynı değil'), findsOneWidget);
    expect(env.files.saved, isEmpty);

    await env.tester.enterText(fields.last, 'parola123');
    await env.tapText('Yedeği hazırla');
    expect(find.text('Yedek hazırlanıyor…'), findsOneWidget);
    await env.waitFor(find.text('Yedek kaydedildi.'));
    expect(find.textContaining('Son yedek: '), findsOneWidget);
    final data = env.files.saved['para-dengem-2026-05-15.yedek']!;
    await env.real(() async =>
        (await env.service.verify(data, 'parola123')).discard());
    expectNoTempFiles(env);
  });

  lockTest('kaydetmekten vazgeçmek hata değildir; yazılamazsa tarih değişmez', (env) async {
    await env.pump(location: Routes.backup);
    Future<void> backup() async {
      await env.tap(find.widgetWithText(FilledButton, 'Yedek al'));
      await env.tester.pumpAndSettle();
      await env.tester.enterText(find.byType(TextField).first, 'parola123');
      await env.tester.enterText(find.byType(TextField).last, 'parola123');
      await env.tapText('Yedeği hazırla');
    }

    env.files.cancelSave = true;
    await backup();
    await env.waitFor(find.text('Yedek kaydedilmedi.'));
    env.files.fail = true;
    await backup();
    await env.waitFor(find.textContaining('Dosya kaydedilemedi'));
    expect(find.text('Henüz yedek alınmadı'), findsOneWidget);
  });

  lockTest('geri yükle: yanlış parola, sonra doğru parola ve onay', (env) async {
    await fill(env);
    final (data, hash) = await otherPhone(env);
    await env.pump(location: Routes.backup);
    env.files.toPick = data;
    await env.tapText('Yedek dosyası seç');
    await env.tester.pumpAndSettle();
    await enterPassword(env, '');
    await env.tester.pumpAndSettle();
    expect(find.text('Parolayı girin'), findsOneWidget);
    await enterPassword(env, 'yanlisparola');
    await env.waitFor(find.textContaining('Parola yanlış ya da dosya bozuk'));
    expect(await accounts(env), contains('Banka'));
    await enterPassword(env, 'parola123');
    await env.waitFor(find.text('Veriler değiştirilsin mi?'));
    expect(await accounts(env), contains('Banka'), reason: 'onaydan önce dokunulmaz');
    await env.tap(find.widgetWithText(FilledButton, 'Geri yükle'));
    await env.waitFor(find.text('Yedek geri yüklendi.'));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(await restoredHash(env), hash);
    expectNoTempFiles(env);
  });

  lockTest('geri yükle: onaydan vazgeçilince veri değişmez, geçici dosya kalmaz', (env) async {
    await fill(env);
    final (data, _) = await otherPhone(env);
    await env.pump(location: Routes.backup);
    env.files.toPick = data;
    await env.tapText('Yedek dosyası seç');
    await env.tester.pumpAndSettle();
    await enterPassword(env, 'parola123');
    await env.waitFor(find.text('Veriler değiştirilsin mi?'));
    await env.tapText('Vazgeç');
    await env.tester.pumpAndSettle();
    expect(await accounts(env), contains('Banka'));
    expectNoTempFiles(env);
  });

  lockTest('geri yükle: vazgeçme, yabancı dosya, okuma hatası, yeni sürüm', (env) async {
    await env.pump(location: Routes.backup);
    await env.tapText('Yedek dosyası seç');
    await env.tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);

    env.files.toPick = utf8.encode('merhaba, bu bir yedek değil');
    await env.tapText('Yedek dosyası seç');
    await env.waitFor(find.text('Bu dosya bir Para Dengem yedeği değil.'));

    env.files.fail = true;
    await env.tapText('Yedek dosyası seç');
    await env.waitFor(find.text('Dosya okunamadı. Yeniden deneyin.'));

    env.files
      ..fail = false
      ..toPick = await env.real(() => SealedBox.seal(Uint8List(100), 'parola123',
          schemaVersion: AppDatabase.currentSchemaVersion + 1, cost: fastKdf));
    await env.tapText('Yedek dosyası seç');
    await env.tester.pumpAndSettle();
    await enterPassword(env, 'parola123');
    await env.waitFor(find.textContaining('daha yeni bir Para Dengem sürümüyle'));
  });

  lockTest('CSV: planlananlar dahil; boşken ileti', (env) async {
    await env.pump(location: Routes.backup);
    expect(find.textContaining('şifreli değildir'), findsOneWidget);
    await env.tapText('CSV olarak kaydet');
    await env.waitFor(find.text('Dışa aktarılacak işlem yok.'));
    expect(env.files.saved, isEmpty);

    // Arada `settle`: Özet'in akışları sahte zamanda ilerler; aynı `runAsync` içindeki
    // ikinci yazma onların bıraktığı kilidi beklerdi.
    final card = await env.real(() => env.container!.read(accountRepoProvider).create(
        name: 'Kart',
        type: AccountType.creditCard,
        openingBalance: 0,
        color: 'violet',
        icon: 'card',
        card: const CardDraft(statementDay: 10)));
    await settle(env.tester);
    await env.real(() => env.container!.read(transactionRepoProvider).add(TxDraft(
          kind: TxKind.expense,
          amount: 120000,
          accountId: card,
          categoryId: grocery,
          date: d('2026-05-02'),
          installments: 12)));
    await settle(env.tester);
    await env.tapText('CSV olarak kaydet');
    await env.waitFor(find.text('CSV dosyası kaydedildi.'));
    final csv = utf8.decode(env.files.saved['para-dengem-2026-05-15.csv']!);
    expect(const LineSplitter().convert(csv), hasLength(13));
    expect(csv, contains('Planlandı'));
  });

  group('kurtarma', () {
    void loseKey(LockEnv env) =>
        env.beforeOpen = () => env.data.vault.secrets.delete('db_key');

    lockTest('anahtar yoksa nedeni yazar; yedekten geri yüklenir', (env) async {
      await fill(env);
      final (data, hash) = await otherPhone(env);
      loseKey(env);
      await env.pump();
      expect(find.text('Veriler açılamadı'), findsOneWidget);
      expect(find.textContaining('anahtar bu telefonda bulunamadı'), findsOneWidget);
      env.files.toPick = data;
      await env.tapText('Yedekten geri yükle');
      await env.tester.pumpAndSettle();
      await enterPassword(env, 'parola123');
      await env.waitFor(find.text('Veriler değiştirilsin mi?'));
      await env.tap(find.widgetWithText(FilledButton, 'Geri yükle'));
      await env.waitFor(find.text('Yedek geri yüklendi.'));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(await restoredHash(env), hash);
    });

    lockTest('tekrar dene: sorun sürerse söyler, düzelirse açılır', (env) async {
      final key = await env.real(env.data.vault.readKey);
      loseKey(env);
      await env.pump();
      await env.tapText('Tekrar dene');
      await env.waitFor(find.text('Veriler yine açılamadı.'));
      await env.real(() => env.data.vault.secrets.write('db_key', key!));
      await env.tapText('Tekrar dene');
      await env.waitFor(find.byType(NavigationBar));
    });

    lockTest('sıfırdan başla güçlü onay ister; geri tuşu iletişim kutusunu kapatır',
        (env) async {
      await fill(env);
      env.beforeOpen = () => env.data.vault.secrets.write('db_key', '0' * 64);
      await env.pump();
      expect(find.textContaining('bozulmuş olabilir'), findsOneWidget);
      await env.tapText('Sıfırdan başla');
      await env.tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Verileri sil');
      expect(env.tester.widget<FilledButton>(button).onPressed, isNull);
      await env.tester.binding.handlePopRoute();
      await env.tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(env.data.vault.file.existsSync(), isTrue);

      await env.tapText('Sıfırdan başla');
      await env.tester.pumpAndSettle();
      await env.tap(find.byType(Checkbox));
      await env.tap(button);
      await env.waitUntil(() => env.container!.read(databaseProvider).hasValue);
      expect(await accounts(env), isEmpty);
    });
  });
}
