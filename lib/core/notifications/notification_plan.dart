import '../../data/repositories/models.dart';
import '../../data/repositories/settings_repo.dart';
import '../../l10n/app_localizations.dart';
import '../date/local_date.dart';

enum NotificationChannel { daily, card, budget }

/// Bildirimin içeriği. Kilit ekranında görünebildiği için hiçbir metin tutar içermez.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.channel,
    required this.title,
    required this.body,
    this.cardId,
  });
  final int id;
  final NotificationChannel channel;
  final String title;
  final String body;
  final String? cardId;

  /// Dokununca [NotificationTarget.parse] ile çözülür.
  String get payload => cardId == null ? channel.name : '${channel.name}:$cardId';
}

/// İleri bir zamana kurulacak bildirim. [at] yerel saattir.
class PlannedNotification extends AppNotification {
  const PlannedNotification({
    required super.id,
    required super.channel,
    required super.title,
    required super.body,
    super.cardId,
    required this.at,
    this.repeatsDaily = false,
  });
  final DateTime at;
  final bool repeatsDaily;
}

/// Dokunulan bildirimin hedefi. Ana etkinlik dışarıya açık olduğundan içerik başka
/// bir uygulamadan gelebilir; bu yüzden yol değil, yalnızca bilinen türler taşınır.
class NotificationTarget {
  const NotificationTarget(this.channel, [this.cardId]);
  final NotificationChannel channel;
  final String? cardId;

  static NotificationTarget? parse(String? payload) {
    final m = RegExp(r'^([a-z]+)(?::([\w-]+))?$').firstMatch(payload ?? '');
    final channel = NotificationChannel.values.asNameMap()[m?[1]];
    if (channel == null || (channel == NotificationChannel.card) != (m![2] != null)) return null;
    return NotificationTarget(channel, m[2]);
  }
}

const _dailyId = 1;
const _cardReminderHour = 10;

/// [now] anında kurulu olması gereken bildirimlerin tamamı (US-14).
List<PlannedNotification> planNotifications({
  required DateTime now,
  required AppSettings settings,
  required List<CardSummary> cards,
  required L10n l10n,
}) {
  final today = LocalDate.fromDateTime(now);
  final out = <PlannedNotification>[];

  if (settings.dailyReminder) {
    DateTime at(LocalDate d) =>
        d.toDateTime(settings.dailyReminderMinute ~/ 60, settings.dailyReminderMinute % 60);
    final first = at(today);
    out.add(PlannedNotification(
      id: _dailyId,
      channel: NotificationChannel.daily,
      title: l10n.notifDailyTitle,
      body: l10n.notifDailyBody,
      at: first.isAfter(now) ? first : at(today.addDays(1)),
      repeatsDaily: true,
    ));
  }

  if (settings.cardReminder) {
    for (final card in cards) {
      for (final s in [card.dueStatement, card.openStatement]) {
        if (s == null || s.remaining <= 0) continue;
        final early = s.dueDate.addDays(-settings.cardReminderDays).toDateTime(_cardReminderHour);
        final last = s.dueDate.toDateTime(_cardReminderHour);
        // Erken hatırlatmanın anı geçtiyse borç sürdükçe son gün bir kez daha uyar.
        final at = early.isAfter(now) ? early : last;
        if (!at.isAfter(now)) continue;
        final isLastDay = at == last;
        out.add(PlannedNotification(
          id: _stableId(0x10000000, '${card.account.id}/${s.month.iso}'),
          channel: NotificationChannel.card,
          title: isLastDay
              ? l10n.notifCardLastDayTitle(card.account.name)
              : l10n.notifCardTitle(card.account.name),
          body: isLastDay ? l10n.notifCardLastDayBody : l10n.notifCardBody(s.dueDate.dayMonth),
          cardId: card.account.id,
          at: at,
        ));
      }
    }
  }
  return out;
}

AppNotification budgetNotification(BudgetAlert alert, YearMonth month, L10n l10n) {
  final name = alert.status.category?.name ?? l10n.notifBudgetTotal;
  return AppNotification(
    // Aynı bütçenin %100 uyarısı, duran %80 uyarısının yerine geçer.
    id: _stableId(0x20000000, '${alert.status.budget.id}/${month.iso}'),
    channel: NotificationChannel.budget,
    title: alert.threshold >= 100 ? l10n.notifBudgetFull(name) : l10n.notifBudget80(name),
    body: l10n.notifBudgetBody,
  );
}

/// Çalıştırmalar arasında değişmeyen 28 bitlik özet (FNV-1a); `hashCode` buna uygun değil.
int _stableId(int base, String key) {
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return base | (h & 0x0fffffff);
}
