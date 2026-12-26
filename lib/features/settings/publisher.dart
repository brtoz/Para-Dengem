/// Gizlilik metnindeki veri sorumlusu bilgileri. Köşeli parantezli iki değer yer
/// tutucudur: yayından önce gerçek ad ve adresle değiştirilmeli, metnin tamamı
/// hukukçu onayından geçmelidir.
abstract final class Publisher {
  static const name = '[Yayıncı adı]';
  static const email = '[iletişim e-postası]';

  /// Gizlilik metni değiştikçe güncellenir.
  static const privacyUpdated = '26.12.2026';
}
