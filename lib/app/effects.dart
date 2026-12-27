import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/notifications/notification_plan.dart';
import '../core/notifications/notification_service.dart';
import '../data/repositories/models.dart';
import '../l10n/app_localizations.dart';
import 'providers.dart';
import 'router.dart';

final _currentBudgetsProvider = Provider.autoDispose<AsyncValue<List<BudgetStatus>>>(
    (ref) => ref.watch(budgetsProvider(ref.watch(todayProvider).yearMonth)));

/// Veritabanı hazırken çalışan yan etkiler: gün dönümü bakımı, bildirimler,
/// pencere güvenliği.
class AppEffects extends ConsumerStatefulWidget {
  const AppEffects({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppEffects> createState() => _AppEffectsState();
}

class _AppEffectsState extends ConsumerState<AppEffects> {
  late final NotificationService _notifications;
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _notifications = ref.read(notificationServiceProvider);
    // Yönlendirici ilk karede kurulur; bildirimin hedefi ondan sonra açılabilir.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifications.start(_open);
    });
    ref
      ..listenManual(todayProvider, (_, _) => _run(_maintain))
      ..listenManual(settingsProvider, fireImmediately: true, (previous, next) {
        final old = previous?.value, now = next.value;
        if (now == null) return;
        _scheduleSync();
        if (old?.secureScreen != now.secureScreen) _setSecure(now.secureScreen);
        if (old?.budgetAlerts == false && now.budgetAlerts) _run(_alertBudgets);
      })
      ..listenManual(cardsProvider, fireImmediately: true, (_, _) => _scheduleSync())
      ..listenManual(_currentBudgetsProvider, fireImmediately: true, (_, next) {
        if (next.hasValue) _run(_alertBudgets);
      });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _notifications.stop();
    super.dispose();
  }

  /// Veritabanı kapanırken yarım kalan işin hatası önemsizdir; açıkken bildirilir.
  Future<void> _run(Future<void> Function() job) async {
    try {
      await job();
    } catch (e, s) {
      if (mounted) FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s));
    }
  }

  /// Açılışta bunu `DatabaseController` yapar; burada uygulama açıkken gün döner.
  Future<void> _maintain() async {
    // Bu dinleyici depolardan önce haber alır; hemen okunan depo hâlâ dünün
    // tarihini taşır. Yenilenmeleri için bir adım beklenir.
    await Future<void>.value();
    if (!mounted) return;
    final transactions = ref.read(transactionRepoProvider);
    await ref.read(recurringRepoProvider).generateDue();
    await transactions.postDue();
  }

  void _scheduleSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 500), () {
      final settings = ref.read(settingsProvider).value;
      final cards = ref.read(cardsProvider).value;
      if (settings == null || cards == null) return;
      final l10n = L10n.of(context);
      _notifications.sync(
          planNotifications(now: DateTime.now(), settings: settings, cards: cards, l10n: l10n),
          l10n);
    });
  }

  Future<void> _alertBudgets() async {
    bool enabled() => ref.read(settingsProvider).value?.budgetAlerts ?? false;
    // Gösterilemeyecek uyarı "gönderildi" sayılmamalı.
    if (!enabled() || !await _notifications.isAllowed() || !mounted || !enabled()) return;
    final month = ref.read(todayProvider).yearMonth;
    final alerts = await ref.read(budgetRepoProvider).takeAlerts();
    if (!mounted) return;
    final l10n = L10n.of(context);
    for (final a in alerts) {
      await _notifications.show(budgetNotification(a, month, l10n), l10n);
    }
  }

  Future<void> _setSecure(bool on) async {
    try {
      await const MethodChannel('para_dengem/window').invokeMethod<void>('setSecure', on);
    } on MissingPluginException {
      // Testlerde yerel pencere yoktur.
    } on PlatformException {
      // Pencere bayrağı değişemedi; uygulama çalışmaya devam eder.
    }
  }

  void _open(NotificationTarget target) {
    if (!mounted || !(ref.read(settingsProvider).value?.onboardingDone ?? false)) return;
    // Dokunuş, uygulama öne gelmeden ulaşır; açılacak ekran dünün tarihini okumasın.
    ref.read(todayProvider.notifier).refresh();
    final router = ref.read(routerProvider);
    final route = switch (target.channel) {
      NotificationChannel.daily => Routes.txNew(),
      NotificationChannel.card => Routes.card(target.cardId!),
      NotificationChannel.budget => null,
    };
    if (route == null) {
      // Sekmeye geçmek bütün yığını kapatır; yarım kalmış form ya da açık iletişim
      // kutusu varsa yerinde kal.
      Route<dynamic>? top;
      router.routerDelegate.navigatorKey.currentState?.popUntil((r) {
        top = r;
        return true;
      });
      if (top != null &&
          (top!.settings is! Page || top!.popDisposition == RoutePopDisposition.doNotPop)) {
        return;
      }
      return router.go(Routes.budgets);
    }
    // Açık duran formun üstüne ikincisi binmesin.
    final stack = router.routerDelegate.currentConfiguration.matches;
    if (stack.isNotEmpty && stack.last.matchedLocation == route) return;
    router.push<void>(route);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
