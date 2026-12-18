import 'dart:math';

import '../data/arabic_search.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import 'catalog_store.dart';
import 'taxonomy.dart';

/// A ready list made from your taste (a mix, the weekly list, the daylist…).
class MadeList {
  MadeList({required this.id, required this.title, required this.subtitle, required this.songs, this.tag});

  final String id;
  final String title;
  final String subtitle;
  final List<Song> songs;

  /// The category it's built around (for its colour and icon), if any.
  final String? tag;
}

/// Lists MijWiz makes for you from what you like and play: daily mixes, the
/// week's discoveries, a list for this time of day, lists from a description,
/// smart-shuffle picks and new songs from singers you follow. Everything is
/// worked out on the phone from the catalogue; nothing is sent anywhere.
class Discovery {
  Discovery(this.catalog, this.library);

  final CatalogStore catalog;
  final LibraryStore library;

  static int _dayKey(DateTime d) => d.year * 400 + d.month * 32 + d.day;

  /// The week starts on Friday, like the catalogue update.
  static int _weekKey(DateTime d) {
    final friday = d.subtract(Duration(days: (d.weekday - DateTime.friday) % 7));
    return _dayKey(DateTime(friday.year, friday.month, friday.day));
  }

  bool _ok(Song s) => !library.isSuppressed(s);

  /// Your taste as tag weights: liked songs count most, then play counts,
  /// then recent listening. Playlists you excluded don't count.
  Map<String, double> taste({Map<String, int>? only}) {
    final w = <String, double>{};
    void add(String id, double weight) {
      for (final t in catalog.tagsOfId(id)) {
        if (t.startsWith('c:')) continue;
        w[t] = (w[t] ?? 0) + weight;
      }
    }

    if (only != null) {
      only.forEach((id, n) => add(id, 1.0 + log(1 + n)));
      return w;
    }
    for (final s in library.liked.take(400)) {
      add(s.id, 3);
    }
    library.playCounts.forEach((id, n) => add(id, log(1 + n)));
    for (final s in library.recent.take(60)) {
      add(s.id, 1);
    }
    return w;
  }

  Set<String> get _known => {
        ...library.liked.map((s) => s.id),
        ...library.playCounts.keys,
        ...library.recent.map((s) => s.id),
      };

  double _score(Song s, Map<String, double> taste, double total) {
    var v = 0.0;
    for (final t in catalog.tagsOfId(s.id)) {
      v += taste[t] ?? 0;
    }
    return (total <= 0 ? 0 : v / total) * 3 + log(1 + (s.listens ?? 0)) / 14;
  }

  /// At most [perSinger] songs by one singer, never two in a row.
  List<Song> _vary(List<Song> picks, int count, {int perSinger = 3}) {
    final out = <Song>[];
    final per = <String, int>{};
    final waiting = List.of(picks);
    String key(Song s) => s.singerId ?? s.singer;
    while (waiting.isNotEmpty && out.length < count) {
      var i = waiting.indexWhere(
          (s) => (per[key(s)] ?? 0) < perSinger && (out.isEmpty || key(out.last) != key(s)));
      // Only one singer left (a list of one singer's songs): allow it twice in a row.
      if (i < 0) i = waiting.indexWhere((s) => (per[key(s)] ?? 0) < perSinger);
      if (i < 0) break;
      final s = waiting.removeAt(i);
      per[key(s)] = (per[key(s)] ?? 0) + 1;
      out.add(s);
    }
    return out;
  }

  // ---------------------------------------------------------------- daily mixes

  /// Up to six mixes for today, each around one of your main tastes: about
  /// 40% songs you already love, the rest close to them. New every day.
  List<MadeList> dailyMixes({DateTime? now}) {
    if (!catalog.ready) return const [];
    final day = now ?? DateTime.now();
    final w = taste();
    final ranked = w.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    // Styles and moods first; a region or an era when there's room.
    final picks = <String>[];
    for (final dims in const [
      ['s', 'm'],
      ['r', 'e'],
    ]) {
      for (final e in ranked) {
        if (picks.length >= 6) break;
        if (!dims.contains(e.key[0]) || picks.contains(e.key)) continue;
        if (catalog.countFor(e.key) < 30) continue;
        picks.add(e.key);
      }
    }
    if (picks.isEmpty) picks.addAll(const ['m:sahra', 's:tarab', 'm:calm', 'm:romantic']);
    final known = _known;
    final total = w.values.fold<double>(0, (a, b) => a + b);
    final out = <MadeList>[];
    for (final tag in picks.take(6)) {
      final rnd = Random(_dayKey(day) * 31 + tag.hashCode);
      final pool = catalog.songsInTag(tag).where(_ok).toList();
      final familiar = pool.where((s) => known.contains(s.id)).toList()..shuffle(rnd);
      final fresh = pool.where((s) => !known.contains(s.id)).toList()
        ..sort((a, b) => _score(b, w, total).compareTo(_score(a, w, total)));
      final top = fresh.take(160).toList()..shuffle(rnd);
      final songs = _vary([...familiar.take(16), ...top.take(60)]..shuffle(rnd), 40);
      if (songs.length < 12) continue;
      final c = categoryByTag(tag);
      final names = <String>[];
      for (final s in songs) {
        final n = s.singer.split(' - ').first;
        if (!names.contains(n)) names.add(n);
        if (names.length == 3) break;
      }
      out.add(MadeList(
        id: 'mix:$tag',
        title: 'ميكس ${c?.nameAr ?? tag}',
        subtitle: '${names.join('، ')} وغيرهم',
        songs: songs,
        tag: tag,
      ));
    }
    return out;
  }

  // ---------------------------------------------------------------- weekly

  /// 30 songs you've never played, close to your taste. New every Friday.
  MadeList? weekly({DateTime? now}) {
    if (!catalog.ready) return null;
    final w = taste();
    if (w.isEmpty) return null;
    final rnd = Random(_weekKey(now ?? DateTime.now()));
    final total = w.values.fold<double>(0, (a, b) => a + b);
    final known = _known;
    final top = w.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final pool = <String, Song>{};
    for (final e in top.take(8)) {
      for (final s in catalog.songsInTag(e.key)) {
        if (!known.contains(s.id) && _ok(s)) pool[s.id] = s;
      }
    }
    final ranked = pool.values.toList()..sort((a, b) => _score(b, w, total).compareTo(_score(a, w, total)));
    final best = ranked.take(240).toList()..shuffle(rnd);
    final songs = _vary(best, 30, perSinger: 2);
    if (songs.length < 10) return null;
    return MadeList(id: 'weekly', title: 'اكتشافات الأسبوع', subtitle: 'أغانٍ ما سمعتها، قريبة من ذوقك', songs: songs);
  }

  // ---------------------------------------------------------------- daylist

  static const _slotNames = ['صباحك', 'ظهريتك', 'عصريتك', 'ليلتك', 'سهرتك'];
  static const _slotMoods = [
    ['m:calm', 'm:romantic'],
    ['m:drive', 'm:party', 's:pop'],
    ['s:tarab', 'e:golden', 'm:calm'],
    ['m:romantic', 'm:sahra', 's:tarab'],
    ['m:sahra', 'm:sad', 'c:long'],
  ];

  /// A list for this part of the day: what you usually play at this hour, or
  /// moods that suit it. Changes through the day.
  MadeList? daylist({DateTime? now}) {
    if (!catalog.ready) return null;
    final t = now ?? DateTime.now();
    final slot = LibraryStore.slotOf(t);
    final plays = library.slotPlays[slot] ?? const <String, int>{};
    final rnd = Random(_dayKey(t) * 7 + slot);
    Map<String, double> w;
    if (plays.length >= 8) {
      w = taste(only: plays);
    } else {
      w = {for (final m in _slotMoods[slot]) m: 3.0};
      // Blend in your general taste a little.
      taste().forEach((k, v) => w[k] = (w[k] ?? 0) + v * 0.15);
    }
    final total = w.values.fold<double>(0, (a, b) => a + b);
    final top = w.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final pool = <String, Song>{};
    for (final e in top.take(4)) {
      for (final s in catalog.songsInTag(e.key)) {
        if (_ok(s)) pool[s.id] = s;
      }
    }
    final yours = [for (final id in plays.keys) catalog.songById(id)].whereType<Song>().where(_ok).toList()..shuffle(rnd);
    final ranked = pool.values.toList()..sort((a, b) => _score(b, w, total).compareTo(_score(a, w, total)));
    final best = ranked.take(150).toList()..shuffle(rnd);
    final songs = _vary([...yours.take(12), ...best]..shuffle(rnd), 35);
    if (songs.length < 10) return null;
    final words = [for (final e in top.take(2)) categoryByTag(e.key)?.nameAr].whereType<String>().join(' و');
    return MadeList(
      id: 'daylist:$slot',
      title: 'قائمة ${_slotNames[slot]}',
      subtitle: words.isEmpty ? 'بتتغير مع وقت اليوم' : words,
      songs: songs,
      tag: top.isEmpty ? null : top.first.key,
    );
  }

  // ---------------------------------------------------------------- smart shuffle

  /// Songs to slip into a shuffled list: similar to it, not in it.
  List<Song> smartPicks(List<Song> list, int count) {
    if (!catalog.ready || list.isEmpty) return const [];
    final ids = list.map((s) => s.id).toSet();
    return catalog.similarTo(list, exclude: ids, count: count);
  }

  // ---------------------------------------------------------------- from a description

  static const _eraWords = {
    'e:golden': ['زمن الجميل', 'زمن جميل', 'قديم', 'قديمة', 'كلاسيك', 'الستينات', 'السبعينات', '60', '70'],
    'e:80s': ['ثمانينات', 'الثمانينات', '80', 'الثمانين'],
    'e:90s': ['تسعينات', 'التسعينات', '90', 'التسعين'],
    'e:00s': ['الفينات', 'ألفينات', '2000'],
    'e:10s': ['2010'],
    'e:new': ['جديد', 'جديدة', 'حديث', 'حديثة'],
  };

  static const _extraWords = {
    'm:sad': ['حزين', 'حزينة', 'فراق', 'زعل'],
    'm:romantic': ['حب', 'رومانسي', 'رومانسية', 'غرام'],
    'm:wedding': ['عرس', 'أعراس', 'اعراس', 'فرح', 'أفراح'],
    'm:party': ['رقص', 'حفلة', 'حفلات'],
    'm:sahra': ['سهرة', 'سهر'],
    'm:calm': ['هادي', 'هادئ', 'هادية', 'صباح', 'صباحي'],
    'm:drive': ['طريق', 'سيارة', 'سفر', 'سواقة'],
    'm:ramadan': ['رمضان', 'عيد'],
    'r:eg': ['مصري', 'مصرية', 'مصر'],
    'r:gulf': ['خليجي', 'خليجية', 'سعودي', 'كويتي', 'اماراتي'],
    'r:lev': ['شامي', 'لبناني', 'سوري', 'فلسطيني', 'اردني'],
    'r:iq': ['عراقي', 'عراقية'],
    'r:mag': ['مغربي', 'جزائري', 'تونسي', 'مغاربي'],
    's:tarab': ['طرب', 'طربي'],
    's:pop': ['بوب'],
    's:shaabi': ['شعبي'],
    's:mahr': ['مهرجان', 'مهرجانات'],
    's:dabke': ['دبكة', 'دبكات'],
    's:rai': ['راي'],
    's:rap': ['راب'],
    's:patriotic': ['وطني', 'وطنية'],
    's:tv': ['مسلسل', 'مسلسلات', 'تتر'],
    's:live': ['لايف', 'حفلة حية'],
  };

  /// Understands a short description ("طرب حزين تسعينات", "عمرو دياب للطريق")
  /// by matching words to categories and singers. Returns what it understood
  /// (category tags and singer ids) and the list.
  ({List<String> tags, List<String> singers, MadeList? list}) fromText(String text) {
    final norm = normalizeArabic(text);
    final words = norm.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final tags = <String>{};
    bool has(String w) => norm.contains(normalizeArabic(w));
    for (final c in allCategories) {
      if (c.dimension == Dimension.chart) continue;
      if (has(c.nameAr)) tags.add(c.tag);
      for (final part in c.nameAr.split(' ')) {
        if (part.length >= 4 && words.contains(normalizeArabic(part))) tags.add(c.tag);
      }
    }
    _eraWords.forEach((t, ws) {
      if (ws.any(has)) tags.add(t);
    });
    _extraWords.forEach((t, ws) {
      if (ws.any((w) => words.contains(normalizeArabic(w)) || has(w))) tags.add(t);
    });
    // Singer names: the longest names first, so "عمرو دياب" beats "عمرو".
    final singers = <String>[];
    if (catalog.ready) {
      final names = catalog.singerIdsByName.keys.where((n) => n.length >= 4).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      var rest = norm;
      for (final n in names) {
        if (singers.length >= 3) break;
        if (rest.contains(n)) {
          singers.add(catalog.singerIdsByName[n]!);
          rest = rest.replaceAll(n, ' ');
        }
      }
    }
    if (!catalog.ready || (tags.isEmpty && singers.isEmpty)) return (tags: tags.toList(), singers: singers, list: null);

    // Songs must match every kind named (any of the moods, any of the regions…).
    final byDim = <String, Set<String>>{};
    for (final t in tags) {
      (byDim[t[0]] ??= {}).add(t);
    }
    Iterable<Song> pool;
    if (singers.isNotEmpty) {
      pool = [for (final id in singers) ...catalog.songIdsOfSinger(id).map(catalog.songById).whereType<Song>()];
    } else {
      final first = byDim.values.first;
      pool = {for (final t in first) ...catalog.songsInTag(t)};
    }
    final w = taste();
    final total = w.values.fold<double>(0, (a, b) => a + b);
    final matches = pool.where((s) {
      if (!_ok(s)) return false;
      final st = catalog.tagsOfId(s.id);
      return byDim.values.every((alts) => alts.any(st.contains));
    }).toList()
      ..sort((a, b) => _score(b, w, total).compareTo(_score(a, w, total)));
    final rnd = Random();
    final top = matches.take(150).toList()..shuffle(rnd);
    final songs = _vary(top, 40, perSinger: singers.isNotEmpty ? 40 : 3);
    final labels = [
      for (final t in tags) categoryByTag(t)?.nameAr,
      for (final id in singers) catalog.singers[id]?.name,
    ].whereType<String>().toList();
    return (
      tags: tags.toList(),
      singers: singers,
      list: songs.isEmpty
          ? null
          : MadeList(id: 'text', title: text.trim(), subtitle: labels.join(' · '), songs: songs),
    );
  }

  // ---------------------------------------------------------------- followed singers

  /// New songs from singers you follow (since the last catalogue updates).
  List<Song> freshFromFollowed() =>
      [for (final id in library.freshFromFollowed) catalog.songById(id)].whereType<Song>().where(_ok).toList();
}
