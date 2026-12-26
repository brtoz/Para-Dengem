# Para-Dengem

Türkiye'deki kredi kartı ekstresi ve taksit düzenine göre çalışan, Android için gelir-gider takip uygulaması. Hesap açmadan ve internetsiz çalışır; veriler telefonda şifreli tutulur. Reklam ve izleme yoktur.

> **Durum: geliştirme aşamasında.** İş kuralları, şifreli veritabanı ve yedekleme hazır ve testli. Ekranlar geliştiriliyor; şu an uygulamada yer tutucu olarak görünürler. Uygulamanın çalışma adı "Kese"dir.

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
| `lib/features/` | Ekranlar |
| `test/` | Birim, widget ve ekran görüntüsü testleri |

## Yayın imzası

`android/key.properties` yoksa yayın derlemesi debug anahtarıyla imzalanır ve Google Play'e yüklenemez. Dosya şu alanları içerir ve depoya eklenmez: `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.
