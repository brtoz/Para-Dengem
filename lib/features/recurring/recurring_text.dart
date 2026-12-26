import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../core/date/local_date.dart';
import '../../core/date/recurrence.dart';
import '../../data/repositories/models.dart';
import '../../l10n/app_localizations.dart';

/// Takvimin sözle anlatımı: "2 haftada bir, Pazartesi".
String scheduleText(L10n l, Recurrence r) => switch (r.frequency) {
      Frequency.daily => l.recEveryDays(r.interval),
      Frequency.weekly => l.recEveryWeeks(
          r.interval, DateFormat('EEEE', 'tr_TR').format(r.start.toDateTime())),
      Frequency.monthly => l.recEveryMonths(r.interval, r.byMonthDay ?? r.start.day),
      Frequency.yearly => l.recEveryYears(r.interval, r.start.dayMonth),
    };

/// "31 Mayıs"; yıl farklıysa "31 Mayıs 2027". Satır sonunda bölünmez.
String nearDate(LocalDate d, LocalDate today) =>
    (d.year == today.year ? d.dayMonth : '${d.dayMonth} ${d.year}').replaceAll(' ', '\u00A0');

String ruleTitle(RuleView v) => v.toAccount == null
    ? v.category?.name ?? ''
    : '${v.account.name} → ${v.toAccount!.name}';

/// Büyük yazıda yan yana duran öğeler alt alta dizilir.
extension LargeText on BuildContext {
  bool get largeText => MediaQuery.textScalerOf(this).scale(16) > 22;
}
