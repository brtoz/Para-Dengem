import 'package:intl/intl.dart';

/// Saat dilimi taşımayan takvim günü. Raporlar bunun üzerinden hesaplanır (§8.2/9).
class LocalDate implements Comparable<LocalDate> {
  /// Taşan gün/ayları [DateTime] gibi normalleştirir.
  factory LocalDate(int year, int month, int day) {
    final d = DateTime.utc(year, month, day);
    return LocalDate._(d.year, d.month, d.day);
  }
  const LocalDate._(this.year, this.month, this.day);

  factory LocalDate.fromDateTime(DateTime d) => LocalDate(d.year, d.month, d.day);

  factory LocalDate.parse(String iso) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(iso);
    if (m == null) throw FormatException('Geçersiz tarih', iso);
    final d = LocalDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    if (d.iso != iso) throw FormatException('Geçersiz tarih', iso);
    return d;
  }

  final int year;
  final int month;
  final int day;

  String get iso => '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  YearMonth get yearMonth => YearMonth(year, month);

  /// 1 = Pazartesi … 7 = Pazar.
  int get weekday => DateTime.utc(year, month, day).weekday;

  LocalDate addDays(int n) => LocalDate(year, month, day + n);

  int daysUntil(LocalDate other) => DateTime.utc(other.year, other.month, other.day)
      .difference(DateTime.utc(year, month, day))
      .inDays;

  /// Yerel saatle gece yarısı; yalnızca tarih seçici ve bildirim zamanlaması için.
  DateTime toDateTime([int hour = 0, int minute = 0]) =>
      DateTime(year, month, day, hour, minute);

  /// `25.12.2026`
  String get short => '${day.toString().padLeft(2, '0')}.'
      '${month.toString().padLeft(2, '0')}.$year';

  /// `25 Aralık 2026, Cuma`
  String get long =>
      DateFormat('d MMMM y, EEEE', 'tr_TR').format(DateTime.utc(year, month, day));

  /// `25 Aralık`
  String get dayMonth =>
      DateFormat('d MMMM', 'tr_TR').format(DateTime.utc(year, month, day));

  bool operator <(LocalDate o) => compareTo(o) < 0;
  bool operator <=(LocalDate o) => compareTo(o) <= 0;
  bool operator >(LocalDate o) => compareTo(o) > 0;
  bool operator >=(LocalDate o) => compareTo(o) >= 0;

  @override
  int compareTo(LocalDate o) => iso.compareTo(o.iso);
  @override
  bool operator ==(Object other) =>
      other is LocalDate && other.year == year && other.month == month && other.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);
  @override
  String toString() => iso;
}

class YearMonth implements Comparable<YearMonth> {
  factory YearMonth(int year, int month) {
    final i = year * 12 + month - 1;
    return YearMonth._(i ~/ 12, i % 12 + 1);
  }
  const YearMonth._(this.year, this.month);

  factory YearMonth.parse(String iso) {
    final m = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(iso);
    if (m == null) throw FormatException('Geçersiz ay', iso);
    return YearMonth(int.parse(m[1]!), int.parse(m[2]!));
  }

  final int year;
  final int month;

  String get iso =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  int get lengthInDays => DateTime.utc(year, month + 1, 0).day;
  LocalDate get firstDay => LocalDate(year, month, 1);
  LocalDate get lastDay => LocalDate(year, month, lengthInDays);

  /// Ay sonu kuralı: gün o ayda yoksa ayın son günü (§8.2/7).
  LocalDate clampDay(int day) =>
      LocalDate(year, month, day > lengthInDays ? lengthInDays : day);

  YearMonth addMonths(int n) => YearMonth(year, month + n);

  int monthsUntil(YearMonth o) => (o.year * 12 + o.month) - (year * 12 + month);

  /// `Aralık 2026`
  String get label => DateFormat('MMMM y', 'tr_TR').format(DateTime.utc(year, month));

  /// `Ara`
  String get shortLabel => DateFormat('MMM', 'tr_TR').format(DateTime.utc(year, month));

  /// `Aralık`
  String get name => DateFormat('LLLL', 'tr_TR').format(DateTime.utc(year, month));

  bool operator <(YearMonth o) => compareTo(o) < 0;
  bool operator <=(YearMonth o) => compareTo(o) <= 0;
  bool operator >(YearMonth o) => compareTo(o) > 0;
  bool operator >=(YearMonth o) => compareTo(o) >= 0;

  @override
  int compareTo(YearMonth o) => (year * 12 + month).compareTo(o.year * 12 + o.month);
  @override
  bool operator ==(Object other) =>
      other is YearMonth && other.year == year && other.month == month;
  @override
  int get hashCode => Object.hash(year, month);
  @override
  String toString() => iso;
}
