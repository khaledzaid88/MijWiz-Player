/// Arabic-aware matching: spelling normalisation plus Arabizi
/// ("3amr diab" → عمرو دياب) support through consonant skeletons.

final RegExp _tashkeel = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');
final RegExp _arabicChars = RegExp('[؀-ۿ]');
final RegExp _latinChars = RegExp('[a-zA-Z]');
final RegExp _spaces = RegExp(r'\s+');

const Map<String, String> _arabicDigits = {
  '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
  '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
};

/// Lower-cases, strips diacritics and tatweel and unifies letter variants.
String normalizeArabic(String input) {
  var s = input.toLowerCase().replaceAll(_tashkeel, '');
  final b = StringBuffer();
  for (final ch in s.split('')) {
    switch (ch) {
      case 'أ':
      case 'إ':
      case 'آ':
      case 'ٱ':
        b.write('ا');
        break;
      case 'ة':
        b.write('ه');
        break;
      case 'ى':
      case 'ئ':
        b.write('ي');
        break;
      case 'ؤ':
        b.write('و');
        break;
      default:
        b.write(_arabicDigits[ch] ?? ch);
    }
  }
  s = b.toString().replaceAll(_spaces, ' ').trim();
  return s;
}

bool isLatinQuery(String s) => _latinChars.hasMatch(s) && !_arabicChars.hasMatch(s);

const List<List<String>> _arabiziDigraphs = [
  ['sh', 'ش'], ['ch', 'ش'], ['kh', 'خ'], ['gh', 'غ'], ['th', 'ث'], ['dh', 'ذ'],
  ['ou', 'و'], ['oo', 'و'], ['ee', 'ي'], ['aa', 'ا'], ['ei', 'ي'], ['ai', 'ي'],
];

const Map<String, String> _arabiziChars = {
  '2': 'ا', '3': 'ع', '5': 'خ', '6': 'ط', '7': 'ح', '8': 'ق', '9': 'ص',
  'a': 'ا', 'b': 'ب', 'c': 'ك', 'd': 'د', 'e': 'ي', 'f': 'ف', 'g': 'ج',
  'h': 'ه', 'i': 'ي', 'j': 'ج', 'k': 'ك', 'l': 'ل', 'm': 'م', 'n': 'ن',
  'o': 'و', 'p': 'ب', 'q': 'ق', 'r': 'ر', 's': 'س', 't': 'ت', 'u': 'و',
  'v': 'ف', 'w': 'و', 'x': 'كس', 'y': 'ي', 'z': 'ز', ' ': ' ',
};

/// Rough conversion of Arabizi / transliterated text into Arabic letters.
String arabiziToArabic(String input) {
  var s = input.toLowerCase();
  for (final pair in _arabiziDigraphs) {
    s = s.replaceAll(pair[0], pair[1]);
  }
  final b = StringBuffer();
  for (final ch in s.split('')) {
    b.write(_arabiziChars[ch] ?? (_arabicChars.hasMatch(ch) ? ch : ''));
  }
  return b.toString();
}

const Map<String, String> _skeletonMap = {
  'ح': 'ه', 'ق': 'ك', 'ص': 'س', 'ض': 'د', 'ط': 'ت', 'ظ': 'ز', 'ذ': 'ز', 'ث': 'ت',
};
const Set<String> _skeletonDrop = {'ا', 'و', 'ي', 'ع', 'ء', ' '};

/// Consonant skeleton used for fuzzy matching across spellings.
String skeleton(String text) {
  var s = normalizeArabic(text);
  // Drop word-final ه (ة), which transliterations usually leave out.
  s = s.split(' ').map((w) {
    var word = w;
    if (word.length > 2 && word.endsWith('ه')) word = word.substring(0, word.length - 1);
    return word;
  }).join(' ');
  final b = StringBuffer();
  String last = '';
  for (final ch in s.split('')) {
    if (_skeletonDrop.contains(ch)) continue;
    final mapped = _skeletonMap[ch] ?? ch;
    if (mapped == last) continue;
    b.write(mapped);
    last = mapped;
  }
  return b.toString();
}

/// Higher is better; 0 means no match.
int matchScore(String query, String target) {
  final q = normalizeArabic(query);
  if (q.isEmpty) return 0;
  final t = normalizeArabic(target);
  if (t == q) return 100;
  if (t.startsWith(q)) return 85;
  if (t.contains(' $q')) return 75;
  if (t.contains(q)) return 60;
  final qs = skeleton(isLatinQuery(q) ? arabiziToArabic(q) : q);
  if (qs.length < 2) return 0;
  final ts = skeleton(t);
  if (ts.isEmpty) return 0;
  if (ts.startsWith(qs)) return 45;
  if (ts.contains(qs)) return 35;
  return 0;
}

/// Same as [matchScore], with the query and target already normalised and
/// reduced to skeletons (used to search the whole catalogue quickly).
int matchScorePrepared(String q, String qs, String t, String ts) {
  if (q.isEmpty) return 0;
  if (t == q) return 100;
  if (t.startsWith(q)) return 85;
  if (t.contains(' $q')) return 75;
  if (t.contains(q)) return 60;
  if (qs.length < 2 || ts.isEmpty) return 0;
  if (ts.startsWith(qs)) return 45;
  if (ts.contains(qs)) return 35;
  return 0;
}
