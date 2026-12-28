# Para Dengem

Android için gelir-gider takip uygulaması. Hesap açmadan ve internetsiz çalışır; veriler telefonda şifreli tutulur. Reklam ve izleme yoktur.

> **Durum: geliştirme aşamasında.** Ekranların tümü çalışır ve otomatik testlidir. Kayıt, transfer, kart borcu, bütçe, pasta grafik, tavsiyeler, bildirimler, yedek geri yükleme, mesajdan gider ekleme ve eski sürümün üzerine güncelleme Android 14 emülatöründe denendi. Bildirimler, parmak izi ve yedek geri yükleme henüz gerçek telefonda denenmedi. Google Play'de yayımlanmadı.

## 📥 İndir

[![APK indir](https://img.shields.io/github/v/release/brtoz/para-dengem?style=for-the-badge&logo=android&label=APK%20indir&color=e5484d)](https://github.com/brtoz/para-dengem/releases/latest/download/Para-Dengem.apk)

[**En son sürümü indir (APK)**](https://github.com/brtoz/para-dengem/releases/latest/download/Para-Dengem.apk) · [Tüm sürümler ve notları](https://github.com/brtoz/para-dengem/releases)

- Android 7.0 ve üzeri, 64 bit ARM telefonlar. Çok eski telefonlar için [32 bit APK](https://github.com/brtoz/para-dengem/releases/latest/download/Para-Dengem-32bit.apk).
- **Yalnızca APK yeterli:** hesap açmanız ya da internete bağlanmanız gerekmez.
- Kurulum adımları için: [Kurulum](#kurulum).
- Dosyaları yalnızca bu deponun Releases bölümünden indirin. Her sürümün altında dosyaların SHA-256 özeti ve imza sertifikasının parmak izi yazılıdır; başka yerlerden alınan kopyalara güvenmeyin.

## Özellikler

- Gelir, gider ve hesaplar arası transfer; arama, filtre ve geri alma
- Banka mesajı ya da dijital slip metni yapıştırarak gider ekleme: bir ya da birkaç mesajın toplamını hesaplar, SMS izni istemez, mesajı saklamaz
- Kredi kartı ekstresi, son ödeme günü ve taksitlerin dönemlere dağıtılması
- Aylık toplam ve kategori bütçeleri, %80 ve %100 uyarıları
- Otomatik ya da onaylı tekrarlayan işlemler
- Özet ekranında ayın harcama dağılımı: pasta grafik ve en büyük kategoriler
- Aylık ve yıllık raporlar: pasta grafikli kategori dağılımı, aylara göre gelir-gider karşılaştırması
- Kalan paraya göre tavsiyeler: ayrılabilecek birikim, günlük harcama sınırı, ödenecek kart borcu, artan kategoriler ve aşılan bütün bütçeler (telefonda hesaplanır, yatırım tavsiyesi değildir)
- PIN ve parmak izi/yüz kilidi, parolayla şifreli yedek, CSV dışa aktarma
- Günlük kayıt ve kart ödeme hatırlatmaları
- Açık ve koyu tema, büyük yazı desteği

## Ekran görüntüleri

<table>
  <tr>
    <td align="center"><img src="docs/ekran/ozet.png" width="200" alt="Özet ekranı"><br>Özet</td>
    <td align="center"><img src="docs/ekran/rapor.png" width="200" alt="Pasta grafik ekranı"><br>Pasta grafik</td>
    <td align="center"><img src="docs/ekran/tavsiyeler.png" width="200" alt="Tavsiyeler ekranı"><br>Tavsiyeler</td>
    <td align="center"><img src="docs/ekran/butce.png" width="200" alt="Bütçe ekranı"><br>Bütçe</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/ekran/kart.png" width="200" alt="Kredi kartı ekranı"><br>Kredi kartı</td>
    <td align="center"><img src="docs/ekran/islem.png" width="200" alt="İşlem ekleme ekranı"><br>İşlem ekleme</td>
    <td align="center"><img src="docs/ekran/hesaplar.png" width="200" alt="Hesaplar ekranı"><br>Hesaplar</td>
    <td align="center"><img src="docs/ekran/ozet_koyu.png" width="200" alt="Koyu tema ekranı"><br>Koyu tema</td>
  </tr>
</table>

Görüntülerdeki kayıtlar örnektir.

## Kurulum

1. [Para-Dengem.apk](https://github.com/brtoz/para-dengem/releases/latest/download/Para-Dengem.apk) dosyasını telefona indirin.
2. Dosyayı açın. Android sorarsa tarayıcınıza "bilinmeyen uygulama yükleme" izni verin.
3. Güncellerken eski sürümü kaldırmayın; yenisini üzerine kurunca kayıtlarınız kalır.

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

## Yeni sürüm yayımlama

`pubspec.yaml` içindeki `version` satırını artırıp (örneğin `0.2.2+4` → `0.2.3+5`) `main` dalına gönderin. GitHub Actions testleri çalıştırır, imzalı APK'ları derler ve [Releases](https://github.com/brtoz/para-dengem/releases) sayfasında yayımlar; README'deki rozet ve indirme bağlantısı kendiliğinden yeni sürüme geçer. `+` işaretinden sonraki sayı da her sürümde artmalıdır.

Bunun için depoda iki gizli değer gerekir (Settings → Secrets and variables → Actions):

| Ad | Değer |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | İmza anahtarı dosyasının base64 hâli |
| `ANDROID_KEYSTORE_PASSWORD` | Anahtar dosyasının parolası |

Bilgisayarda imzalı derlemek için `android/key.properties` dosyasına `storeFile`, `storePassword`, `keyAlias` (`para-dengem`) ve `keyPassword` yazın. Bu dosya yoksa derleme debug anahtarıyla imzalanır; böyle bir APK yayımlanan sürümün üzerine kurulamaz. Anahtar ve parola depoya eklenmez. Anahtar kaybolursa kurulu uygulamalar bir daha güncellenemez.
