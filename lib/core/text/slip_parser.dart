import '../date/local_date.dart';
import '../money/money.dart';

/// Mesajda bulunan bir tutarın neden toplama girmediği.
enum SlipSkip {
  balance,
  points,
  tax,
  discount,
  refund,
  incoming,

  /// Alışverişi onaylama şifresi; harcama ayrıca bildirilir ya da hiç gerçekleşmez.
  password,

  /// Hatırlatma, kampanya ya da eski bir harcamanın taksitlendirilmesi.
  notSpent,
  installment,
  partOfTotal,
  repeated,
}

class SlipAmount {
  const SlipAmount(this.kurus, this.excerpt, this.skip);
  final int kurus;

  /// Tutarın geçtiği cümle parçası; kullanıcı tutarı bundan tanır.
  final String excerpt;

  /// `null` ise harcama sayılır.
  final SlipSkip? skip;
}

class SlipResult {
  const SlipResult(this.amounts, {this.date, this.hasForeign = false});
  final List<SlipAmount> amounts;

  /// Mesajlarda tek bir işlem günü geçiyorsa o gün.
  final LocalDate? date;

  /// Döviz tutarı var; toplama eklenmez.
  final bool hasForeign;
}

/// Banka mesajı ve dijital slip metninden harcama tutarlarını çıkarır. Mesaj
/// biçimleri bankadan bankaya değiştiği için kesin değildir: elenen tutarlar da
/// nedeniyle birlikte döner, son sözü kullanıcı söyler.
SlipResult parseSlip(String text, {required LocalDate today}) {
  final key = _key(text);
  final found = <_Hit>[];
  var foreign = false;
  var last = 0;
  for (final m in _number.allMatches(key)) {
    final before = key.substring(last, m.start), after = key.substring(m.end);
    if (_foreignAfter.hasMatch(after) || _foreignBefore.hasMatch(before)) {
      foreign = true;
      last = m.end + (_foreignAfter.firstMatch(after)?.end ?? 0);
      continue;
    }
    final unit = _liraAfter.firstMatch(after);
    final labelled = RegExp(r'[.,]\d\d$').hasMatch(m[0]!) && _amountLabel.hasMatch(before);
    if (unit == null && !_liraBefore.hasMatch(before) && !labelled) continue;
    final kurus = _kurus(m[0]!);
    last = m.end + (unit?.end ?? 0);
    if (kurus == null || kurus == 0) continue;
    found.add(_Hit(kurus, m.start, last));
  }

  for (var i = 0; i < found.length; i++) {
    _classify(key, found, i);
  }
  _dropParts(key, found);
  _dropRepeats(key, found);
  return SlipResult(
    [
      for (final h in found)
        SlipAmount(h.kurus, text.substring(h.from, h.to).replaceAll(RegExp(r'\s+'), ' ').trim(),
            h.skip),
    ],
    date: _date(key, found, today),
    hasForeign: foreign,
  );
}

class _Hit {
  _Hit(this.kurus, this.start, this.end);
  final int kurus;
  final int start, end;

  /// Alıntının sınırları.
  int from = 0, to = 0;
  bool total = false;

  /// Ödenen son tutar; ara toplamlardan üstündür.
  bool payable = false;

  /// "Tutar: 10 TL" gibi iki noktalı alan; cümle içindeki tutar değil.
  bool field = false;
  SlipSkip? skip;
}

/// Türkçe harfleri sadeleştirir; konumlar kaymasın diye uzunluk değişmez.
String _key(String s) {
  const from = 'ıİşŞçÇğĞüÜöÖâÂîÎûÛ\u00A0\u202F\r', to = 'iissccgguuooaaiiuu  \n';
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final p = from.indexOf(s[i]);
    final lower = p >= 0 ? to[p] : s[i].toLowerCase();
    out.write(lower.length == 1 ? lower : s[i]);
  }
  return out.toString();
}

final _number =
    RegExp(r'(?<![\d.,])(?:\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?)(?![.,]?\d)');
final _liraAfter = RegExp(r'^[ \t]*(?:₺|(?:tl|try)(?![a-z0-9])|lira)');
final _liraBefore = RegExp(r'(?:₺|(?<![a-z])(?:tl|try))[ \t]*[:=]?[ \t]*\*?$');
final _amountLabel = RegExp(r'(?:tutar|toplam)[a-z]*[ \t]*[:=]?[ \t]*\*?$');
final _foreignAfter = RegExp(r'^[ \t]*(?:[$€£]|(?:usd|eur|gbp|chf)(?![a-z])|dolar|euro|avro|sterlin)');
final _foreignBefore = RegExp(r'(?:[$€£]|(?<![a-z])(?:usd|eur|gbp|chf))[ \t]*$');

int? _kurus(String s) {
  final m = RegExp(r'^(.*?)(?:[.,](\d{1,2}))?$').firstMatch(s)!;
  return Money.parse('${m[1]!.replaceAll(RegExp('[.,]'), '')},${m[2] ?? '0'}');
}

// "Bakiyenizden 100 TL çekildi" bakiyeyi değil harcamayı bildirir.
final _skips = <SlipSkip, RegExp>{
  SlipSkip.tax: RegExp(r'\b(?:kdv|otv|vergi|matrah|ara ?toplam)'),
  SlipSkip.points: RegExp(r'(?:puan|\bchip|\bmil\b|\bkazan)'),
  SlipSkip.discount: RegExp(r'\b(?:indirim|iskonto)'),
  SlipSkip.balance: RegExp(
      r'\b(?:(?:limit|bakiye)(?![a-z]*[dt]en\b)|borc|ekstre|asgari|kalan\b|kullanilabilir)'),
};
final _spend = RegExp(
    r'\b(?:harca|alisveris|islem|ode[mn]|provizyon|cekil|cekim|tutar|toplam|satis|ucret|fatura)');

/// Tek başına bir harcamayı bildiren cümle; fiş kalemi değildir.
final _sentence = RegExp(r'\b(?:harca|alisveris|islem|cekil|provizyon|odeme[a-z]* yap)');
final _refund = RegExp(
    r'\b(?:iade|iptal (?:ed|ol)|iptali|redded|onaylanma|basarisiz|yetersiz|gerceklesme[md]|gerceklestirileme)');
final _incoming = RegExp(
    r'\bhesabiniza\b.*\b(?:gel|yat|aktar|gec|gonder)|\bgelen (?:eft|fast|havale|para)|\bmaas'
    r'|\bhesabiniza\b.*\b(?:fast|eft|havale)[a-z]* yap|\b(?:fast|eft|havale) aldiniz');

/// Kart borcu ödemesi; kartla yapılan harcama zaten gider yazıldığı için ikinci kez sayılmaz.
final _cardPayment = RegExp(
    r'\bkart(?:iniz)?a\b(?! ait)(?!.*\b(?:fatura|talimat)).*\bodeme|\bkart[a-z]* borc.*\bodeme');

/// Gerçekleşmiş harcama; aynı satırdaki kampanya ya da son ödeme notu bunu elemez.
final _done =
    RegExp(r'\b(?:harcama|alisveris|islem|odeme)[a-z]* (?:yapil(?:di|mis)|yaptiniz|gerceklesti)');

final _notSpent = RegExp(r'^\s*hatirlatma|\bson odeme tarih|\btaksitlendiril|\bve uzeri|\bkampanya');
final _password = RegExp(r'\bdogrulama kod|\bsifre(?:niz|si)?[ \t]*:?[ \t]*\d');
final _limitChange = RegExp(r'\blimit.*\b(?:yuksel|artir|artti|guncellen|dusur)');
final _payable = RegExp(r'\b(?:odenecek|odenen|genel ?toplam|dahil ?toplam|karttan cekilen)');

/// İşlemin tümünün iade, iptal ya da başarısız olduğunu bildiren slip satırı.
final _refundSlip = RegExp(
    r'^[ \t]*(?:(?:satis|islem)(?: ?(?:tipi|turu))?[ \t]*:?[ \t]*)?(?:(?:satis )?(?:iade|iptal)(?: edilmistir| edildi| sli[pb]i?)?|basarisiz|onaylanmadi|reddedildi|yetersiz (?:bakiye|limit))[ \t]*$',
    multiLine: true);

(int, int) _lineOf(String key, int at) {
  final to = key.indexOf('\n', at);
  return (key.lastIndexOf('\n', at) + 1, to < 0 ? key.length : to);
}

/// Boş satırlarla ayrılmış bölümün sırası.
int _blockOf(String key, int at) =>
    RegExp(r'\n[ \t]*\n\s*').allMatches(key.substring(0, at)).length;

SlipSkip? _firstSkip(String s, {bool latest = false}) {
  SlipSkip? best;
  var at = -1;
  for (final MapEntry(key: skip, value: re) in _skips.entries) {
    for (final m in re.allMatches(s)) {
      if (at < 0 || (latest ? m.start > at : m.start < at)) (best, at) = (skip, m.start);
    }
  }
  return best;
}

void _classify(String key, List<_Hit> hits, int i) {
  final h = hits[i];
  final prevEnd = i == 0 ? 0 : hits[i - 1].end;
  final nextStart = i + 1 == hits.length ? key.length : hits[i + 1].start;

  // Cümle: satır sonu ya da ardından boşluk gelen nokta.
  final ends = RegExp(r'\n|[.!?](?=\s|$)');
  final sentenceStart = ends.allMatches(key.substring(0, h.start)).lastOrNull?.end ?? 0;
  final sentenceEnd = ends.firstMatch(key.substring(h.end)) == null
      ? key.length
      : h.end + ends.firstMatch(key.substring(h.end))!.start;
  final sentence = key.substring(sentenceStart, sentenceEnd);

  var before = key.substring(prevEnd > sentenceStart ? prevEnd : sentenceStart, h.start);
  final after = key.substring(h.end, nextStart < sentenceEnd ? nextStart : sentenceEnd);
  h.from = h.start - before.length;
  h.to = h.end + after.length;

  // Etiketi bir üst satırda olan slipler: "Kalan limit\n12.000 TL".
  if (before.trim().isEmpty && prevEnd <= sentenceStart && sentenceStart > 0) {
    final head = key.substring(prevEnd, sentenceStart).trimRight();
    if (key[sentenceStart - 1] == '\n') {
      final from = head.lastIndexOf('\n') + 1;
      before = head.substring(from);
      if (before.isNotEmpty) h.from = prevEnd + from;
    }
  }

  before = before.split(RegExp('[,;]')).last;
  h
    ..payable = _payable.hasMatch(before)
    ..field = RegExp(r':[ \t]*(?:₺|tl|try)?[ \t]*\*?$').hasMatch(before);
  before = before.replaceAll(RegExp(r'\b(?:kdv|vergi[a-z]*) dahil'), '');
  final next = after.split(RegExp('[,;]')).first;
  h.total = h.payable || RegExp(r'\btoplam').hasMatch(before);

  final (lineStart, lineEnd) = _lineOf(key, h.start);
  final line = key.substring(lineStart, lineEnd);
  if (_password.hasMatch(line)) {
    h.skip = SlipSkip.password;
    return;
  }
  if (_notSpent.hasMatch(_done.hasMatch(sentence) ? sentence : line)) {
    h.skip = SlipSkip.notSpent;
    return;
  }
  if (_limitChange.hasMatch(sentence) || _cardPayment.hasMatch(sentence)) {
    h.skip = SlipSkip.balance;
    return;
  }

  if (_refund.hasMatch(sentence)) {
    h.skip = SlipSkip.refund;
    return;
  }
  if (_incoming.hasMatch(sentence)) {
    h.skip = SlipSkip.incoming;
    return;
  }
  final word = RegExp(r'([a-z]+)[ \t]*$').firstMatch(before)?[1] ?? '';
  final skipBefore = _firstSkip(before, latest: true);
  final isLabel = RegExp(r'[:=*][ \t]*(?:₺|tl|try)?[ \t]*\*?$').hasMatch(before) ||
      _spend.hasMatch(word) ||
      _firstSkip(word) != null;
  final spendAfter = _spend.firstMatch(next)?.start;
  if (skipBefore != null && (isLabel || spendAfter == null)) {
    h.skip = skipBefore;
    return;
  }
  if (!(isLabel && _spend.hasMatch(before))) {
    final cut = spendAfter == null ? next : next.substring(0, spendAfter);
    // "Bonus" kart adı da olabilir; yalnızca tutarın hemen ardındaysa puandır.
    h.skip = RegExp(r'^\s*bonus\b').hasMatch(next) ? SlipSkip.points : _firstSkip(cut);
    if (h.skip != null) return;
  }
  final sameSentence = i > 0 && hits[i - 1].start >= sentenceStart && hits[i - 1].skip == null;
  if (RegExp(r'\baylik|\btaksit tutar').hasMatch(before) ||
      sameSentence && RegExp(r'(?:taksit[a-z ]*:?|\d ?x) *$').hasMatch(before)) {
    h.skip = SlipSkip.installment;
  }
}

/// Fişte toplam satırı varsa kalemler ve ödeme satırı ayrıca sayılmaz. Boş satır
/// yeni bir fiş başlatır.
void _dropParts(String key, List<_Hit> hits) {
  final texts = key.split(RegExp(r'\n[ \t]*\n\s*'));
  final blocks = <int, List<_Hit>>{};
  for (final h in hits) {
    if (h.skip != null) continue;
    final block = _blockOf(key, h.start);
    if (_refundSlip.hasMatch(texts[block])) {
      h.skip = SlipSkip.refund;
      continue;
    }
    final (from, to) = _lineOf(key, h.start);
    if (!h.field && _sentence.hasMatch(key.substring(from, to))) continue;
    (blocks[block] ??= []).add(h);
  }
  var previous = <int>{};
  for (var i = 0; i < texts.length; i++) {
    final block = blocks[i] ?? const [];
    final payable = block.any((h) => h.payable);
    final kept = <int>{};
    if (block.any((h) => h.total)) {
      for (final h in block) {
        if (!(payable ? h.payable : h.total) || !kept.add(h.kurus)) h.skip = SlipSkip.partOfTotal;
      }
      // Boş satırla ayrılmış kalemler: tutarları bu bölümdeki bir satırla birebir tutar.
      final items = i == 0 ? null : blocks[i - 1];
      if (items != null && previous.isEmpty) {
        final sum = items.fold(0, (sum, h) => sum + h.kurus);
        if (hits.any((h) => h.kurus == sum && _blockOf(key, h.start) == i)) {
          for (final h in items) {
            h.skip = SlipSkip.partOfTotal;
          }
        }
      }
    } else if (block.length == 1 && previous.contains(block.single.kurus)) {
      // Kalemlerin altında, boş satırla ayrılmış kart ödemesi bölümü.
      block.single.skip = SlipSkip.partOfTotal;
    }
    previous = kept;
  }
}

/// Saatiyle birebir aynı satır, iki kez yapıştırılmış aynı mesajdır.
void _dropRepeats(String key, List<_Hit> hits) {
  final seen = <String, int>{};
  for (final h in hits) {
    final (from, to) = _lineOf(key, h.start);
    final line = key.substring(from, to).trim();
    if (!RegExp(r'\b\d{1,2}[:.]\d{2}\b').hasMatch(line)) continue;
    if (seen.putIfAbsent(line, () => from) != from) h.skip ??= SlipSkip.repeated;
  }
}

LocalDate? _date(String key, List<_Hit> hits, LocalDate today) {
  final days = <LocalDate>{};
  // Yalnızca sayılmayan tutar taşıyan satırın günü de sayılmaz.
  final lines = <int, bool>{};
  for (final h in hits) {
    lines.update(_lineOf(key, h.start).$1, (on) => on || h.skip == null,
        ifAbsent: () => h.skip == null);
  }
  for (final m in RegExp(r'(?<![\d./-])(\d{1,2})([./-])(\d{1,2})\2(\d{4}|\d{2})(?!\d)')
      .allMatches(key)) {
    if (lines[_lineOf(key, m.start).$1] == false) continue;
    final year = int.parse(m[4]!), month = int.parse(m[3]!), day = int.parse(m[1]!);
    final date = LocalDate(year < 100 ? 2000 + year : year, month, day);
    if (date.month != month || date.day != day) continue;
    if (date <= today && date.daysUntil(today) <= 366) days.add(date);
  }
  return days.length == 1 ? days.single : null;
}
