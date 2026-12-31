/// Offline Urdu / Roman-Urdu voice-entry pipeline (blueprint section 7).
/// Speech-to-text is behind [SttEngine]; everything after transcription
/// (normalization, number parsing, intent, fuzzy matching, learning) is
/// pure Dart, fully offline and unit-tested.

abstract class SttEngine {
  Future<bool> get available;
  Future<String?> listenOnce(); // null = could not hear / not available
}

/// Graceful fallback when no on-device model is bundled: UI offers typing.
class UnavailableStt implements SttEngine {
  @override
  Future<bool> get available async => false;
  @override
  Future<String?> listenOnce() async => null;
}

String normalize(String s) {
  var t = s.toLowerCase().trim();
  const urduDigits = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(urduDigits[i], '$i');
  }
  t = t
      .replaceAll(RegExp(r'[ً-ٰٟ]'), '') // diacritics
      .replaceAll('ھ', 'h')
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  // Roman-Urdu spelling variants
  const variants = {
    'rupay': 'rupay', 'rupe': 'rupay', 'rupaye': 'rupay', 'rs': 'rupay',
    'udhar': 'udhaar', 'udhaar': 'udhaar', 'khaate': 'khata', 'khate': 'khata',
    'diye': 'diye', 'diya': 'diye', 'naqad': 'cash', 'nakad': 'cash',
  };
  return t.split(' ').map((w) => variants[w] ?? w).join(' ');
}

const _ones = {
  'aik': 1, 'ek': 1, 'do': 2, 'teen': 3, 'char': 4, 'chaar': 4, 'paanch': 5,
  'panch': 5, 'chhe': 6, 'chhay': 6, 'saat': 7, 'aath': 8, 'nau': 9,
  'das': 10, 'gyarah': 11, 'barah': 12, 'terah': 13, 'chaudah': 14,
  'pandrah': 15, 'solah': 16, 'satrah': 17, 'atharah': 18, 'unnees': 19,
  'bees': 20, 'ikkees': 21, 'baees': 22, 'tees': 30, 'chaalees': 40,
  'pachaas': 50, 'pachas': 50, 'saath': 60, 'sattar': 70, 'assi': 80,
  'nabbay': 90, 'nabbe': 90,
  // Urdu script
  'ایک': 1, 'دو': 2, 'تین': 3, 'چار': 4, 'پانچ': 5, 'چھ': 6, 'سات': 7,
  'آٹھ': 8, 'نو': 9, 'دس': 10, 'بیس': 20, 'تیس': 30, 'چالیس': 40,
  'پچاس': 50, 'ساٹھ': 60, 'ستر': 70, 'اسی': 80, 'نوے': 90,
};
const _scales = {
  'sau': 100, 'so': 100, 'hazar': 1000, 'hazaar': 1000, 'lakh': 100000,
  'سو': 100, 'ہزار': 1000, 'لاکھ': 100000,
};
const _fractions = {
  'dhai': 2.5, 'derh': 1.5, 'sawa': 1.25, 'paune': 0.75, 'aadha': 0.5,
  'ڈھائی': 2.5, 'ڈیڑھ': 1.5, 'سوا': 1.25, 'پونے': 0.75,
};

/// Parses Urdu/Roman number phrases: "paanch sau"=500, "dhai sau"=250,
/// "derh hazar"=1500, "sawa sau"=125, "paune do sau"=175,
/// "do hazar paanch sau"=2500, plain digits too. Returns null if none.
int? parseUrduNumber(String text) {
  final words = normalize(text).split(' ');
  // fraction + scale, or fraction + number + scale (paune do sau)
  for (var i = 0; i < words.length; i++) {
    final f = _fractions[words[i]];
    if (f == null) continue;
    if (i + 1 < words.length && _scales.containsKey(words[i + 1])) {
      return (f * _scales[words[i + 1]]!).round();
    }
    if (i + 2 < words.length &&
        _ones.containsKey(words[i + 1]) &&
        _scales.containsKey(words[i + 2])) {
      // paune do sau = (2 - 0.25) * 100 ; sawa do sau = 2.25*100
      final base = _ones[words[i + 1]]!.toDouble();
      final v = words[i] == 'paune' || words[i] == 'پونے'
          ? base - 0.25
          : base + (f - 1);
      return (v * _scales[words[i + 2]]!).round();
    }
    if (i + 1 < words.length && _ones.containsKey(words[i + 1])) {
      return (f * _ones[words[i + 1]]!).round();
    }
  }
  var total = 0, current = 0;
  var found = false;
  for (final w in words) {
    final digit = int.tryParse(w);
    if (digit != null) {
      current += digit;
      found = true;
    } else if (_ones.containsKey(w)) {
      current += _ones[w]!;
      found = true;
    } else if (_scales.containsKey(w)) {
      final scale = _scales[w]!;
      if (scale >= 1000) {
        total += (current == 0 ? 1 : current) * scale;
        current = 0;
      } else {
        current = (current == 0 ? 1 : current) * scale;
      }
      found = true;
    }
  }
  return found ? total + current : null;
}

enum VoiceIntent { creditSale, cashSale, payment, expense, stockQuery, unknown }

VoiceIntent detectIntent(String text) {
  final t = normalize(text);
  bool has(List<String> ks) => ks.any(t.contains);
  if (has(['kitna bacha', 'stock kitna', 'کتنا بچا'])) return VoiceIntent.stockQuery;
  if (has(['kharcha', 'خرچہ', 'خرچ'])) return VoiceIntent.expense;
  if (has(['diye', 'wapas kiye', 'jama', 'دیے', 'جمع'])) return VoiceIntent.payment;
  if (has(['udhaar', 'khata', 'likh do', 'ادھار', 'کھاتے'])) {
    return VoiceIntent.creditSale;
  }
  if (has(['cash', 'naqad', 'نقد'])) return VoiceIntent.cashSale;
  if (has(['liya', 'le gaya', 'khareeda', 'لیا'])) return VoiceIntent.creditSale;
  return VoiceIntent.unknown;
}

int _lev(String a, String b) {
  final m = List.generate(a.length + 1, (i) => List.filled(b.length + 1, 0));
  for (var i = 0; i <= a.length; i++) m[i][0] = i;
  for (var j = 0; j <= b.length; j++) m[0][j] = j;
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      m[i][j] = [m[i - 1][j] + 1, m[i][j - 1] + 1, m[i - 1][j - 1] + cost]
          .reduce((x, y) => x < y ? x : y);
    }
  }
  return m[a.length][b.length];
}

/// 0..1 similarity, tolerant of Roman-Urdu spelling differences.
double similarity(String a, String b) {
  a = normalize(a);
  b = normalize(b);
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  if (a.contains(b) || b.contains(a)) return 0.9;
  final d = _lev(a, b);
  final maxLen = a.length > b.length ? a.length : b.length;
  return 1 - d / maxLen;
}

class Match<T> {
  final T value;
  final double score;
  const Match(this.value, this.score);
}

/// Top-3 fuzzy matches of any word/phrase in [text] against [names].
List<Match<int>> fuzzyMatch(String text, List<String> names,
    {Map<String, int> learnedAliases = const {}}) {
  final words = normalize(text).split(' ');
  final phrases = <String>{...words};
  for (var i = 0; i + 1 < words.length; i++) {
    phrases.add('${words[i]} ${words[i + 1]}');
  }
  final scored = <Match<int>>[];
  for (var i = 0; i < names.length; i++) {
    var best = 0.0;
    for (final ph in phrases) {
      final s = similarity(ph, names[i]);
      if (s > best) best = s;
    }
    // learned alias boost
    for (final e in learnedAliases.entries) {
      if (e.value == i && phrases.contains(normalize(e.key))) best = 1;
    }
    if (best >= 0.55) scored.add(Match(i, best));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));
  return scored.take(3).toList();
}

class VoiceDraft {
  final String heard;
  final VoiceIntent intent;
  final int? amountRupees;
  final int? itemIndex;
  final int? customerIndex;
  final double confidence; // 0..1
  const VoiceDraft(this.heard, this.intent, this.amountRupees, this.itemIndex,
      this.customerIndex, this.confidence);
  bool get needsChoice => confidence < 0.75;
}

/// Full pipeline: heard text -> draft for the confirmation card.
/// Never auto-saves; UI must confirm (blueprint principle 3).
VoiceDraft parseVoice(String heard, List<String> itemNames,
    List<String> customerNames,
    {Map<String, int> itemAliases = const {},
    Map<String, int> customerAliases = const {}}) {
  final intent = detectIntent(heard);
  final amount = parseUrduNumber(heard);
  final items = fuzzyMatch(heard, itemNames, learnedAliases: itemAliases);
  final custs =
      fuzzyMatch(heard, customerNames, learnedAliases: customerAliases);
  var conf = 0.0;
  if (intent != VoiceIntent.unknown) conf += 0.35;
  if (amount != null) conf += 0.3;
  if (items.isNotEmpty) conf += 0.2 * items.first.score;
  if (custs.isNotEmpty) conf += 0.15 * custs.first.score;
  return VoiceDraft(
    heard,
    intent,
    amount,
    items.isEmpty ? null : items.first.value,
    custs.isEmpty ? null : custs.first.value,
    conf.clamp(0, 1),
  );
}
