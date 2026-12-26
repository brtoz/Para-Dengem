import 'package:para_dengem/core/notifications/notification_plan.dart';
import 'package:para_dengem/core/notifications/notification_service.dart';
import 'package:para_dengem/l10n/app_localizations.dart';

class FakeNotifications implements NotificationService {
  FakeNotifications({this.allowed = true, this.grants = true, this.launch});

  bool allowed;

  /// İzin penceresinde verilecek yanıt.
  bool grants;

  /// Uygulamayı başlatan bildirim.
  NotificationTarget? launch;

  void Function(NotificationTarget)? onOpen;
  List<PlannedNotification>? plan;
  final shown = <AppNotification>[];
  int requests = 0, settingsOpened = 0, cancelled = 0;

  @override
  Future<void> start(void Function(NotificationTarget) onOpen) async {
    this.onOpen = onOpen;
    final l = launch;
    launch = null;
    if (l != null) onOpen(l);
  }

  @override
  void stop() => onOpen = null;
  @override
  Future<bool> isAllowed() async => allowed;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return allowed = grants;
  }

  @override
  Future<void> openSystemSettings() async => settingsOpened++;
  @override
  Future<void> sync(List<PlannedNotification> plan, L10n l10n) async => this.plan = plan;
  @override
  Future<void> show(AppNotification notification, L10n l10n) async => shown.add(notification);
  @override
  Future<void> cancelAll() async => cancelled++;
}
