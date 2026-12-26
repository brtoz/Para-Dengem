import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/core/text/turkish.dart';

void main() {
  test('harf dönüşümü', () {
    expect(Turkish.lower('IĞDIR İZMİR'), 'ığdır izmir');
    expect(Turkish.upper('ığdır izmir'), 'IĞDIR İZMİR');
  });
  test('arama eşleme (US-10)', () {
    for (final s in ['İKEA', 'IKEA', 'ikea', 'ıkea']) {
      expect(Turkish.fold(s), 'ikea');
    }
    expect(Turkish.fold(' Çay '), 'çay');
  });
  test('sıralama', () {
    final l = ['Zam', 'Şeker', 'Su', 'Çay', 'Cam', 'Iğdır', 'İzmir', 'Hal', '2. el', 'Ödeme', 'Oda', 'Su 2']
      ..sort(Turkish.compare);
    expect(l, ['2. el', 'Cam', 'Çay', 'Hal', 'Iğdır', 'İzmir', 'Oda', 'Ödeme', 'Su', 'Su 2', 'Şeker', 'Zam']);
  });
}
