import 'package:intl/intl.dart';

/// Tutarlar uygulamanın her yerinde **tamsayı kuruş** olarak taşınır (§8.2/1).
/// `double` yalnızca grafik çizim oranlarında kullanılabilir, tutarda asla.
abstract final class Money {
  /// Kabul edilen en büyük tutar: 99.999.999.999,99 ₺.
  static const int max = 9999999999999;

  static const String minus = '\u2212';
  static const String _nbsp = '\u00A0';
  static final NumberFormat _grouping = NumberFormat('#,##0', 'tr_TR');

  /// `125050` → `1.250,50 ₺`. Negatifse gerçek eksi işaretiyle: `− 1.250,50 ₺`.
  static String format(int kurus, {bool symbol = true}) {
    final sign = kurus < 0 ? '$minus$_nbsp' : '';
    return '$sign${_abs(kurus)}${symbol ? '$_nbsp₺' : ''}';
  }

  /// Gelir satırı: `+ 12.000,00 ₺`.
  static String income(int kurus) => '+$_nbsp${_abs(kurus)}$_nbsp₺';

  /// Gider satırı: `− 1.250,50 ₺`.
  static String expense(int kurus) => '$minus$_nbsp${_abs(kurus)}$_nbsp₺';

  /// CSV ve düzenleme alanı için gruplama ve simge olmadan: `1250,50`.
  static String plain(int kurus) {
    final a = kurus.abs();
    return '${kurus < 0 ? '-' : ''}${a ~/ 100},${_two(a % 100)}';
  }

  /// Ekran okuyucu metni: `eksi 1250 lira 50 kuruş`.
  static String spoken(int kurus) {
    final a = kurus.abs();
    final k = a % 100;
    return '${kurus < 0 ? 'eksi ' : ''}${a ~/ 100} lira${k == 0 ? '' : ' $k kuruş'}';
  }

  static String _abs(int kurus) {
    final a = kurus.abs();
    return '${_grouping.format(a ~/ 100)},${_two(a % 100)}';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Kullanıcı girdisini kuruşa çevirir; geçersizse `null` döner.
  ///
  /// Kabul edilenler: `1250`, `1250,5`, `1.250,50`, `1250.50`, `1.250` (binlik).
  /// Virgül yoksa ve noktadan sonra tam 3 basamak varsa nokta binlik ayırıcıdır.
  static int? parse(String input) {
    final s = input.replaceAll(RegExp(r'[\s\u00A0₺]'), '');
    if (!RegExp(r'^[0-9.,]+$').hasMatch(s)) return null;

    String whole;
    var fraction = '';
    final commas = ','.allMatches(s).length;
    if (commas > 1) return null;
    if (commas == 1) {
      final parts = s.split(',');
      whole = parts[0];
      fraction = parts[1];
      if (fraction.contains('.')) return null;
      if (whole.contains('.') && !_isGrouped(whole)) return null;
    } else if (s.contains('.') && !_isGrouped(s)) {
      final parts = s.split('.');
      if (parts.length != 2) return null;
      whole = parts[0];
      fraction = parts[1];
    } else {
      whole = s;
    }
    whole = whole.replaceAll('.', '');
    if (whole.isEmpty && fraction.isEmpty) return null;
    if (fraction.length > 2 || whole.length > 15) return null;
    final value = int.parse(whole.isEmpty ? '0' : whole) * 100 +
        int.parse(fraction.padRight(2, '0'));
    return value > max ? null : value;
  }

  static bool _isGrouped(String s) =>
      RegExp(r'^[1-9][0-9]{0,2}(\.[0-9]{3})+$').hasMatch(s);

  /// Toplamı [count] taksite böler; artan kuruşlar ilk taksitlere eklenir (§8.2/5).
  static List<int> splitInstallments(int total, int count) {
    if (count < 1) throw ArgumentError.value(count, 'count');
    if (total < count) throw ArgumentError.value(total, 'total');
    final base = total ~/ count;
    final rest = total % count;
    return [for (var i = 0; i < count; i++) base + (i < rest ? 1 : 0)];
  }

  /// Payı binde olarak yuvarlar (tek ondalıklı yüzde): `354` → %35,4.
  static int perMille(int part, int total) =>
      total <= 0 ? 0 : (part * 1000 + total ~/ 2) ~/ total;

  /// `354` → `%35,4`.
  static String percent(int perMille) => '%${perMille ~/ 10},${perMille % 10}';
}
