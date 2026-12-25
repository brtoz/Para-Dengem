import 'local_date.dart';

enum Frequency { daily, weekly, monthly, yearly }

/// Tekrarlama takvimi. n'inci tarih her zaman başlangıçtan hesaplanır;
/// böylece 31 → 28 → 28 gibi bir kayma oluşmaz.
class Recurrence {
  Recurrence({
    required this.frequency,
    required this.start,
    this.interval = 1,
    this.byMonthDay,
    this.end,
  }) : assert(interval >= 1);

  final Frequency frequency;
  final LocalDate start;
  final int interval;

  /// Aylık/yıllık kuralda ayın günü; boşsa başlangıcın günü.
  final int? byMonthDay;
  final LocalDate? end;

  LocalDate _at(int n) => switch (frequency) {
        Frequency.daily => start.addDays(n * interval),
        Frequency.weekly => start.addDays(7 * n * interval),
        Frequency.monthly =>
          start.yearMonth.addMonths(n * interval).clampDay(byMonthDay ?? start.day),
        Frequency.yearly =>
          start.yearMonth.addMonths(12 * n * interval).clampDay(byMonthDay ?? start.day),
      };

  /// ([after], [until]] aralığındaki tarihler. [after] boşsa başlangıç dâhil.
  Iterable<LocalDate> occurrences({LocalDate? after, required LocalDate until}) sync* {
    for (var n = 0;; n++) {
      final d = _at(n);
      if (d > until || (end != null && d > end!)) return;
      if (d < start || (after != null && d <= after)) continue;
      yield d;
    }
  }

  /// [after] gününden sonraki ilk tarih; kural bittiyse `null`.
  LocalDate? nextAfter(LocalDate after) {
    for (var n = 0;; n++) {
      final d = _at(n);
      if (end != null && d > end!) return null;
      if (d >= start && d > after) return d;
    }
  }
}
