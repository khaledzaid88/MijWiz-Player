import 'dart:math';

import '../catalog/catalog_store.dart';
import '../data/arabic_search.dart';
import '../data/models.dart';
import 'import_sources.dart';

/// How sure we are that an imported song is the one we found.
enum MatchStatus { sure, likely, none }

class TrackMatch {
  TrackMatch(this.track, this.status, this.candidates)
      : chosen = status == MatchStatus.none || candidates.isEmpty ? null : candidates.first,
        include = status != MatchStatus.none && candidates.isNotEmpty;

  final ImportedTrack track;
  MatchStatus status;
  List<Song> candidates;
  Song? chosen;
  bool include;

  /// You picked the song yourself.
  bool confirmed = false;

  bool get needsReview => !confirmed && status != MatchStatus.sure;
}

class _SingerKey {
  _SingerKey(this.id, this.norm, this.skels, this.latin);
  final String id;
  final String norm;
  final List<String> skels;
  final String? latin;
}

class _Scored {
  _Scored(this.song, this.title, this.singer) : score = 0.45 * singer + 0.55 * title;
  final Song song;
  final double title;
  final double singer;
  final double score;
}

class _Hyp {
  const _Hyp(this.title, this.artist);
  final String title;
  final String? artist;
}

/// Finds imported songs (title + singer, in Arabic or Latin letters) in the
/// MijWiz catalogue.
class TrackMatcher {
  TrackMatcher(this.catalog) {
    for (final s in catalog.singers.values) {
      final parts = s.name.split(' - ');
      final base = parts.first;
      final nb = normalizeArabic(base);
      if (nb.isEmpty) continue;
      final skels = <String>{_skel(base)};
      for (final p in const ['الشاب ', 'شاب ', 'الفنان ', 'الفنانه ', 'المطرب ', 'المطربه ']) {
        if (nb.startsWith(p)) skels.add(_skel(nb.substring(p.length)));
      }
      final latin = parts.length > 1 ? parts.sublist(1).join(' ').toLowerCase().trim() : null;
      _keys.add(_SingerKey(s.id, nb, skels.where((k) => k.isNotEmpty).toList(), latin));
    }
  }

  final CatalogStore catalog;
  final List<_SingerKey> _keys = [];

  TrackMatch match(ImportedTrack t) {
    final hyps = <_Hyp>[];
    final p = t.parts.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (p.isEmpty) return TrackMatch(t, MatchStatus.none, const []);
    if (p.length == 1) {
      hyps.add(_Hyp(p.first, null));
    } else if (t.ordered) {
      hyps.add(_Hyp(p[0], p[1]));
    } else {
      for (var i = 0; i + 1 < p.length; i++) {
        hyps
          ..add(_Hyp(p[i], p[i + 1]))
          ..add(_Hyp(p[i + 1], p[i]));
      }
    }

    List<_Scored> best = const [];
    _Hyp? bestHyp;
    for (final h in hyps) {
      final r = _score(h);
      if (r.isNotEmpty && (best.isEmpty || r.first.score > best.first.score)) {
        best = r;
        bestHyp = h;
      }
    }
    if (best.isEmpty || bestHyp == null) return TrackMatch(t, MatchStatus.none, const []);
    final status = _status(best.first, bestHyp);
    return TrackMatch(t, status, best.take(6).map((e) => e.song).toList());
  }

  List<_Scored> _score(_Hyp h) {
    final ct = cleanTitle(h.title);
    if (ct.isEmpty) return const [];
    final byId = <String, _Scored>{};
    void add(_Scored s) {
      final old = byId[s.song.id];
      if (old == null || s.score > old.score) byId[s.song.id] = s;
    }

    if (h.artist != null) {
      for (final c in _singerCandidates(h.artist!)) {
        for (final song in catalog.songsOfSinger(c.key)) {
          add(_Scored(song, _titleSim(ct, song.title), c.value));
        }
      }
    }
    final top = byId.values.fold<double>(0, (m, s) => max(m, s.score));
    if (top < 0.8) {
      // The singer may be spelled very differently: look the title up alone.
      for (final song in catalog.search(ct, limit: 40)) {
        if (byId.containsKey(song.id)) continue;
        final sr = h.artist == null ? 0.0 : _nameSim(h.artist!, song.singer);
        add(_Scored(song, _titleSim(ct, song.title), sr));
      }
    }
    final list = byId.values.where((s) => s.title >= 0.4).toList()
      ..sort((a, b) {
        final c = b.score.compareTo(a.score);
        if (c != 0) return c;
        final f = _sim(ct, b.song.title).compareTo(_sim(ct, a.song.title));
        if (f != 0) return f;
        return (b.song.listens ?? 0).compareTo(a.song.listens ?? 0);
      });
    return list;
  }

  MatchStatus _status(_Scored s, _Hyp h) {
    final ct = cleanTitle(h.title);
    final ml = min(_skel(ct).length, _skel(s.song.title.split(' - ').first).length);
    if (s.title >= 0.9 && s.singer >= 0.8 && (ml > 3 || s.title == 1)) return MatchStatus.sure;
    if (s.score >= 0.7 && s.singer >= 0.7 && s.title >= (ml <= 5 ? 0.85 : 0.72)) return MatchStatus.likely;
    if (s.title >= 0.95 && ml >= 5 && s.singer >= 0.5) return MatchStatus.likely;
    if (h.artist == null && s.title >= 0.95 && ml >= 4) return MatchStatus.likely;
    return MatchStatus.none;
  }

  /// Catalogue singers whose name looks like [artist] (which may list several).
  List<MapEntry<String, double>> _singerCandidates(String artist) {
    final out = <String, double>{};
    for (final part in splitArtists(artist)) {
      final ps = _skel(part);
      final pn = normalizeArabic(part);
      final pl = part.toLowerCase().trim();
      for (final k in _keys) {
        double r;
        if (pn == k.norm || (k.latin != null && pl == k.latin)) {
          r = 1;
        } else {
          r = 0;
          for (final s in k.skels) {
            r = max(r, _ratio(ps, s));
          }
        }
        if (r >= 0.72 && r > (out[k.id] ?? 0)) out[k.id] = r;
      }
    }
    final list = out.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return list.take(6).toList();
  }

  double _nameSim(String artist, String singer) {
    final parts = singer.split(' - ');
    var best = 0.0;
    for (final a in splitArtists(artist)) {
      best = max(best, _sim(a, parts.first));
      if (parts.length > 1 && a.toLowerCase().trim() == parts.sublist(1).join(' ').toLowerCase().trim()) best = 1;
    }
    return best;
  }

  /// Compares an imported title with a catalogue title, which may carry
  /// extras after " - " (film, remix, a Latin spelling…).
  double _titleSim(String ct, String title) {
    var best = _sim(ct, title);
    for (final seg in title.split(' - ')) {
      if (best >= 1) break;
      best = max(best, _sim(ct, seg));
    }
    return best;
  }
}

// ---------------------------------------------------------------- text helpers

final RegExp _arLetters = RegExp('[؀-ۿ]');
final RegExp _latLetters = RegExp('[a-zA-Z]');
final RegExp _wordSplit = RegExp('[^a-z0-9؀-ۿ]+');
final RegExp _digitsOnly = RegExp(r'^\d+$');

final RegExp _artistSplit =
    RegExp(r'\s*(?:,|&|،|\+|\bx\b|\bfeat\.?|\bft\.?|\bfeaturing\b|\bwith\b|\s+و\s+|\s+مع\s+)\s*', caseSensitive: false);

List<String> splitArtists(String artist) =>
    artist.split(_artistSplit).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

final RegExp _brackets = RegExp(r'\s*[\(\[].*?[\)\]]\s*');
final RegExp _featTail = RegExp(r'\s+(?:feat\.?|ft\.?|featuring)\s+.*$', caseSensitive: false);
final RegExp _versionTail =
    RegExp(r'\s+[-–]\s+(?:remaster\w*|live|remix|from|radio|edit|version|mix|official|lyric\w*|audio|video)\b.*$', caseSensitive: false);

/// Drops "(Official Video)", "feat. …", "- Remastered" and similar extras.
String cleanTitle(String t) {
  var s = t.replaceAll(_brackets, ' ');
  s = s.replaceAll(_featTail, '');
  s = s.replaceAll(_versionTail, '');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.isEmpty ? t.trim() : s;
}

bool _isLatin(String s) => _latLetters.hasMatch(s) && !_arLetters.hasMatch(s);

const List<List<String>> _digraphs = [
  ['sh', 'ش'], ['ch', 'ش'], ['kh', 'خ'], ['gh', 'غ'], ['th', 'ث'], ['dh', 'ذ'], ['ph', 'ف'],
  ['ce', 'سي'], ['ci', 'سي'], ['cy', 'سي'],
  ['ou', 'و'], ['oo', 'و'], ['ee', 'ي'], ['aa', 'ا'], ['ei', 'ي'], ['ai', 'ي'],
];

const Map<String, String> _chars = {
  '2': 'ا', '3': 'ع', '5': 'خ', '6': 'ط', '7': 'ح', '8': 'ق', '9': 'ص',
  'a': 'ا', 'b': 'ب', 'c': 'ك', 'd': 'د', 'e': 'ي', 'f': 'ف', 'g': 'ج',
  'h': 'ه', 'i': 'ي', 'j': 'ج', 'k': 'ك', 'l': 'ل', 'm': 'م', 'n': 'ن',
  'o': 'و', 'p': 'ب', 'q': 'ق', 'r': 'ر', 's': 'س', 't': 'ت', 'u': 'و',
  'v': 'ف', 'w': 'و', 'x': 'كس', 'y': 'ي', 'z': 'ز',
};

/// Latin spelling → Arabic letters. Numbers that stand alone ("3 دقات")
/// stay numbers; digits inside words are Arabizi letters ("lm3allem").
String _toArabic(String input) {
  final out = <String>[];
  for (final w in input.toLowerCase().split(_wordSplit)) {
    if (w.isEmpty) continue;
    if (_digitsOnly.hasMatch(w)) {
      out.add(w);
      continue;
    }
    var s = w;
    for (final p in _digraphs) {
      s = s.replaceAll(p[0], p[1]);
    }
    final b = StringBuffer();
    for (final ch in s.split('')) {
      b.write(_chars[ch] ?? (_arLetters.hasMatch(ch) ? ch : ''));
    }
    out.add(b.toString());
  }
  return out.join(' ');
}

const Map<String, String> _skMap = {
  'ح': 'ه', 'ق': 'ك', 'ص': 'س', 'ض': 'د', 'ط': 'ت', 'ظ': 'ز', 'ذ': 'ز', 'ث': 'ت', 'غ': 'ج', 'خ': 'ك',
};
const Set<String> _skDrop = {'ا', 'و', 'ي', 'ع', 'ء', ' '};

String _skel(String text) {
  var s = normalizeArabic(_isLatin(text) ? _toArabic(text) : text);
  s = s.split(' ').map((w) => w.length > 2 && w.endsWith('ه') ? w.substring(0, w.length - 1) : w).join(' ');
  final b = StringBuffer();
  var last = '';
  for (final ch in s.split('')) {
    if (_skDrop.contains(ch)) continue;
    final m = _skMap[ch] ?? ch;
    if (m == last) continue;
    b.write(m);
    last = m;
  }
  return b.toString();
}

/// Spelling with vowels kept, for very short titles where the consonants
/// alone say too little.
String _loose(String text) {
  var s = normalizeArabic(_isLatin(text) ? _toArabic(text) : text).replaceAll(RegExp('[\\sعء]'), '');
  while (s.length > 2 && (s.endsWith('ا') || s.endsWith('ه'))) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

int _lev(String a, String b) {
  if (a == b) return 0;
  final x = a.codeUnits, y = b.codeUnits;
  var prev = List<int>.generate(y.length + 1, (i) => i);
  for (var i = 1; i <= x.length; i++) {
    final cur = List<int>.filled(y.length + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= y.length; j++) {
      cur[j] = min(min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[y.length];
}

double _ratio(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  var r = 1 - _lev(a, b) / max(a.length, b.length);
  final s = a.length <= b.length ? a : b;
  final l = a.length <= b.length ? b : a;
  if (s.length >= 4 && s.length >= 0.6 * l.length && l.contains(s)) r = max(r, 0.86);
  return r;
}

double _sim(String a, String b) {
  final na = normalizeArabic(a), nb = normalizeArabic(b);
  if (na.isNotEmpty && na == nb) return 1;
  final sa = _skel(a), sb = _skel(b);
  var r = _ratio(sa, sb);
  if (min(sa.length, sb.length) <= 3) r = min(r, _ratio(_loose(a), _loose(b)));
  return r;
}
