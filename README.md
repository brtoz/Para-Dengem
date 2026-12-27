# Para Dengem

Android için gelir-gider takip uygulaması. Hesap açmadan ve internetsiz çalışır; veriler telefonda şifreli tutulur. Reklam ve izleme yoktur.

> **Durum: 0.2.1, geliştirme aşamasında.** Ekranların tümü çalışır ve otomatik testlidir. Kayıt, transfer, kart borcu, bütçe, pasta grafik, tavsiyeler ve eski sürümün üzerine güncelleme Android 14 emülatöründe denendi. Bildirimler, parmak izi ve yedek geri yükleme henüz gerçek telefonda denenmedi. Google Play'de yayımlanmadı.

## Özellikler

- Gelir, gider ve hesaplar arası transfer; arama, filtre ve geri alma
- Kredi kartı ekstresi, son ödeme günü ve taksitlerin dönemlere dağıtılması
- Aylık toplam ve kategori bütçeleri, %80 ve %100 uyarıları
- Otomatik ya da onaylı tekrarlayan işlemler
- Aylık ve yıllık raporlar: pasta grafikli kategori dağılımı, aylara göre gelir-gider karşılaştırması
- Kalan paraya göre tavsiyeler: ayrılabilecek birikim, günlük harcama sınırı, ödenecek kart borcu, artan kategoriler ve aşılan bütün bütçeler (telefonda hesaplanır, yatırım tavsiyesi değildir)
- PIN ve parmak izi/yüz kilidi, parolayla şifreli yedek, CSV dışa aktarma
- Günlük kayıt ve kart ödeme hatırlatmaları
- Açık ve koyu tema, büyük yazı desteği

## Geliştirme

Gerekenler: Flutter 3.50.4 veya üstü, Android SDK (platform 37; hedef sürüm API 36), JDK 17+.

```bash
flutter pub get
```

```bash
flutter gen-l10n
```

```bash
flutter test
```

```bash
flutter run
```

Telefona kurulacak APK'lar `build/app/outputs/flutter-apk/` klasörüne çıkar:

```bash
flutter build apk --release --split-per-abi
```

`lib/data/db/tables.dart` değişirse Drift kodunu yeniden üretin:

```bash
dart run build_runner build
```

## Yapı

| Klasör | İçerik |
|---|---|
| `lib/core/` | Para (tamsayı kuruş), tarih, ekstre dönemi, tekrarlama, Türkçe metin kuralları |
| `lib/data/db/` | Drift şeması ve şifreli bağlantı (SQLite3MultipleCiphers, SQLCipher uyumlu AES-256) |
| `lib/data/repositories/` | İş kuralları: hesap, işlem, taksit, tekrarlayan, bütçe, rapor |
| `lib/data/vault/`, `lib/data/backup/` | Cihaz anahtarı, şifreli `.yedek` dosyası, CSV |
| `lib/app/` | Tema, yönlendirme, ortak bileşenler |
| `lib/features/` | Ekranlar; tavsiye kuralları `reports/month_advice.dart` içinde |
| `lib/l10n/` | Arayüz metinleri (Türkçe) |
| `test/` | Birim, widget ve ekran görüntüsü testleri |

## Yayın imzası

`android/key.properties` yoksa yayın derlemesi debug anahtarıyla imzalanır ve Google Play'e yüklenemez. Dosya şu alanları içerir ve depoya eklenmez: `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.
