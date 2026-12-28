import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/core/text/slip_parser.dart';

import '../support/fixtures.dart';

void main() {
  SlipResult parse(String s) => parseSlip(s, today: d('2026-12-28'));
  List<int> counted(String s) =>
      [for (final a in parse(s).amounts) if (a.skip == null) a.kurus];
  List<SlipSkip?> skips(String s) => [for (final a in parse(s).amounts) a.skip];

  test('harcama sayılır, kalan limit sayılmaz', () {
    const sms = '1234 ile biten kartınızla 27.12.2026 14:35 tarihinde MIGROS TIC. A.S. '
        'işyerinden 1.245,90 TL harcama yapılmıştır. Kullanılabilir limitiniz 12.345,67 TL. '
        'Dijital slip: https://slip.ornek.com/a1b2?t=99';
    expect(counted(sms), [124590]);
    expect(skips(sms), [null, SlipSkip.balance]);
    expect(parse(sms).date, d('2026-12-27'));
    expect(parse(sms).amounts.first.excerpt, contains('1.245,90 TL harcama'));
  });

  test('birden çok mesaj toplanır; farklı günlerde tarih önerilmez', () {
    const s = '26.12.2026 10:00 A MARKET 100,50 TL harcama yapıldı\n'
        '27.12.2026 11:00 B KAFE 49,50 TL harcama yapıldı';
    expect(counted(s), [10050, 4950]);
    expect(parse(s).date, isNull);
  });

  test('tutar biçimleri', () {
    for (final (s, kurus) in [
      ('245 TL', 24500),
      ('245,9 TL', 24590),
      ('245.90TL', 24590),
      ('1.250 TL', 125000),
      ('1,245.90 TL', 124590),
      ('1.234.567,89 TRY', 123456789),
      ('₺245,90', 24590),
      ('TL 245,90 harcandı', 24590),
      ('TUTAR: *245,90', 24590),
      ('Tutar\n245,90 TL', 24590),
      ("245,90 TL'lik alışveriş", 24590),
      ('245\u00A0₺', 24500),
      ('HARCAMA TUTARI: 80 LİRA', 8000),
    ]) {
      expect(counted(s), [kurus], reason: s);
    }
  });

  test('tutar olmayan sayılar yok sayılır', () {
    expect(parse('').amounts, isEmpty);
    expect(parse('Onay kodu 123456, saat 14:35, 27.12.2026, 0850 222 0 000').amounts, isEmpty);
    expect(parse('0,00 TL').amounts, isEmpty);
    expect(parse('99999999999999999999 TL').amounts, isEmpty);
  });

  test('harcama olmayan tutarlar nedeniyle elenir', () {
    for (final (s, skip) in [
      ('Kalan limit: 5.000 TL', SlipSkip.balance),
      ('KALAN LİMİT\n5.000 TL', SlipSkip.balance),
      ('Dönem borcunuz 5.000 TL', SlipSkip.balance),
      ('Asgari ödeme tutarı 500 TL', SlipSkip.balance),
      ('1.000 TL limitiniz kaldı', SlipSkip.balance),
      ('12,50 TL puan kazandınız', SlipSkip.points),
      ('12,50 TL bonus kazandınız', SlipSkip.points),
      ('KDV: 18,00 TL', SlipSkip.tax),
      ('100 TL tutarındaki işleminiz iptal edilmiştir', SlipSkip.refund),
      ('Kartınıza 100 TL iade yapılmıştır', SlipSkip.refund),
      ('100 TL işleminiz yetersiz limit nedeniyle reddedildi', SlipSkip.refund),
      (
        '**** son 4 hanesi 6110 olan bankkartınız ile 75 TL tutarındaki işlem, bakiyeniz '
            'yetersiz olduğundan gerçekleştirilememiştir.',
        SlipSkip.refund
      ),
      ('Hesabınıza 100 TL yatırıldı', SlipSkip.incoming),
    ]) {
      expect(skips(s), [skip], reason: s);
    }
  });

  test('kart ya da hesap adı harcamayı elemez', () {
    expect(counted('Bonus kartınızla 245,90 TL harcama yaptınız'), [24590]);
    expect(counted('Bakiyenizden 100 TL çekildi'), [10000]);
    expect(counted('245 TL harcama yaptınız kalan limitiniz 1.000 TL'), [24500]);
    expect(counted('100 TL harcandı. İptal etmek için bizi arayın.'), [10000]);
  });

  test('fişte yalnızca toplam sayılır', () {
    const slip = 'Ekmek 15,00 TL\nSüt 45,00 TL\nAra toplam: 60,00 TL\nKDV: 6,00 TL\n'
        'KDV dahil TOPLAM: 66,00 TL\nKredi kartı: 66,00 TL';
    expect(counted(slip), [6600]);
    // Boş satır yeni fiş, tam cümle ayrı harcamadır.
    expect(counted('$slip\n\nSimit 20,00 TL'), [6600, 2000]);
    expect(counted('MIGROS 500 TL harcama yapıldı\n$slip'), [50000, 6600]);
  });

  test('taksit tutarı ikinci kez sayılmaz', () {
    expect(counted('1.200 TL tutarındaki alışverişiniz 3 taksit 400 TL olarak yansıyacak'),
        [120000]);
    expect(counted('6 taksit 1.200 TL alışveriş'), [120000]);
  });

  test('iki kez yapıştırılan aynı mesaj bir kez sayılır', () {
    const s = '27.12.2026 14:35 MIGROS 100 TL harcama';
    expect(skips('$s\n$s'), [null, SlipSkip.repeated]);
    expect(counted('Kahve 50 TL\nKahve 50 TL'), [5000, 5000]);
  });

  test('döviz eklenmez, haber verilir', () {
    final r = parse('AMAZON 25,00 USD harcama, karşılığı 1.050,00 TL');
    expect([for (final a in r.amounts) a.kurus], [105000]);
    expect(r.hasForeign, isTrue);
    expect(parse('€10 harcama').amounts, isEmpty);
  });

  test('gelecek ve geçersiz tarih önerilmez', () {
    expect(parse('10 TL son ödeme 04.02.2027').date, isNull);
    expect(parse('10 TL 31.02.2026').date, isNull);
    expect(parse('10 TL 27/12/26').date, d('2026-12-27'));
  });

  test('alışveriş onay şifresi harcama sayılmaz, bildirimi sayılır', () {
    const s = 'ORNEKPAY-100/1000000001 isyerinden 26.12.2026 00:01 tarihli 1944,42TL harcama icin '
        'sifreniz:123456 Referans:ABCDEFGH.Lutfen sifreyi kimseyle paylasmayin B001\n'
        '1234 NOLU KARTINIZLA ORNEK MARKET ADLI ISYERINDE 85,00 TL TUTARINDA ISLEM YAPILMISTIR. B001';
    expect(skips(s), [SlipSkip.password, null]);
    expect(counted(s), [8500]);
    expect(parse(s).date, isNull, reason: 'şifre mesajının günü harcamanın günü değildir');
    expect(counted('100 TL harcama yapildi. Sifrenizi kimseyle paylasmayin.'), [10000]);
  });

  test('yeni harcama olmayan bildirimler', () {
    for (final (s, skip) in [
      ('Hatırlatma: 1.045,20 TL faturanızın son ödeme tarihi 30.12.2026', SlipSkip.notSpent),
      ("4.800 TL'lik işleminiz 3 x 1.600 TL olarak taksitlendirilmiştir", SlipSkip.notSpent),
      ("Kart limitiniz 40.000 TL'den 65.000 TL'ye yükseltilmiştir", SlipSkip.balance),
      ('İşlem Tipi: İADE\nTutar: 899,90 TL', SlipSkip.refund),
      ('SATIŞ İPTAL\nTUTAR: 1.450,00 TL', SlipSkip.refund),
      ('İŞLEM BAŞARISIZ\nTUTAR: 642,10 TL', SlipSkip.refund),
      ('TUTAR: 642,10 TL\nYETERSİZ BAKİYE', SlipSkip.refund),
      ('1.500 TL ve üzeri alışverişinize 150 TL puan', SlipSkip.notSpent),
    ]) {
      expect(skips(s).toSet(), {skip}, reason: s);
    }
  });

  test('birden çok toplam satırında ödenen tutar sayılır', () {
    expect(
        counted('Mal Hizmet Toplam Tutarı: 1.000,00 TL\nToplam İskonto: 100,00 TL\n'
            'Hesaplanan KDV: 90,00 TL\nVergiler Dahil Toplam Tutar: 990,00 TL\n'
            'Ödenecek Tutar: 990,00 TL'),
        [99000]);
    expect(counted('Balık 500,00 TL\nGENEL TOPLAM 500,00 TL\n\nSATIŞ TUTARI: 500,00 TL'), [50000]);
    expect(
        counted('Döner ₺210,00\nPatates ₺75,00\n\nSepet Tutarı ₺285,00\nİndirim -₺50,00\n'
            'Teslimat Ücreti ₺29,90\nÖdenen Tutar ₺264,90'),
        [26490]);
    expect(counted('TUTAR: 12.000,00 TL\nTAKSİT SAYISI: 6\nTAKSİT TUTARI: 2.000,00 TL'), [1200000]);
    expect(counted('Tutar: 100 TL Komisyon: 5 TL Hesabınızdan çekilen toplam: 105 TL'), [10500]);
  });

  test('kart borcu ödemesi gider sayılmaz; fatura ve kartla ödeme sayılır', () {
    for (final s in [
      '1234 ile biten kredi kartınıza 5.000,00 TL ödeme yapılmıştır. Teşekkür ederiz.',
      '1234 ile biten kartınıza 27.12.2026 tarihinde 5.000,00 TL ödemeniz alınmıştır.',
      'Kredi kartı borcunuz için 5.000,00 TL ödeme alınmıştır.',
      'Kredi kartınıza yapılan 5.000,00 TL tutarındaki ödeme için teşekkür ederiz.',
    ]) {
      expect(skips(s), [SlipSkip.balance], reason: s);
    }
    for (final s in [
      'Fatura borcunuz için 350 TL ödeme alınmıştır.',
      'Kredi kartınıza tanımlı talimatla 350 TL fatura ödemesi yapıldı.',
      '1234 ile biten kartınızla 350 TL ödeme yapıldı.',
      '1234 ile biten kartınıza ait 350 TL ödeme A MARKET işyerinde yapıldı.',
    ]) {
      expect(counted(s), [35000], reason: s);
    }
  });

  test('satır sonundaki kampanya ve son ödeme notu harcamayı elemez', () {
    const spent = '1234 ile biten kartınızla A MARKET işyerinden 350,00 TL harcama yapılmıştır.';
    for (final note in [
      'Kampanyalar için mobil uygulamayı ziyaret edin.',
      'Son ödeme tarihiniz 20.01.2027.',
      '1.000 TL ve üzeri alışverişe 100 TL puan!',
    ]) {
      expect(counted('$spent $note'), [35000], reason: note);
    }
    expect(counted('Faturanızın son ödeme tarihi 30.12.2026. Fatura tutarı 1.045,20 TL.'), isEmpty);
    expect(counted('Kampanya başladı! 500 TL market harcamanıza hediye çeki.'), isEmpty);
  });

  test('gelen FAST sayılmaz, giden sayılır', () {
    expect(skips('A B hesabınıza 350,00 TL FAST yaptı.'), [SlipSkip.incoming]);
    expect(skips('A B adlı kişiden 350,00 TL FAST aldınız.'), [SlipSkip.incoming]);
    expect(counted('Hesabınızdan A B hesabına 350 TL FAST yapıldı.'), [35000]);
    expect(counted('ORNEK SIGORTA tarafından hesabınızdan 350 TL alındı.'), [35000]);
  });
}
