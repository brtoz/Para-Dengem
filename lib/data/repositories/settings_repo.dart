
import '../db/database.dart';

enum AppThemeMode { system, light, dark }

/// Veritabanındaki `settings` tablosunun tip güvenli görünümü.
/// Kilit ayarları burada değil, `LockStore`'dadır (veritabanı açılmadan gerekir).
class AppSettings {
  const AppSettings({
    this.onboardingDone = false,
    this.themeMode = AppThemeMode.system,
    this.secureScreen = false,
    this.dailyReminder = false,
    this.dailyReminderMinute = 21 * 60,
    this.cardReminder = false,
    this.cardReminderDays = 3,
    this.budgetAlerts = false,
    this.lastBackupAt,
  });

  factory AppSettings.fromMap(Map<String, String> m) {
    const d = AppSettings();
    int number(String k, int fallback) => int.tryParse(m[k] ?? '') ?? fallback;
    return AppSettings(
      onboardingDone: m['onboarding_done'] == '1',
      themeMode: AppThemeMode.values.asNameMap()[m['theme_mode']] ?? d.themeMode,
      secureScreen: m['secure_screen'] == '1',
      dailyReminder: m['daily_reminder'] == '1',
      dailyReminderMinute: number('daily_reminder_minute', d.dailyReminderMinute),
      cardReminder: m['card_reminder'] == '1',
      cardReminderDays: number('card_reminder_days', d.cardReminderDays),
      budgetAlerts: m['budget_alerts'] == '1',
      lastBackupAt: DateTime.tryParse(m['last_backup_at'] ?? ''),
    );
  }

  final bool onboardingDone;
  final AppThemeMode themeMode;

  /// `FLAG_SECURE`: ekran görüntüsünü engeller.
  final bool secureScreen;
  final bool dailyReminder;

  /// Gece yarısından itibaren dakika.
  final int dailyReminderMinute;
  final bool cardReminder;
  final int cardReminderDays;
  final bool budgetAlerts;
  final DateTime? lastBackupAt;

  bool get anyNotification => dailyReminder || cardReminder || budgetAlerts;
}

class SettingsRepo {
  SettingsRepo(this._db);
  final AppDatabase _db;

  Stream<AppSettings> watch() => _db
      .select(_db.settings)
      .watch()
      .map((rows) => AppSettings.fromMap({for (final r in rows) r.key: r.value}));

  Future<AppSettings> get() => watch().first;

  Future<void> setOnboardingDone() => _put('onboarding_done', '1');
  Future<void> setThemeMode(AppThemeMode m) => _put('theme_mode', m.name);
  Future<void> setSecureScreen(bool v) => _bool('secure_screen', v);
  Future<void> setDailyReminder(bool v) => _bool('daily_reminder', v);
  Future<void> setDailyReminderMinute(int v) => _put('daily_reminder_minute', '$v');
  Future<void> setCardReminder(bool v) => _bool('card_reminder', v);
  Future<void> setCardReminderDays(int v) => _put('card_reminder_days', '$v');
  Future<void> setBudgetAlerts(bool v) => _bool('budget_alerts', v);
  Future<void> setLastBackupAt(DateTime t) =>
      _put('last_backup_at', t.toUtc().toIso8601String());

  Future<void> _bool(String k, bool v) => _put(k, v ? '1' : '0');
  Future<void> _put(String k, String v) => _db
      .into(_db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: k, value: v));
}
