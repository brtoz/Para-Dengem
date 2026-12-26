import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/notifications/notification_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../support/fake_notifications.dart';
import '../support/pump.dart';

void main() {
  setUp(() => PackageInfo.setMockInitialValues(
      appName: 'Para Dengem', packageName: 'k', version: '1.0.0', buildNumber: '1', buildSignature: ''));

  Future<void> reminders(TestEnv env) async {
    await env.settings.setDailyReminder(true);
    await env.settings.setCardReminder(true);
  }

  goldens('daha_fazla', (_) => Routes.more,
      seed: (env) => env.settings.setLastBackupAt(DateTime(2026, 5, 3, 12)));
  goldens('ayarlar', (_) => Routes.settings, seed: reminders);
  goldens('hatirlatmalar', (_) => Routes.reminders,
      seed: reminders,
      overrides: () => [notificationServiceProvider.overrideWithValue(FakeNotifications())]);
  goldens('hatirlatmalar_izin_yok', (_) => Routes.reminders,
      seed: reminders,
      overrides: () =>
          [notificationServiceProvider.overrideWithValue(FakeNotifications(allowed: false))]);
  goldens('gizlilik', (_) => Routes.privacy);
}
