import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/arabic_search.dart';
import '../data/catalog_api.dart';
import '../data/models.dart';
import 'singer_profiles.dart';
import 'taxonomy.dart';

/// Region, style and era of a singer, plus where that came from.
/// Site entries that look like singers but are collections or categories.
const Set<String> _pseudoSingerNames = {
  'منوعات', 'مهرجانات', 'مهرجان', 'حزينه', 'حزين', 'شيلات', 'ريمكس', 'ريمكسات', 'مغربيه', 'سودانيه',
  'خليجيه', 'عراقيه', 'شاميه', 'لبنانيه', 'مصريه', 'وطنيه', 'وطنيه مصريه', 'موسيقي اجنبيه', 'موسيقي',
  'اناشيد', 'اناشيد اسلاميه', 'اغاني', 'افلام', 'مسلسلات', 'رومانسيه', 'شعبي', 'افراح', 'اعراس', 'زفات',
};

bool isPseudoSingerName(String name) {
  final n = normalizeArabic(name.split(' - ').first).trim();
  return _pseudoSingerNames.contains(n) || n.startsWith('برنامج ') || n.startsWith('اغاني ');
}

class SingerProfile {
  const SingerProfile({
    this.regions = const [],
    this.styles = const [],
    this.eras = const [],
    this.flags = const [],
    this.source = 'auto',
  });

  final List<String> regions; // "eg", "gulf"…
  final List<String> styles; // "pop", "tarab"…
  final List<String> eras; // "90s", "golden"…
  final List<String> flags; // "calm", "romantic", "patriotic"
  final String source; // "mine", "curated" or "auto"

  Map<String, dynamic> toJson() => {'r': regions, 's': styles, 'e': eras};

  factory SingerProfile.fromJson(Map<String, dynamic> j) => SingerProfile(
        regions: List<String>.from(j['r'] as List? ?? const []),
        styles: List<String>.from(j['s'] as List? ?? const []),
        eras: List<String>.from(j['e'] as List? ?? const []),
        source: 'mine',
      );
}

class _CatalogData {
  _CatalogData({
    required this.songs,
    required this.singers,
    required this.tags,
    required this.profiles,
    required this.searchNorm,
    required this.searchSkel,
    required this.trendingThreshold,
    required this.generated,
    required this.menuAlbums,
    this.twins = const {},
  });

  final List<Song> songs;
  final List<Singer> singers;
  final List<List<String>> tags;
  final Map<String, SingerProfile> profiles;
  final List<String> searchNorm;
  final List<String> searchSkel;
  final int trendingThreshold;
  final String generated;
  final List<String> menuAlbums;

  /// A singer's id → the same singer's ids in the site's other sections.
  final Map<String, List<String>> twins;
}

/// MijWiz's own catalogue: every song with its region, style, mood and era.
/// How a song inspires a new list (see [CatalogStore.inspiredBy]).
enum InspireMode { mix, singer, tag }

class CatalogStore extends ChangeNotifier {
  static const _kOverrides = 'tag_overrides_v1';
  static const _kCatalogStamp = 'catalog_stamp';
  static const _kOtaApp = 'catalog_ota_app_build';

  bool ready = false;
  String generated = '';
  List<Song> songs = const [];
  final Map<String, Singer> singers = {};
  final Map<String, List<int>> _singerSongs = {};
  final Map<String, int> _songIndexById = {};
  final Map<String, String> _singerIdByName = {};
  List<Set<String>> _songTags = const [];
  Map<String, SingerProfile> _profiles = const {};
  final Map<String, List<int>> _tagIndex = {};
  final Map<String, List<Song>> _sortedCache = {};
  List<String> _searchNorm = const [];
  List<String> _searchSkel = const [];
  int _trendingThreshold = 0;

  // «الرائج الآن» from fresh listen counts (trending.json.gz, read twice a
  // day from the site's newest songs), instead of the weekly catalogue's.
  static const _kTrendingStamp = 'trending_stamp';
  List<Song> _trendingFresh = const [];
  int _trendingMax = 0;

  /// When the fresh counts were read (UTC, ISO), or '' when there are none.
  String trendingGenerated = '';
  String get trendingStamp => _prefs?.getString(_kTrendingStamp) ?? '';
  Set<String> menuAlbumIds = const {};

  Uint8List? _raw;
  SharedPreferences? _prefs;
  Map<String, dynamic> _overrides = {'songs': <String, dynamic>{}, 'singers': <String, dynamic>{}};

  int get songCount => songs.length;

  // ---------------------------------------------------------------- loading

  Future<File> _otaFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/catalog.json.gz');
  }

  Future<void> load(CatalogApi api) async {
    _prefs = await SharedPreferences.getInstance();
    final rawOverrides = _prefs!.getString(_kOverrides);
    if (rawOverrides != null) {
      try {
        _overrides = Map<String, dynamic>.from(jsonDecode(rawOverrides) as Map);
      } catch (_) {}
    }
    Uint8List? bytes;
    try {
      final ota = await _otaFile();
      // A catalogue downloaded under an older version of MijWiz is set aside
      // after an update: the one that came with the update is newer (and may
      // hold more, like the site's older section). Newer ones still download.
      final app = (await PackageInfo.fromPlatform()).buildNumber;
      if (await ota.exists() && _prefs!.getString(_kOtaApp) != app) {
        await ota.delete();
        await _prefs!.remove(_kCatalogStamp);
      }
      await _prefs!.setString(_kOtaApp, app);
      if (await ota.exists()) bytes = await ota.readAsBytes();
    } catch (_) {}
    if (bytes == null) {
      try {
        final data = await rootBundle.load('assets/catalog.json.gz');
        bytes = data.buffer.asUint8List();
      } catch (_) {}
    }
    if (bytes == null || bytes.length < 40) return; // no catalogue bundled yet
    _raw = bytes;
    await _rebuild(api);
  }

  /// Tag corrections changed elsewhere (another phone on the same account).
  Future<void> reloadOverrides() async {
    final raw = _prefs?.getString(_kOverrides);
    if (raw == null) return;
    try {
      _overrides = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    await _rebuild(null);
    notifyListeners();
  }

  Future<void> _rebuild(CatalogApi? api) async {
    final raw = _raw;
    if (raw == null) return;
    final overrides = jsonEncode(_overrides);
    _CatalogData data;
    try {
      data = await _buildInBackground(raw, overrides);
    } catch (_) {
      return;
    }
    if (data.songs.isEmpty) return;
    songs = data.songs;
    generated = data.generated;
    _songTags = data.tags.map((t) => t.toSet()).toList();
    _profiles = data.profiles;
    _searchNorm = data.searchNorm;
    _searchSkel = data.searchSkel;
    _trendingThreshold = data.trendingThreshold;
    CatalogApi.setSingerGroups(data.twins);
    menuAlbumIds = data.menuAlbums.toSet();
    singers
      ..clear()
      ..addEntries(data.singers.map((s) => MapEntry(s.id, s)));
    _singerIdByName.clear();
    for (final s in data.singers) {
      final key = normalizeArabic(s.name);
      final existing = _singerIdByName[key];
      // Prefer the entry that has a real photo when two singers share a name.
      if (existing == null || (singers[existing]?.image == null && s.image != null)) _singerIdByName[key] = s.id;
    }
    _singerSongs.clear();
    _songIndexById.clear();
    _tagIndex.clear();
    for (var i = 0; i < songs.length; i++) {
      final s = songs[i];
      _songIndexById[s.id] = i;
      if (s.singerId != null) (_singerSongs[s.singerId!] ??= <int>[]).add(i);
      for (final t in _songTags[i]) {
        (_tagIndex[t] ??= <int>[]).add(i);
      }
    }
    _sortedCache.clear();
    _singerListens = null;
    api?.attachCatalog(this);
    ready = true;
    notifyListeners();
    unawaited(_loadSavedTrending());
  }

  Future<File> _trendingFile() async => File('${(await getApplicationSupportDirectory()).path}/trending.json.gz');

  Future<void> _loadSavedTrending() async {
    try {
      final f = await _trendingFile();
      if (await f.exists()) await _applyTrending(await f.readAsBytes());
    } catch (_) {}
  }

  /// New fresh counts from the catalogue release: kept for the next start.
  Future<bool> installTrending(Uint8List gz, String stamp) async {
    try {
      await _applyTrending(gz);
      await (await _trendingFile()).writeAsBytes(gz, flush: true);
      await (_prefs ??= await SharedPreferences.getInstance()).setString(_kTrendingStamp, stamp);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic> _decodeTrending(Uint8List gz) =>
      jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>;

  Future<void> _applyTrending(Uint8List gz) async {
    if (!ready) return;
    final j = await compute(_decodeTrending, gz);
    final extra = (j['singers'] as Map?)?.cast<String, dynamic>() ?? const {};
    final list = <Song>[];
    for (final r in (j['songs'] as List? ?? const [])) {
      final row = r as List;
      final id = '${row[0]}';
      final singerId = '${row[2]}';
      final known = songById(id);
      final extraName = (extra[singerId] as List?)?.first as String?;
      final dur = (row[3] as num?)?.toInt() ?? 0;
      list.add(Song(
        id: id,
        title: known?.title ?? '${row[1]}',
        singer: known?.singer ?? singers[singerId]?.name ?? extraName ?? '',
        singerId: singerId,
        album: known?.album,
        image: known?.image,
        durationSec: known?.durationSec ?? (dur > 0 ? dur : null),
        listens: (row[4] as num?)?.toInt() ?? known?.listens,
      ));
    }
    if (list.isEmpty) return;
    _trendingFresh = list;
    _trendingMax = (j['maxId'] as num?)?.toInt() ?? 0;
    trendingGenerated = '${j['generated'] ?? ''}';
    _sortedCache.remove('c:trending');
    notifyListeners();
  }

  /// Replaces the catalogue with a newer download (over-the-air update).
  Future<bool> installUpdate(Uint8List bytes, String stamp, CatalogApi api) async {
    if (bytes.length < 40) return false;
    final file = await _otaFile();
    await file.writeAsBytes(bytes, flush: true);
    await _prefs?.setString(_kCatalogStamp, stamp);
    _raw = bytes;
    await _rebuild(api);
    return true;
  }

  String? get installedStamp => _prefs?.getString(_kCatalogStamp);

  // ---------------------------------------------------------------- queries

  List<Song> _byListens(Iterable<int> idx) {
    final list = idx.map((i) => songs[i]).toList();
    list.sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0));
    return list;
  }

  /// Songs in a category, most listened first.
  List<Song> songsFor(String tag) {
    final cached = _sortedCache[tag];
    if (cached != null) return cached;
    List<Song> result;
    switch (tag) {
      case 'c:top':
        result = _byListens(Iterable<int>.generate(songs.length)).take(500).toList();
        break;
      case 'c:trending':
        // The newest songs (the last ~1,500 the site added; ids grow with
        // time) ranked by listens for their age, so this month's hits lead
        // and fade as new ones come. At most two per singer near the top.
        // With fresh counts (twice a day) those are used, new songs included.
        if (_trendingFresh.isNotEmpty) {
          final maxId = _trendingMax;
          final scored = <(Song, double)>[
            for (final s in _trendingFresh)
              if ((s.listens ?? 0) > 0) (s, (s.listens ?? 0) / (maxId - (int.tryParse(s.id) ?? 0) + 100)),
          ]..sort((a, b) => b.$2.compareTo(a.$2));
          final perSinger = <String, int>{};
          final first = <Song>[];
          final rest = <Song>[];
          for (final (song, _) in scored) {
            final k = song.singerId ?? song.singer;
            final n = perSinger[k] = (perSinger[k] ?? 0) + 1;
            (n <= 2 ? first : rest).add(song);
          }
          result = [...first, ...rest].take(300).toList();
          break;
        }
        var maxId = 0;
        for (final s in songs) {
          final id = int.tryParse(s.id) ?? 0;
          if (id > maxId && id < CatalogApi.archiveOffset) maxId = id;
        }
        final scored = <(Song, double)>[
          for (final s in songs)
            if ((int.tryParse(s.id) ?? 0) >= maxId - 1500 &&
                (int.tryParse(s.id) ?? 0) <= maxId &&
                (s.listens ?? 0) > 0)
              (s, (s.listens ?? 0) / (maxId - (int.tryParse(s.id) ?? 0) + 100)),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        final perSinger = <String, int>{};
        final first = <Song>[];
        final rest = <Song>[];
        for (final (song, _) in scored) {
          final k = song.singerId ?? song.singer;
          final n = perSinger[k] = (perSinger[k] ?? 0) + 1;
          (n <= 2 ? first : rest).add(song);
        }
        result = [...first, ...rest].take(300).toList();
        break;
      case 'c:classics':
        result = _byListens({...?_tagIndex['e:golden'], ...?_tagIndex['e:80s']}).take(500).toList();
        break;
      default:
        result = _byListens(_tagIndex[tag] ?? const <int>[]);
    }
    _sortedCache[tag] = result;
    return result;
  }

  int countFor(String tag) => tag.startsWith('c:') ? songsFor(tag).length : (_tagIndex[tag]?.length ?? 0);

  /// Newest songs in a category (highest ids first).
  List<Song> newestFor(String tag, {int limit = 40}) {
    final base = tag.startsWith('c:') ? songsFor(tag) : (_tagIndex[tag] ?? const <int>[]).map((i) => songs[i]).toList();
    final list = List<Song>.of(base)..sort((a, b) => _recency(b.id).compareTo(_recency(a.id)));
    return list.take(limit).toList();
  }

  /// Singers with the most listens within a category.
  List<Singer> topSingersFor(String tag, {int limit = 20}) {
    final totals = <String, int>{};
    for (final s in songsFor(tag)) {
      final id = s.singerId;
      if (id == null || isPseudoSingerName(s.singer)) continue;
      totals[id] = (totals[id] ?? 0) + (s.listens ?? 0);
    }
    final ids = totals.keys.toList()..sort((a, b) => totals[b]!.compareTo(totals[a]!));
    return ids.map((id) => singers[id]).whereType<Singer>().take(limit).toList();
  }

  // ---------------------------------------------------------------- artists

  Map<String, int>? _singerListens;

  /// Total listens of each singer's songs.
  Map<String, int> get singerListens => _singerListens ??= {
        for (final e in _singerSongs.entries) e.key: e.value.fold<int>(0, (m, i) => m + (songs[i].listens ?? 0)),
      };

  /// A real singer: not a site collection posing as one ("منوعات", "شيلات"…)
  /// and with at least a few songs.
  bool isRealSinger(String id) {
    final s = singers[id];
    if (s == null || isPseudoSingerName(s.name)) return false;
    return (_singerSongs[id]?.length ?? 0) >= 3;
  }

  /// Artists in MijWiz's own order: the ones you listen to most first, then
  /// artists close to your taste and well-loved ones, varied by region and
  /// reshuffled each day.
  List<Singer> rankedSingers({
    required Map<String, int> playCounts,
    required List<Song> liked,
    required List<Song> recent,
    int count = 20,
    int maxMine = 8,
  }) {
    if (!ready) return const [];
    final affinity = <String, double>{};
    void bump(String songId, String? singerId, double w) {
      final id = songById(songId)?.singerId ?? singerId;
      if (id == null || !isRealSinger(id)) return;
      affinity[id] = (affinity[id] ?? 0) + w;
    }

    playCounts.forEach((id, c) => bump(id, null, c.toDouble()));
    for (final s in liked) {
      bump(s.id, s.singerId, 3);
    }
    for (final s in recent) {
      bump(s.id, s.singerId, 1);
    }
    final personal = affinity.keys.toList()..sort((a, b) => affinity[b]!.compareTo(affinity[a]!));
    final mine = personal.take(min(maxMine, count)).toList();
    final mineSet = mine.toSet();

    // Your taste: regions, styles and eras of the artists you play.
    final taste = <String, double>{};
    for (final id in personal.take(30)) {
      final w = sqrt(affinity[id]!);
      for (final t in singerTags(id)) {
        taste[t] = (taste[t] ?? 0) + w;
      }
    }
    final tasteTotal = taste.values.fold<double>(0, (a, b) => a + b);

    final listens = singerListens;
    final pool = listens.keys.where((id) => !mineSet.contains(id) && isRealSinger(id)).toList()
      ..sort((a, b) => listens[b]!.compareTo(listens[a]!));
    final top = pool.take(max(300, count * 3)).toList();
    final day = DateTime.now().difference(DateTime(2024)).inDays;
    final rnd = Random(day);
    final scored = <MapEntry<String, double>>[];
    for (var r = 0; r < top.length; r++) {
      final id = top[r];
      final pop = 1 - r / top.length;
      var fit = 0.0;
      if (tasteTotal > 0) {
        for (final t in singerTags(id)) {
          fit += taste[t] ?? 0;
        }
        fit = min(1.0, fit / tasteTotal);
      }
      final score = (tasteTotal > 0 ? 0.55 * fit + 0.3 * pop : 0.6 * pop) +
          (affinity.containsKey(id) ? 0.25 : 0) +
          rnd.nextDouble() * 0.35;
      scored.add(MapEntry(id, score));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));

    final out = <Singer>[for (final id in mine) singers[id]!];
    final perRegion = <String, int>{};
    final cap = max(3, ((count - out.length) * 0.5).ceil());
    final skipped = <String>[];
    for (final e in scored) {
      if (out.length >= count) break;
      final region = _profiles[e.key]?.regions.firstOrNull ?? '-';
      if ((perRegion[region] ?? 0) >= cap) {
        skipped.add(e.key);
        continue;
      }
      perRegion[region] = (perRegion[region] ?? 0) + 1;
      out.add(singers[e.key]!);
    }
    for (final id in skipped) {
      if (out.length >= count) break;
      out.add(singers[id]!);
    }
    return out;
  }

  List<Song> songsOfSinger(String singerId) => (_singerSongs[singerId] ?? const <int>[]).map((i) => songs[i]).toList();

  Set<String> tagsOfSong(String songId) {
    final i = _songIndexById[songId];
    return i == null ? <String>{} : Set<String>.of(_songTags[i]);
  }

  bool hasSong(String songId) => _songIndexById.containsKey(songId);

  Song? songById(String songId) {
    final i = _songIndexById[songId];
    return i == null ? null : songs[i];
  }

  SingerProfile? profileOf(String singerId) => _profiles[singerId];

  /// Tags of a singer, for chips on the singer page.
  List<String> singerTags(String singerId) {
    final p = _profiles[singerId];
    if (p == null) return const [];
    return [
      ...p.regions.map((r) => 'r:$r'),
      ...p.styles.map((s) => 's:$s'),
      ...p.eras.map((e) => 'e:$e'),
    ];
  }

  // ---------------------------------------------------------------- pictures

  /// A singer's real photo from the catalogue (never the source's logo).
  String? singerImage({String? singerId, String? singerName}) {
    if (singerId != null) {
      final img = singers[singerId]?.image;
      if (img != null) return img;
    }
    if (singerName != null && singerName.isNotEmpty) {
      final id = _singerIdByName[normalizeArabic(singerName.split(' - ').first)];
      if (id != null) return singers[id]?.image;
    }
    return null;
  }

  /// The best picture for a song: its own, else its singer's photo.
  String? imageForSong(Song s) {
    final own = CatalogApi.displayImage(s.image);
    if (own != null) return own;
    final i = _songIndexById[s.id];
    if (i != null) {
      final img = songs[i].image;
      if (img != null) return img;
      return singerImage(singerId: songs[i].singerId, singerName: songs[i].singer);
    }
    return singerImage(singerId: s.singerId, singerName: s.singer);
  }

  // ---------------------------------------------------------------- similar songs

  /// Songs that fit the spirit of [seed] (a playlist, category or singer's songs):
  /// the same moods, regions, styles and eras, with a bonus for the seed's
  /// singers and for popular songs. [tag] limits the choice to one category.
  List<Song> similarTo(List<Song> seed, {String? tag, Set<String> exclude = const {}, int count = 25}) {
    if (!ready) return const [];
    final tagCounts = <String, int>{};
    final singerCounts = <String, int>{};
    for (final s in seed) {
      final i = _songIndexById[s.id];
      final tags = i != null ? _songTags[i] : singerTags(s.singerId ?? '').toSet();
      for (final t in tags) {
        if (t.startsWith('c:')) continue;
        tagCounts[t] = (tagCounts[t] ?? 0) + 1;
      }
      final sid = i != null ? songs[i].singerId : s.singerId;
      if (sid != null) singerCounts[sid] = (singerCounts[sid] ?? 0) + 1;
    }
    if (tagCounts.isEmpty && singerCounts.isEmpty && tag == null) return const [];

    // Where to look.
    Iterable<int> pool;
    if (tag != null && tag.startsWith('c:')) {
      pool = songsFor(tag).map((s) => _songIndexById[s.id]).whereType<int>();
    } else if (tag != null) {
      pool = _tagIndex[tag] ?? const <int>[];
    } else {
      final top = tagCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final idx = <int>{};
      for (final e in top.take(3)) {
        idx.addAll(_tagIndex[e.key] ?? const <int>[]);
      }
      for (final sid in singerCounts.keys) {
        idx.addAll(_singerSongs[sid] ?? const <int>[]);
      }
      pool = idx;
    }

    final n = seed.isEmpty ? 1 : seed.length;
    final scored = <MapEntry<int, double>>[];
    for (final i in pool) {
      final s = songs[i];
      if (exclude.contains(s.id) || _hidden(s)) continue;
      var score = 0.0;
      for (final t in _songTags[i]) {
        final c = tagCounts[t];
        if (c != null) score += c / n;
      }
      if (singerCounts.containsKey(s.singerId)) score += 0.6;
      score += log(1 + (s.listens ?? 0)) / 12;
      scored.add(MapEntry(i, score));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    // Variety: shuffle the best matches and allow at most 3 songs per singer.
    final best = scored.take(max(count * 6, 120)).map((e) => songs[e.key]).toList()..shuffle(Random());
    final perSinger = <String, int>{};
    final out = <Song>[];
    for (final s in best) {
      final k = s.singerId ?? s.singer;
      if ((perSinger[k] ?? 0) >= 3) continue;
      perSinger[k] = (perSinger[k] ?? 0) + 1;
      out.add(s);
      if (out.length >= count) break;
    }
    return out;
  }

  /// The catalogue's tags of a song (empty when it isn't in the catalogue).
  Set<String> tagsOfId(String id) {
    final i = _songIndexById[id];
    return i == null ? const {} : _songTags[i];
  }

  /// Catalogue songs in a category (indexes resolved to songs).
  List<Song> songsInTag(String tag) =>
      [for (final i in _tagIndex[tag] ?? const <int>[]) songs[i]];

  /// A singer id for a name as typed (normalized), if the catalogue has one.
  String? singerIdForName(String name) => _singerIdByName[normalizeArabic(name)];

  /// Every singer name in the catalogue, normalized, with its id.
  Map<String, String> get singerIdsByName => _singerIdByName;

  /// Ids of a singer's songs in the catalogue (to spot new ones later).
  List<String> songIdsOfSinger(String singerId) =>
      ready ? [for (final i in _singerSongs[singerId] ?? const <int>[]) songs[i].id] : const [];

  // ---------------------------------------------------------------- taste filter

  /// Songs the listener hid ("مش عاجبتني"): left out of every suggestion.
  bool Function(Song)? suppressed;
  bool _hidden(Song s) => suppressed?.call(s) ?? false;

  // ---------------------------------------------------------------- inspiration

  /// The categories a song belongs to (mood, style, region, era), for the
  /// "إلهام" chips; the song's own tags, else its singer's.
  List<TagCategory> inspireCategories(Song song) {
    if (!ready) return const [];
    final i = _songIndexById[song.id];
    final tags = i != null ? _songTags[i] : singerTags(song.singerId ?? '').toSet();
    final out = <TagCategory>[];
    for (final d in const [Dimension.mood, Dimension.style, Dimension.region, Dimension.era]) {
      for (final t in tags) {
        final c = categoryByTag(t);
        if (c != null && c.dimension == d) out.add(c);
      }
    }
    return out;
  }

  /// A new list inspired by [seed] ("play more like this"):
  /// - [InspireMode.mix]: songs in the same mood, style, region and era, from
  ///   many singers (a few of the same singer's);
  /// - [InspireMode.singer]: more of the same singer, favourites first;
  /// - [InspireMode.tag]: songs of one category ([tag]) that suit the seed.
  /// Liked and often-played songs rank higher; [exclude] (just heard) is left
  /// out unless liked. About a fifth are less-known songs, for discovery.
  List<Song> inspiredBy(Song seed,
      {InspireMode mode = InspireMode.mix,
      String? tag,
      Set<String> exclude = const {},
      Set<String> liked = const {},
      Map<String, int> plays = const {},
      int count = 30}) {
    if (!ready) return const [];
    final si = _songIndexById[seed.id];
    final singerId = si != null ? songs[si].singerId : seed.singerId;
    final seedTags = (si != null ? _songTags[si] : singerTags(singerId ?? '').toSet())
        .where((t) => !t.startsWith('c:'))
        .toSet();
    double weight(String t) => switch (t[0]) { 'm' => 1.6, 's' => 1.4, 'r' => 1.0, 'e' => 0.9, _ => 0.6 };
    final seedWeight = seedTags.fold<double>(0, (a, t) => a + weight(t));

    final Iterable<int> pool;
    if (mode == InspireMode.singer) {
      pool = singerId == null ? const <int>[] : (_singerSongs[singerId] ?? const <int>[]);
    } else if (mode == InspireMode.tag && tag != null) {
      pool = tag.startsWith('c:')
          ? songsFor(tag).map((s) => _songIndexById[s.id]).whereType<int>()
          : (_tagIndex[tag] ?? const <int>[]);
    } else {
      final idx = <int>{};
      for (final t in seedTags) {
        idx.addAll(_tagIndex[t] ?? const <int>[]);
      }
      if (singerId != null) idx.addAll(_singerSongs[singerId] ?? const <int>[]);
      pool = idx;
    }

    final rnd = Random();
    final scored = <(Song, double)>[];
    for (final i in pool) {
      final s = songs[i];
      if (s.id == seed.id || _hidden(s)) continue;
      final isLiked = liked.contains(s.id);
      if (exclude.contains(s.id) && !isLiked) continue;
      var score = 0.0;
      if (seedWeight > 0) {
        var shared = 0.0;
        for (final t in _songTags[i]) {
          if (seedTags.contains(t)) shared += weight(t);
        }
        score += 3 * shared / seedWeight;
      }
      if (mode == InspireMode.mix && s.singerId != null && s.singerId == singerId) score += 0.5;
      score += log(1 + (s.listens ?? 0)) / 12;
      if (isLiked) score += 0.6;
      score += min(plays[s.id] ?? 0, 10) * 0.05;
      score += rnd.nextDouble() * 0.35; // a little chance, so each press differs
      scored.add((s, score));
    }
    if (scored.isEmpty) return const [];
    scored.sort((a, b) => b.$2.compareTo(a.$2));

    if (mode == InspireMode.singer) {
      // Favourites first, then the best-loved, lightly mixed.
      final fav = scored.where((e) => liked.contains(e.$1.id)).map((e) => e.$1).toList()..shuffle(rnd);
      final rest = scored.where((e) => !liked.contains(e.$1.id)).map((e) => e.$1).toList();
      final top = rest.take(count * 2).toList()..shuffle(rnd);
      return [...fav.take(count ~/ 3), ...top].take(count).toList();
    }

    // The best matches, plus ~20% less-known songs from the good part of the list.
    final head = scored.take(max(count * 4, 80)).toList();
    final listensSorted = head.map((e) => e.$1.listens ?? 0).toList()..sort();
    final median = listensSorted[listensSorted.length ~/ 2];
    final quiet = head.where((e) => (e.$1.listens ?? 0) < median).map((e) => e.$1).toList()..shuffle(rnd);
    final main = head.map((e) => e.$1).where((s) => !quiet.take(count ~/ 5).contains(s)).toList();
    final picks = <Song>[...main.take(count - min(count ~/ 5, quiet.length)), ...quiet.take(count ~/ 5)]
      ..shuffle(rnd);

    // Variety: never the same singer twice in a row, at most two per ten.
    // When only the same singers are left, more matches come from further
    // down the list, one at a time (each song is looked at once at most, so
    // this stays quick even with tens of thousands of matches).
    String key(Song s) => s.singerId ?? s.singer;
    final out = <Song>[];
    final waiting = List.of(picks);
    final seen = <String>{for (final s in picks) s.id};
    var next = 0; // position in [scored] for more matches
    bool fits(Song s) {
      if (out.isNotEmpty && key(out.last) == key(s)) return false;
      var n = 0;
      for (var j = max(0, out.length - 9); j < out.length; j++) {
        if (key(out[j]) == key(s)) n++;
      }
      return n < 2;
    }

    while (out.length < count) {
      var i = waiting.indexWhere(fits);
      if (i < 0) {
        // Look further down for one that fits.
        Song? found;
        while (next < scored.length && found == null) {
          final s = scored[next++].$1;
          if (seen.add(s.id) && fits(s)) found = s;
        }
        if (found == null) {
          // Nothing else fits (a singer's own songs): relax the rule.
          i = waiting.indexWhere((s) => out.isEmpty || key(out.last) != key(s));
          if (i < 0) i = waiting.isEmpty ? -1 : 0;
          if (i < 0) break;
          out.add(waiting.removeAt(i));
          continue;
        }
        out.add(found);
        continue;
      }
      out.add(waiting.removeAt(i));
    }
    return out;
  }

  // ---------------------------------------------------------------- search

  List<Song> search(String query, {int limit = 80}) {
    if (!ready) return const [];
    final q = normalizeArabic(query);
    if (q.isEmpty) return const [];
    final qs = skeleton(isLatinQuery(q) ? arabiziToArabic(q) : q);
    // Several words in any order ("علموك مصطفى قمر" = song then singer).
    final words = q.split(' ').where((w) => w.length >= 2).toList();
    final scored = <MapEntry<int, int>>[];
    for (var i = 0; i < songs.length; i++) {
      var score = matchScorePrepared(q, qs, _searchNorm[i], _searchSkel[i]);
      if (score == 0 && words.length > 1) {
        final t = _searchNorm[i];
        if (words.every(t.contains)) score = 50;
      }
      if (score > 0) scored.add(MapEntry(i, score));
    }
    scored.sort((a, b) {
      final c = b.value.compareTo(a.value);
      if (c != 0) return c;
      return (songs[b.key].listens ?? 0).compareTo(songs[a.key].listens ?? 0);
    });
    return scored.take(limit).map((e) => songs[e.key]).toList();
  }

  // ---------------------------------------------------------------- your corrections

  void _saveOverrides() => _prefs?.setString(_kOverrides, jsonEncode(_overrides));

  /// Adds or removes one tag on one song.
  void setSongTag(String songId, String tag, bool on) {
    final i = _songIndexById[songId];
    final songsMap = Map<String, dynamic>.from(_overrides['songs'] as Map? ?? {});
    final entry = Map<String, dynamic>.from(songsMap[songId] as Map? ?? {});
    final add = Set<String>.from(entry['add'] as List? ?? const []);
    final rm = Set<String>.from(entry['rm'] as List? ?? const []);
    if (on) {
      add.add(tag);
      rm.remove(tag);
    } else {
      rm.add(tag);
      add.remove(tag);
    }
    songsMap[songId] = {'add': add.toList(), 'rm': rm.toList()};
    _overrides['songs'] = songsMap;
    _saveOverrides();
    if (i != null) {
      if (on) {
        if (_songTags[i].add(tag)) (_tagIndex[tag] ??= <int>[]).add(i);
      } else {
        if (_songTags[i].remove(tag)) _tagIndex[tag]?.remove(i);
      }
      _sortedCache.clear();
    }
    notifyListeners();
  }

  /// Replaces a singer's region, style and era with your own choice.
  Future<void> setSingerProfile(String singerId, SingerProfile profile) async {
    final map = Map<String, dynamic>.from(_overrides['singers'] as Map? ?? {});
    map[singerId] = profile.toJson();
    _overrides['singers'] = map;
    _saveOverrides();
    await _rebuild(null);
  }
}

// ==================================================================== isolate work

/// Runs the heavy decoding and tagging off the main thread.
Future<_CatalogData> _buildInBackground(Uint8List raw, String overrides) =>
    Isolate.run(() => _buildCatalog(raw, singerProfilesData, overrides));

class _Profile {
  _Profile(this.regions, this.styles, this.eras, this.flags, this.source);
  final List<String> regions;
  final List<String> styles;
  final List<String> eras;
  final List<String> flags;
  final String source;
}

Map<String, _Profile> _parseCurated(String data) {
  final map = <String, _Profile>{};
  for (final line in const LineSplitter().convert(data)) {
    final parts = line.split('|');
    if (parts.length < 4) continue;
    List<String> list(String s) => s.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final profile = _Profile(
      list(parts[1]),
      list(parts[2]),
      list(parts[3]),
      parts.length > 4 ? list(parts[4]) : const [],
      'curated',
    );
    for (final name in parts[0].split('/')) {
      for (final key in _nameKeys(name)) {
        map.putIfAbsent(key, () => profile);
      }
    }
  }
  return map;
}

/// Ways a singer's name may be written: as is, without a Latin suffix
/// ("الشاب بلال - Cheb Bilal"), and without spaces ("عبدالمجيد عبدالله").
List<String> _nameKeys(String name) {
  final base = normalizeArabic(name.split(' - ').first);
  if (base.isEmpty) return const [];
  final keys = <String>[base, base.replaceAll(' ', '')];
  if (base.startsWith('الشاب ')) keys.add(base.substring(6).replaceAll(' ', ''));
  if (base.startsWith('شاب ')) keys.add(base.substring(4).replaceAll(' ', ''));
  return keys;
}

/// Songs numbered from here on were uploaded as they came out (about 2018).
const int _liveFromId = 10000;

/// For "newest first": the older section's songs (ids from 1,000,000) come
/// after every song of the main section.
int _recency(String id) {
  final n = int.tryParse(id) ?? 0;
  return n >= CatalogApi.archiveOffset ? n - 10 * CatalogApi.archiveOffset : n;
}

/// What the older section's categories ("a<id>") say about a singer.
const Map<String, List<String>> _archiveCatTags = {
  'a2': ['r:eg'], 'a3': ['r:iq'], 'a4': ['s:shaabi', 'r:eg'], 'a5': ['r:sd'], 'a6': ['r:lev'], 'a7': ['r:ye'],
  'a8': ['r:gulf'], 'a9': ['r:gulf'], 'a10': ['r:lev'], 'a11': ['r:mag'], 'a12': ['r:gulf'], 'a13': ['r:lev'],
  'a14': ['r:gulf'], 'a15': ['r:lev'], 'a16': ['r:mag'], 'a17': ['r:mag'], 'a18': ['r:intl'], 'a20': ['r:gulf'],
  'a21': ['r:gulf'], 'a22': ['r:mag'], 'a23': ['s:rap'], 'a25': ['r:intl'], 'a26': ['s:sheilat', 'r:gulf'],
  'a28': ['s:nasheed'], 'a29': ['s:tv'], 'a30': ['r:gulf'], 'a31': ['r:intl'], 'a32': ['r:intl'], 'a34': ['r:mag'],
  // The /n/ section's categories.
  'n1': ['r:gulf'], 'n3': ['r:gulf'], 'n4': ['s:shaabi', 'r:eg'], 'n5': ['r:gulf'], 'n7': ['e:golden'],
  'n9': ['r:lev'], 'n10': ['r:lev'], 'n11': ['r:lev'], 'n12': ['r:lev'], 'n13': ['r:eg'], 'n15': ['r:mag'],
  'n16': ['r:mag'], 'n17': ['r:mag'], 'n18': ['r:mag'], 'n22': ['r:gulf'], 'n24': ['r:gulf'], 'n28': ['r:iq'],
  'n29': ['r:ye'], 'n30': ['r:sd'], 'n31': ['r:gulf'], 'n32': ['s:sheilat', 'r:gulf'], 'n33': ['r:intl'],
  'n34': ['r:gulf'],
};

/// Rough release year of a song uploaded after the site's back catalogue,
/// from known songs: 10000 ≈ 2018, 20000 ≈ 2020, 30500 ≈ 2022, 33500 ≈ 2023.
int _yearFromId(int id) {
  const anchors = [
    [10000, 2018], [15500, 2019], [20000, 2020], [26000, 2021], [30500, 2022], [33500, 2023], [56000, 2026],
  ];
  if (id <= anchors.first[0]) return anchors.first[1];
  for (var i = 1; i < anchors.length; i++) {
    final a = anchors[i - 1], b = anchors[i];
    if (id <= b[0]) return a[1] + ((id - a[0]) * (b[1] - a[1]) ~/ (b[0] - a[0]));
  }
  return anchors.last[1];
}

const List<String> _eraOrder = ['golden', '80s', '90s', '00s', '10s', 'new'];

/// Which decade a song belongs to.
List<String> _songEras(int id, List<String> singerEras, List<int> singerBackCatalog) {
  final known = singerEras.where(_eraOrder.contains).toList()
    ..sort((a, b) => _eraOrder.indexOf(a).compareTo(_eraOrder.indexOf(b)));
  if (id >= _liveFromId) {
    final d = _decadeOf(_yearFromId(id))!;
    // A singer whose career ended long before is more likely re-uploading an old song.
    if (known.isNotEmpty && _eraOrder.indexOf(d) - _eraOrder.indexOf(known.last) >= 2) return [known.last];
    return [d];
  }
  // Back catalogue: spread the singer's older songs across their decades, in upload order.
  final old = known.where((e) => e != 'new').toList();
  if (old.isEmpty) return const [];
  if (old.length == 1 || singerBackCatalog.length < 2) return [old.first];
  final pos = singerBackCatalog.indexOf(id);
  if (pos < 0) return [old.first];
  final slot = (pos * old.length) ~/ singerBackCatalog.length;
  return [old[slot.clamp(0, old.length - 1)]];
}

String? _decadeOf(int year) {
  if (year < 1980) return 'golden';
  if (year < 1990) return '80s';
  if (year < 2000) return '90s';
  if (year < 2010) return '00s';
  if (year < 2020) return '10s';
  return 'new';
}

_CatalogData _buildCatalog(Uint8List gz, String curatedData, String overridesJson) {
  final json = jsonDecode(utf8.decode(GZipCodec().decode(gz))) as Map<String, dynamic>;
  final overrides = jsonDecode(overridesJson) as Map<String, dynamic>;
  final singerOverrides = Map<String, dynamic>.from(overrides['singers'] as Map? ?? {});
  final songOverrides = Map<String, dynamic>.from(overrides['songs'] as Map? ?? {});
  final curated = _parseCurated(curatedData);

  // Singers.
  final singerRows = (json['singers'] as List? ?? const []);
  final twins = <String, List<String>>{};
  final singers = <Singer>[];
  final singerCats = <String, List<String>>{};
  for (final r in singerRows) {
    final row = r as List;
    final id = row[0].toString();
    final image = row.length > 3 ? row[3] as String? : null;
    singers.add(Singer(
      id: id,
      name: CatalogApi.debrand(row[1].toString()),
      image: CatalogApi.displayImage(image),
    ));
    singerCats[id] = List<String>.from((row[2] as List).map((e) => e.toString()));
    // A singer with pages in several sections of the site (row[4]: /a/, row[5]: /n/).
    final others = [
      for (final i in [4, 5])
        if (row.length > i && row[i] != null && row[i].toString() != id) row[i].toString()
    ];
    if (others.isNotEmpty) twins[id] = others;
  }
  final singerById = {for (final s in singers) s.id: s};

  // Album years per singer, for guessing the era.
  final albumYears = <String, List<int>>{};
  final menuAlbums = (json['menuAlbums'] as List? ?? const []).map((e) => e.toString()).toSet();
  for (final r in (json['albums'] as List? ?? const [])) {
    final row = r as List;
    if (row[2] == null || menuAlbums.contains(row[0].toString())) continue;
    (albumYears[row[3].toString()] ??= <int>[]).add((row[2] as num).toInt());
  }

  // Songs (with prepared title data).
  final rows = (json['songs'] as List? ?? const []);
  final songs = <Song>[];
  final normTitles = <String>[];
  final tokens = <List<Set<String>>>[];
  final normMain = <String>[];
  final tokensMain = <List<Set<String>>>[];
  final dialectCounts = <String, Map<String, int>>{};
  final songYears = <int?>[];
  for (final r in rows) {
    final row = r as List;
    songYears.add(row.length > 5 ? (row[5] as num?)?.toInt() : null);
    final singerId = row[2].toString();
    final singer = singerById[singerId];
    final dur = (row[3] as num?)?.toInt() ?? 0;
    final listens = (row[4] as num?)?.toInt() ?? 0;
    final title = CatalogApi.debrand(row[1].toString());
    songs.add(Song(
      id: row[0].toString(),
      title: title,
      singer: singer?.name ?? '',
      singerId: singerId,
      image: singer?.image,
      durationSec: dur > 0 ? dur : null,
      listens: listens > 0 ? listens : null,
    ));
    final norm = normalizeArabic(title);
    final tk = titleTokens(norm);
    normTitles.add(norm);
    tokens.add(tk);
    // The main title, without "- from the film …" or "- with …".
    final main = normalizeArabic(title.split(' - ').first);
    normMain.add(main);
    tokensMain.add(main == norm ? tk : titleTokens(main));
    countDialect(tk, dialectCounts[singerId] ??= <String, int>{});
  }

  // Thresholds for "new releases" and "trending".
  final ids = songs.map((s) => int.tryParse(s.id) ?? 0).where((i) => i < CatalogApi.archiveOffset).toList()..sort();
  int pct(double p) => ids.isEmpty ? 0 : ids[(ids.length * p).floor().clamp(0, ids.length - 1)];
  final trendingThreshold = pct(0.90);

  // Back-catalogue songs (uploaded in bulk before ~2018) per singer, in order.
  final backCatalog = <String, List<int>>{};
  for (final s in songs) {
    final id = int.tryParse(s.id) ?? 0;
    if (id < _liveFromId && s.singerId != null) (backCatalog[s.singerId!] ??= <int>[]).add(id);
  }
  for (final l in backCatalog.values) {
    l.sort();
  }

  // Effective singer profiles.
  final profiles = <String, SingerProfile>{};
  for (final s in singers) {
    final own = singerOverrides[s.id];
    if (own != null) {
      profiles[s.id] = SingerProfile.fromJson(Map<String, dynamic>.from(own as Map));
      continue;
    }
    _Profile? c;
    for (final key in _nameKeys(s.name)) {
      c = curated[key];
      if (c != null) break;
    }
    if (c != null) {
      profiles[s.id] = SingerProfile(
          regions: c.regions, styles: c.styles, eras: c.eras, flags: c.flags, source: 'curated');
      continue;
    }
    final allCats = singerCats[s.id] ?? const <String>[];
    final archiveTags = {for (final c in allCats) ...?_archiveCatTags[c]};
    var cats = allCats.where((c) => !c.startsWith('a') && !c.startsWith('n')).toList();
    if (cats.length >= 4) cats = const <String>[]; // listed everywhere (a sidebar), not a real category
    final regions = <String>[];
    final styles = <String>[];
    final eras = <String>[];
    if (cats.contains('3')) regions.add('sd');
    if (cats.contains('13')) regions.add('mag');
    if (cats.contains('12')) {
      regions.add('gulf');
      styles.add('sheilat');
    }
    if (cats.contains('11')) regions.add('intl');
    if (cats.contains('2')) {
      eras.add('golden');
      styles.add('tarab');
    }
    // The older section files singers by country (and a few styles).
    if (archiveTags.where((t) => t.startsWith('r:')).length <= 2) {
      for (final t in archiveTags) {
        if (t.startsWith('r:') && !regions.contains(t.substring(2))) regions.add(t.substring(2));
        if (t.startsWith('s:') && !styles.contains(t.substring(2))) styles.add(t.substring(2));
      }
    }
    // "زمن الفن الجميل" in the /n/ section.
    if (archiveTags.contains('e:golden') && !eras.contains('golden')) {
      eras.add('golden');
      if (!styles.contains('tarab')) styles.add('tarab');
    }
    if (regions.isEmpty) {
      final counts = dialectCounts[s.id] ?? const <String, int>{};
      final ranked = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      if (ranked.isNotEmpty && ranked.first.value >= 2) {
        final second = ranked.length > 1 ? ranked[1].value : 0;
        if (ranked.first.value >= second * 2) regions.add(ranked.first.key.substring(2));
      }
    }
    if (eras.isEmpty) {
      final years = albumYears[s.id];
      if (years != null && years.isNotEmpty) {
        years.sort();
        final d = _decadeOf(years[years.length ~/ 2]);
        if (d != null) eras.add(d);
      }
    }
    profiles[s.id] = SingerProfile(regions: regions, styles: styles, eras: eras, source: 'auto');
  }

  // Song tags.
  final tags = <List<String>>[];
  final searchNorm = <String>[];
  final searchSkel = <String>[];
  for (var i = 0; i < songs.length; i++) {
    final s = songs[i];
    final p = profiles[s.singerId] ?? const SingerProfile();
    final t = <String>{
      ...p.regions.map((r) => 'r:$r'),
      ...p.styles.map((x) => 's:$x'),
      ...p.eras.map((e) => 'e:$e'),
    };
    final intl = p.regions.contains('intl');
    // Moods (and patriotic songs) come from the main title only; film,
    // series, live and remix notes come from the full title.
    final kw = intl ? <String>{} : keywordTags(normMain[i], tokensMain[i]);
    final kwFull = intl ? <String>{} : keywordTags(normTitles[i], tokens[i]);
    final styles = p.styles.toSet();
    final dur = s.durationSec ?? 0;
    final id = int.tryParse(s.id) ?? 0;
    final sad = kw.contains('m:sad');

    // Era of this song.
    t.removeWhere((x) => x.startsWith('e:'));
    final year = songYears[i];
    final eras = id >= CatalogApi.archiveOffset
        ? (year != null ? [_decadeOf(year)!] : p.eras.where(_eraOrder.contains).take(1).toList())
        : _songEras(id, p.eras, backCatalog[s.singerId] ?? const <int>[]);
    t.addAll(eras.map((e) => 'e:$e'));

    for (final k in kw) {
      if (k == 'm:sad' || k == 'm:calm' || k == 'm:ramadan' || k == 's:patriotic') t.add(k);
    }
    for (final k in kwFull) {
      if (k == 's:tv' || k == 's:live' || k == 's:remix') t.add(k);
    }
    // "مهرجان" in a title means an Egyptian mahraganat track.
    if (kwFull.contains('s:mahr')) {
      t.addAll(const ['s:mahr', 'm:party']);
      if (!t.any((x) => x.startsWith('r:'))) t.add('r:eg');
    }
    if (kw.contains('m:romantic') || (p.flags.contains('romantic') && !sad && !kw.contains('m:party'))) {
      t.add('m:romantic');
    }
    if (kw.contains('m:wedding') || styles.contains('dabke')) t.add('m:wedding');
    if (kw.contains('m:party') ||
        styles.any(const {'mahr', 'rai', 'dabke'}.contains) ||
        t.contains('s:remix') ||
        (styles.contains('shaabi') && eras.any(const {'10s', 'new'}.contains))) {
      t.add('m:party');
    }
    if (kw.contains('m:sahra') ||
        (styles.contains('tarab') && eras.any(const {'golden', '80s'}.contains)) ||
        dur >= 600 ||
        (t.contains('s:live') && styles.contains('tarab'))) {
      t.add('m:sahra');
    }
    if (p.flags.contains('calm')) t.add('m:calm');
    if (styles.contains('nasheed')) t.add('m:ramadan');
    if (styles.any(const {'pop', 'mahr', 'rai', 'rap', 'dabke', 'shaabi'}.contains) &&
        !sad &&
        (eras.any(const {'90s', '00s', '10s', 'new'}.contains) ||
            (id >= trendingThreshold && id < CatalogApi.archiveOffset)) &&
        (s.listens ?? 0) >= 10000) {
      t.add('m:drive');
    }
    if (dur >= 900) t.add('c:long');

    final own = songOverrides[s.id];
    if (own != null) {
      final m = Map<String, dynamic>.from(own as Map);
      t.addAll(List<String>.from(m['add'] as List? ?? const []));
      t.removeAll(List<String>.from(m['rm'] as List? ?? const []));
    }
    tags.add(t.toList());
    final n = normalizeArabic('${s.singer} ${s.title}');
    searchNorm.add(n);
    searchSkel.add(skeleton(n));
  }

  return _CatalogData(
    songs: songs,
    singers: singers,
    tags: tags,
    profiles: profiles,
    searchNorm: searchNorm,
    searchSkel: searchSkel,
    trendingThreshold: trendingThreshold,
    twins: twins,
    generated: (json['generated'] ?? '').toString(),
    menuAlbums: (json['menuAlbums'] as List? ?? const []).map((e) => e.toString()).toList(),
  );
}
