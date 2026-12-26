import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart';
import 'package:timezone/timezone.dart';

import '../../l10n/app_localizations.dart';
import 'notification_plan.dart';

final notificationServiceProvider =
    Provider<NotificationService>((_) => LocalNotificationService());

abstract interface class NotificationService {
  /// Dokunulan bildirimleri [onOpen]'a iletir; uygulama bir bildirimden
  /// başlatıldıysa onu da bir kez iletir.
  Future<void> start(void Function(NotificationTarget) onOpen);

  /// Dinleyen kalmadı; bu arada gelen dokunuş sonraki [start]'a saklanır.
  void stop();

  Future<bool> isAllowed();

  /// Gerekirse sistem izin penceresini açar.
  Future<bool> requestPermission();

  Future<void> openSystemSettings();

  /// Kurulu bildirimleri [plan] ile aynı hâle getirir.
  Future<void> sync(List<PlannedNotification> plan, L10n l10n);

  Future<void> show(AppNotification notification, L10n l10n);

  /// Kurulu ve ekranda duran tüm bildirimleri kaldırır.
  Future<void> cancelAll();
}

class LocalNotificationService implements NotificationService {
  final _plugin = AndroidFlutterLocalNotificationsPlugin();

  void Function(NotificationTarget)? _onOpen;
  NotificationTarget? _waiting;
  Future<void>? _initialized;

  /// Kurma ve iptaller birbirine karışmasın diye sırayla yürür.
  Future<void> _queue = Future.value();

  @override
  Future<void> start(void Function(NotificationTarget) onOpen) async {
    _onOpen = onOpen;
    await _ready();
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null) _onOpen?.call(waiting);
  }

  @override
  void stop() => _onOpen = null;

  Future<void> _ready() => _initialized ??= _safe(null, () async {
        initializeTimeZones();
        await _plugin.initialize(
          settings: const AndroidInitializationSettings('@drawable/ic_stat_kese'),
          onDidReceiveNotificationResponse: (r) => _opened(r.payload),
        );
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp ?? false) {
          _waiting = NotificationTarget.parse(launch!.notificationResponse?.payload);
        }
      });

  void _opened(String? payload) {
    final target = NotificationTarget.parse(payload);
    if (target == null) return;
    final open = _onOpen;
    open == null ? _waiting = target : open(target);
  }

  @override
  Future<bool> isAllowed() =>
      _safe(false, () async => await _plugin.areNotificationsEnabled() ?? false);

  @override
  Future<bool> requestPermission() =>
      _safe(false, () async => await _plugin.requestNotificationsPermission() ?? false);

  @override
  Future<void> openSystemSettings() => _safe(null, _plugin.openAppNotificationSettings);

  @override
  Future<void> sync(List<PlannedNotification> plan, L10n l10n) => _enqueue(() async {
        final wanted = {for (final n in plan) n.id};
        for (final p in await _plugin.pendingNotificationRequests()) {
          if (!wanted.contains(p.id)) await _plugin.cancel(id: p.id);
        }
        if (plan.isEmpty) return;
        final location = await _location();
        for (final n in plan) {
          final at = TZDateTime.from(n.at, location);
          if (!at.isAfter(DateTime.now())) continue;
          // Tam zamanlı alarm izni istenmez; birkaç dakikalık gecikme sorun değil.
          await _plugin.zonedSchedule(
            id: n.id,
            title: n.title,
            body: n.body,
            payload: n.payload,
            scheduledDate: at,
            scheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: n.repeatsDaily ? DateTimeComponents.time : null,
            notificationDetails: _details(n.channel, l10n),
          );
        }
      });

  @override
  Future<void> show(AppNotification n, L10n l10n) => _enqueue(() => _plugin.show(
        id: n.id,
        title: n.title,
        body: n.body,
        payload: n.payload,
        notificationDetails: _details(n.channel, l10n),
      ));

  @override
  Future<void> cancelAll() => _enqueue(_plugin.cancelAll);

  Future<void> _enqueue(Future<void> Function() job) =>
      _queue = _queue.then((_) => _safe(null, () async {
            await _ready();
            await job();
          }));

  /// Telefonun saat dilimi veri tabanında yoksa UTC: anlar yine doğru kalır.
  Future<Location> _location() async {
    try {
      return getLocation((await FlutterTimezone.getLocalTimezone()).identifier);
    } on LocationNotFoundException {
      return UTC;
    }
  }

  AndroidNotificationDetails _details(NotificationChannel channel, L10n l) {
    final (name, description) = switch (channel) {
      NotificationChannel.daily => (l.notifChannelDaily, l.notifChannelDailyInfo),
      NotificationChannel.card => (l.notifChannelCard, l.notifChannelCardInfo),
      NotificationChannel.budget => (l.notifChannelBudget, l.notifChannelBudgetInfo),
    };
    return AndroidNotificationDetails(channel.name, name,
        channelDescription: description, visibility: NotificationVisibility.private);
  }

  /// Bildirim, uygulamanın çalışması için şart değildir: eklenti yoksa (testler) ya
  /// da sistem reddederse [fallback] döner.
  Future<T> _safe<T>(T fallback, Future<T> Function() f) async {
    try {
      return await f();
    } on MissingPluginException {
      return fallback;
    } on PlatformException {
      return fallback;
    }
  }
}
