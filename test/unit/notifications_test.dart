import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/core/notifications/notification_plan.dart';
import 'package:para_dengem/core/notifications/notification_service.dart';
import 'package:para_dengem/data/repositories/account_repo.dart';
import 'package:para_dengem/data/repositories/models.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:para_dengem/l10n/app_localizations.dart';
import 'package:para_dengem/l10n/app_localizations_tr.dart';

import '../support/fixtures.dart';

final L10n l10n = L10nTr();

List<PlannedNotification> plan(DateTime now, AppSettings s, [List<CardSummary> cards = const []]) =>
    planNotifications(now: now, settings: s, cards: cards, l10n: l10n);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('günlük hatırlatma', () {
    const s = AppSettings(dailyReminder: true, dailyReminderMinute: 21 * 60 + 15);
    test('saat geçmediyse bugün, geçtiyse ya da tam o ansa yarın', () {
      final p = plan(DateTime(2026, 5, 31, 9), s).single;
      expect((p.at, p.repeatsDaily, p.payload), (DateTime(2026, 5, 31, 21, 15), true, 'daily'));
      expect(plan(DateTime(2026, 5, 31, 21, 15), s).single.at, DateTime(2026, 6, 1, 21, 15));
      expect(plan(DateTime(2026, 5, 31, 23), s).single.at, DateTime(2026, 6, 1, 21, 15));
    });
    test('kapalıysa kurulmaz', () => expect(plan(DateTime(2026), const AppSettings()), isEmpty));
  });

  group('kart hatırlatması (US-14)', () {
    late TestEnv env;
    late String card;
    const s = AppSettings(cardReminder: true);
    // Kesim 10 Haziran, son ödeme 20 Haziran.
    setUp(() async {
      env = await TestEnv.create(today: '2026-06-12');
      card = await env.card(name: 'Bonus');
    });
    tearDown(() => env.dispose());
    Future<List<CardSummary>> cards() => env.accounts.watchCards().first;

    test('son ödeme 20 Haziran → 17 Haziran 10:00; tutar yazmaz', () async {
      await env.expense(card, 123456, '2026-06-05');
      final p = plan(DateTime(2026, 6, 12, 14), s, await cards()).single;
      expect(p.at, DateTime(2026, 6, 17, 10));
      expect(p.title, 'Bonus: son ödeme yaklaşıyor');
      expect(p.body, 'Son ödeme tarihi: 20 Haziran');
      expect(p.payload, 'card:$card');
      expect('${p.title}${p.body}', isNot(contains('1.234')));
      expect(NotificationTarget.parse(p.payload)!.cardId, card);
      expect(plan(DateTime(2026, 6, 12), const AppSettings(cardReminder: true, cardReminderDays: 7),
              await cards()).single.at, DateTime(2026, 6, 13, 10));
    });

    test('an geçtiyse son gün sabahına kurulur, o da geçtiyse kurulmaz', () async {
      await env.expense(card, 1000, '2026-06-05');
      final c = await cards();
      for (final now in [DateTime(2026, 6, 17, 10), DateTime(2026, 6, 19, 23), DateTime(2026, 6, 20, 9, 59)]) {
        final p = plan(now, s, c).single;
        expect((p.at, p.title), (DateTime(2026, 6, 20, 10), 'Bonus: bugün son ödeme günü'));
      }
      expect(plan(DateTime(2026, 6, 20, 10), s, c), isEmpty);
      expect(plan(DateTime(2026, 6, 25), s, c), isEmpty);
    });

    test('açık dönem de kurulur; kimlikler kararlı ve farklıdır', () async {
      await env.expense(card, 1000, '2026-06-05');
      await env.expense(card, 2000, '2026-06-11');
      final now = DateTime(2026, 6, 12);
      final p = plan(now, s, await cards());
      expect(p.map((e) => e.at), [DateTime(2026, 6, 17, 10), DateTime(2026, 7, 17, 10)]);
      final ids = p.map((e) => e.id).toList();
      expect(ids.toSet(), hasLength(2));
      expect(ids.every((i) => i > 1 && i < 0x7fffffff), isTrue);

      // Ay dönünce açık dönem kesilmiş olur; aynı ekstrenin kimliği değişmez.
      env.today = d('2026-07-12');
      final later = AccountRepo(env.db, () => env.today);
      expect(plan(DateTime(2026, 7, 12), s, await later.watchCards().first).single.id, ids[1]);
    });

    test('borç ödenince ya da kart ayarı yoksa kurulmaz', () async {
      final bank = await env.bank(opening: 100000);
      await env.expense(card, 1000, '2026-06-05');
      await env.transfer(bank, card, 1000, '2026-06-12');
      expect(plan(DateTime(2026, 6, 12), s, await cards()), isEmpty);
    });
  });

  test('bütçe uyarısı: yüzde var, tutar yok; ikisi aynı kimliği kullanır', () async {
    final env = await TestEnv.create();
    addTearDown(env.dispose);
    final bank = await env.bank();
    await env.budgets.setLimit(categoryId: grocery, month: ym('2026-05'), amount: 500000);
    await env.expense(bank, 400000, '2026-05-10');
    final a = budgetNotification((await env.budgets.takeAlerts()).single, ym('2026-05'), l10n);
    expect(a.title, "Market: aylık limitin %80'i kullanıldı");
    await env.expense(bank, 100000, '2026-05-10');
    final b = budgetNotification((await env.budgets.takeAlerts()).single, ym('2026-05'), l10n);
    expect(b.title, 'Market: aylık limit doldu');
    expect(b.id, a.id);
    expect('${a.title}${a.body}${b.title}', isNot(contains('000')));
  });

  test('bilinmeyen bildirim içeriği yok sayılır', () {
    for (final p in [null, '', 'card', 'card:', 'card:../ayarlar', 'daily:x', '/ayarlar', 'x']) {
      expect(NotificationTarget.parse(p), isNull, reason: '$p');
    }
    expect(NotificationTarget.parse('daily')!.channel, NotificationChannel.daily);
    expect(NotificationTarget.parse('budget')!.channel, NotificationChannel.budget);
  });

  group('LocalNotificationService', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    const timezone = MethodChannel('flutter_timezone');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];

    void mock({Object? launch, List<Map<String, Object?>> pending = const [], String zone = 'Europe/Istanbul'}) {
      calls.clear();
      messenger
        ..setMockMethodCallHandler(channel, (c) async {
          calls.add(c);
          return switch (c.method) {
            'initialize' => true,
            'getNotificationAppLaunchDetails' => launch,
            'pendingNotificationRequests' => pending,
            _ => null,
          };
        })
        ..setMockMethodCallHandler(timezone, (_) async => zone);
      addTearDown(() {
        messenger
          ..setMockMethodCallHandler(channel, null)
          ..setMockMethodCallHandler(timezone, null);
      });
    }

    final tomorrow = LocalDate.fromDateTime(DateTime.now()).addDays(1);
    PlannedNotification n(int id, DateTime at) => PlannedNotification(
        id: id, channel: NotificationChannel.card, title: 't', body: 'b', cardId: 'k', at: at);

    test('eklenti yokken sessizce hiçbir şey yapmaz', () async {
      final s = LocalNotificationService();
      await s.start((_) => fail('açılmamalı'));
      expect(await s.isAllowed(), isFalse);
      expect(await s.requestPermission(), isFalse);
      await s.sync([n(5, tomorrow.toDateTime(10))], l10n);
      await s.show(n(5, tomorrow.toDateTime(10)), l10n);
      await s.cancelAll();
    });

    test('eskiyi iptal eder, isteneni tam zamanlı olmayan alarmla kurar, geçmişi atlar', () async {
      mock(pending: [
        {'id': 5, 'title': 't', 'body': 'b', 'payload': ''},
        {'id': 9, 'title': 't', 'body': 'b', 'payload': ''},
      ]);
      await LocalNotificationService()
          .sync([n(5, tomorrow.toDateTime(10)), n(6, DateTime(2020))], l10n);
      final cancels = calls.where((c) => c.method == 'cancel').map((c) => (c.arguments as Map)['id']);
      expect(cancels, [9]);
      final a = calls.singleWhere((c) => c.method == 'zonedSchedule').arguments as Map;
      expect((a['id'], a['payload'], a['timeZoneName']), (5, 'card:k', 'Europe/Istanbul'));
      expect((a['platformSpecifics'] as Map)['scheduleMode'], 'inexactAllowWhileIdle');
      expect((a['platformSpecifics'] as Map)['channelId'], 'card');
    });

    test('bilinmeyen saat diliminde de aynı ana kurar', () async {
      mock(zone: 'Uydurma/Yer');
      final at = tomorrow.toDateTime(10);
      await LocalNotificationService().sync([n(5, at)], l10n);
      final a = calls.singleWhere((c) => c.method == 'zonedSchedule').arguments as Map;
      expect(DateTime.parse('${a['scheduledDateTime']}Z').isAtSameMomentAs(at), isTrue);
    });

    test('uygulamayı başlatan bildirim bir kez iletilir', () async {
      mock(launch: {
        'notificationLaunchedApp': true,
        'notificationResponse': {
          'notificationId': 5, 'notificationResponseType': 0, 'payload': 'card:k',
        },
      });
      final s = LocalNotificationService();
      final opened = <String?>[];
      await s.start((t) => opened.add(t.cardId));
      s.stop();
      await s.start((t) => opened.add(t.cardId));
      expect(opened, ['k']);
    });
  });
}
