/// Türkçe büyük/küçük harf ve sıralama kuralları (§6.8).
abstract final class Turkish {
  static String lower(String s) =>
      s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

  static String upper(String s) =>
      s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

  /// Arama anahtarı. "IKEA", "İKEA", "ikea" birbirini bulsun diye ı/i birleştirilir.
  static String fold(String s) => lower(s).replaceAll('ı', 'i').trim();

  static const _alphabet = 'abcçdefgğhıijklmnoöpqrsştuüvwxyz';

  /// Türkçe alfabeye göre karşılaştırma.
  static int compare(String a, String b) {
    final x = lower(a).replaceAll('â', 'a').replaceAll('î', 'i').replaceAll('û', 'u');
    final y = lower(b).replaceAll('â', 'a').replaceAll('î', 'i').replaceAll('û', 'u');
    for (var i = 0; i < x.length && i < y.length; i++) {
      final c = _rank(x, i).compareTo(_rank(y, i));
      if (c != 0) return c;
    }
    return x.length.compareTo(y.length);
  }

  static int _rank(String s, int i) {
    final p = _alphabet.indexOf(s[i]);
    // Harf olmayanlar (rakam, boşluk) harflerden önce, kendi kod sırasıyla.
    if (p >= 0) return 0x20000 + p;
    final code = s.codeUnitAt(i);
    return code < 0x80 ? code : 0x30000 + code;
  }
}
