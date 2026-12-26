import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/core/money/money.dart';

void main() {
  test('parse: geçerli girdiler', () {
    const cases = {
      '1.250,50': 125050, '1250,5': 125050, '1250.50': 125050, '1250.5': 125050,
      '1250': 125000, '1.250': 125000, '1.234.567,89': 123456789, '0,01': 1,
      ',5': 50, '5,': 500, '0': 0, ' 12 ₺': 1200, '0.500': null, '1.000.000': 100000000,
      '99999999999,99': Money.max,
    };
    cases.forEach((k, v) => expect(Money.parse(k), v, reason: k));
  });
  test('parse: geçersiz girdiler', () {
    for (final s in ['', ',', '.', 'abc', '-5', '1,234', '1,2,3', '1.23,45', '12.34.56',
        '1,2.3', '100000000000', '1e5', '99999999999999999999999']) {
      expect(Money.parse(s), isNull, reason: s);
    }
  });
  test('biçim', () {
    expect(Money.format(123456), '1.234,56\u00A0₺');
    expect(Money.format(-5), '\u2212\u00A00,05\u00A0₺');
    expect(Money.format(0), '0,00\u00A0₺');
    expect(Money.expense(125050), '\u2212\u00A01.250,50\u00A0₺');
    expect(Money.income(1200000), '+\u00A012.000,00\u00A0₺');
    expect(Money.plain(-125050), '-1250,50');
    expect(Money.spoken(-125050), 'eksi 1250 lira 50 kuruş');
    expect(Money.spoken(4000000), '40000 lira');
  });
  test('biçim ↔ ayrıştırma gidiş dönüş', () {
    for (final k in [1, 99, 100, 125050, 100000, 123456789, Money.max]) {
      expect(Money.parse(Money.format(k)), k);
      expect(Money.parse(Money.plain(k)), k);
    }
  });
  test('taksit bölme', () {
    expect(Money.splitInstallments(100000, 3), [33334, 33333, 33333]);
    expect(Money.splitInstallments(1200000, 12), List.filled(12, 100000));
    expect(Money.splitInstallments(101, 3), [34, 34, 33]);
    for (var c = 2; c <= 36; c++) {
      expect(Money.splitInstallments(99999, c).reduce((a, b) => a + b), 99999);
    }
    expect(() => Money.splitInstallments(2, 3), throwsArgumentError);
    expect(() => Money.splitInstallments(2, 0), throwsArgumentError);
  });
  test('yüzde', () {
    expect(Money.perMille(1, 3), 333);
    expect(Money.perMille(2, 3), 667);
    expect(Money.perMille(1, 0), 0);
    expect(Money.percent(354), '%35,4');
  });
}
