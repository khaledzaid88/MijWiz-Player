import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../catalog/catalog_store.dart';
import 'arabic_search.dart';
import 'models.dart';
import '../platform/desktop.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _Cached {
  _Cached(this.body, this.time);
  final String body;
  final DateTime time;
}

/// Reads the music catalogue's pages and turns them into songs, singers and albums.
/// Nothing that identifies the source site (name, logo, placeholder pictures)
/// is passed on to the interface.
///
/// Requests are spaced out (one at a time, ~0.8s apart) and cached on disk,
/// so the app stays fast and gentle on the site's server.
class CatalogApi {
  static const String base = 'https://www.albumaty.com';
  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0 Mobile Safari/537.36';
  static const Map<String, String> imageHeaders = {'Referer': '$base/', 'User-Agent': userAgent};
  static const Map<String, String> audioHeaders = {'Referer': '$base/', 'User-Agent': userAgent};

  static const List<Category> categories = [
    Category('1', 'اغاني عربية'),
    Category('2', 'زمن الفن الجميل'),
    Category('3', 'اغاني سودانية'),
    Category('13', 'اغاني جزائرية'),
    Category('12', 'شيلات'),
    Category('11', 'اغاني اجنبية'),
  ];

  final http.Client _client = http.Client();
  final Map<String, _Cached> _memory = {};
  final Map<String, Song> _songIndex = {};
  List<Singer>? _allSingers;
  CatalogStore? _catalog;
  Future<List<Singer>>? _allSingersLoading;
  Directory? _cacheDir;
  File? _indexFile;
  File? _blockedFile;
  Timer? _indexSaveTimer;

  Future<void> _chain = Future<void>.value();
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _minGap = Duration(milliseconds: 800);

  Future<void> init() async {
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/page_cache');
      if (!await dir.exists()) await dir.create(recursive: true);
      _cacheDir = dir;
      _indexFile = File('${support.path}/song_index.json');
      _blockedFile = File('${support.path}/hidden_images.json');
      await _loadBlockedImages();
      if (await _indexFile!.exists()) {
        final raw = jsonDecode(await _indexFile!.readAsString());
        if (raw is List) {
          for (final e in raw) {
            final s = Song.fromJson(Map<String, dynamic>.from(e as Map));
            _songIndex[s.id] = s;
          }
        }
      }
    } catch (_) {
      // Cache is optional; the app works without it.
    }
  }

  // ---------------------------------------------------------------- network

  Future<T> _throttled<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    _chain = _chain.then((_) async {
      final wait = _minGap - DateTime.now().difference(_lastRequest);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      try {
        completer.complete(await task());
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        _lastRequest = DateTime.now();
      }
    });
    return completer.future;
  }

  Future<String> _fetch(String url) async {
    final resp = await _client.get(Uri.parse(url), headers: {
      'User-Agent': userAgent,
      'Accept-Language': 'ar,en;q=0.8',
    }).timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200) {
      throw ApiException('تعذر تحميل البيانات (${resp.statusCode})');
    }
    return utf8.decode(resp.bodyBytes, allowMalformed: true);
  }

  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(s)) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  Future<String> _getPage(String path, {Duration maxAge = const Duration(hours: 6), bool refresh = false}) async {
    final url = path.startsWith('http') ? path : '$base$path';
    final key = _hash(url);
    final mem = _memory[key];
    if (!refresh && mem != null && DateTime.now().difference(mem.time) < maxAge) return mem.body;

    final file = _cacheDir == null ? null : File('${_cacheDir!.path}/$key.html');
    if (!refresh && file != null && await file.exists()) {
      final modified = await file.lastModified();
      if (DateTime.now().difference(modified) < maxAge) {
        final body = await file.readAsString();
        _remember(key, _Cached(body, modified));
        return body;
      }
    }
    try {
      final body = await _throttled(() => _fetch(url));
      _remember(key, _Cached(body, DateTime.now()));
      if (file != null) {
        unawaited(file.writeAsString(body).then((_) {}, onError: (_) {}));
      }
      return body;
    } catch (e) {
      // Offline: fall back to whatever we have, however old.
      if (file != null && await file.exists()) return file.readAsString();
      if (mem != null) return mem.body;
      if (e is ApiException) rethrow;
      throw ApiException('لا يوجد اتصال بالإنترنت');
    }
  }

  void _remember(String key, _Cached value) {
    if (_memory.length > 150) _memory.clear();
    _memory[key] = value;
  }


  // ---------------------------------------------------------------- de-branding

  static final RegExp _brandWords = RegExp(
    r'(www\.)?(albumaty|alboumaty|albumati)(\.com)?|البوماتي|ألبوماتي|البوماتى',
    caseSensitive: false,
  );

  /// Removes the source site's name from any text shown to the listener.
  static String debrand(String s) => s
      .replaceAll(_brandWords, '')
      .replaceAll(RegExp(r'\s*[-|،,]\s*$'), '')
      .replaceAll(RegExp(r'^\s*[-|،,]\s*'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Pictures the site uses when it has no real photo (its logo, defaults).
  static final Set<String> _blockedImages = <String>{};
  static final Map<String, Set<String>> _imageOwners = <String, Set<String>>{};
  static const int _sharedImageLimit = 3;

  /// Local file with the MijWiz artwork, used where a song has no picture
  /// (lock screen, notification, Android Auto).
  static Uri? fallbackArtUri;

  static bool _looksLikePlaceholder(String url) {
    // A picture on this device is one you chose (or a song file's own cover).
    if (isLocalPath(url)) return false;
    final uri = Uri.tryParse(url);
    final path = (uri?.path ?? url).toLowerCase();
    if (!path.contains('/uploads/') && !path.contains('/a/files/')) return true; // site assets (logo, icons, defaults)
    const markers = ['logo', 'default', 'noimage', 'no-image', 'no_image', 'placeholder', 'albumaty', 'avatar', 'blank'];
    return markers.any(path.contains);
  }

  /// Returns [url] only if it is a real photo, otherwise null (the app then
  /// shows its own logo). [ownerId] is the singer the picture belongs to: the
  /// same picture used for several different singers is a placeholder.
  static String? cleanImage(String? url, {String? ownerId}) {
    if (url == null || url.isEmpty) return null;
    if (_blockedImages.contains(url) || _looksLikePlaceholder(url)) return null;
    if (ownerId != null) {
      final owners = _imageOwners.putIfAbsent(url, () => <String>{})..add(ownerId);
      if (owners.length >= _sharedImageLimit) {
        _blockedImages.add(url);
        return null;
      }
    }
    return url;
  }

  /// For pictures already stored (history, liked songs): applies the filter
  /// without recording ownership.
  static String? displayImage(String? url) {
    if (url == null || url.isEmpty) return null;
    if (_blockedImages.contains(url) || _looksLikePlaceholder(url)) return null;
    return url;
  }

  Future<void> _loadBlockedImages() async {
    final f = _blockedFile;
    if (f == null || !await f.exists()) return;
    try {
      for (final e in jsonDecode(await f.readAsString()) as List) {
        _blockedImages.add(e.toString());
      }
    } catch (_) {}
  }

  Future<void> _saveBlockedImages() async {
    final f = _blockedFile;
    if (f == null) return;
    try {
      await f.writeAsString(jsonEncode(_blockedImages.toList()));
    } catch (_) {}
  }

  // ---------------------------------------------------------------- parsing helpers

  /// The first singer link that's a real singer, not one of the site menu's
  /// collections (حزينه، منوعات، مهرجانات…).
  static Element? _realSingerLink(Document doc, String path) {
    for (final a in doc.querySelectorAll('a[href*="$path"]')) {
      final name = _stripPrefix(_clean(a.text));
      if (name.isNotEmpty && !isPseudoSingerName(name)) return a;
    }
    return null;
  }

  static String? _idFrom(String? href, String kind) {
    if (href == null) return null;
    final m = RegExp('(?:/([an]))?/$kind/(\\d+)\\.html').firstMatch(href);
    if (m == null) return null;
    // The site's other sections (/a/… the older archive, /n/…) number their
    // pages separately: their ids get an offset so they never clash.
    final sec = m.group(1);
    return sec == null ? m.group(2) : '${sectionOffsets[sec]! + int.parse(m.group(2)!)}';
  }

  /// Ids from the site's other sections start here (see [_idFrom]).
  static const int archiveOffset = 1000000;
  static const Map<String, int> sectionOffsets = {'a': 1000000, 'n': 2000000};

  /// From one of the site's other sections (not the main one).
  static bool isArchiveId(String? id) => (int.tryParse(id ?? '') ?? 0) >= archiveOffset;

  /// The site page for a song, album or singer: "/song/12.html", or
  /// "/a/song/3012.html", "/n/song/20169.html" for the other sections.
  static String pagePath(String kind, String id) {
    final n = int.tryParse(id) ?? 0;
    if (n >= sectionOffsets['n']!) return '/n/$kind/${n - sectionOffsets['n']!}.html';
    if (n >= archiveOffset) return '/a/$kind/${n - archiveOffset}.html';
    return '/$kind/$id.html';
  }

  /// A singer with pages in several sections (from the catalogue):
  /// the id MijWiz uses → the other ids, and each other id → that one.
  static final Map<String, List<String>> singerOthers = {};
  static final Map<String, String> singerPrimary = {};

  static void setSingerGroups(Map<String, List<String>> groups) {
    singerOthers
      ..clear()
      ..addAll(groups);
    singerPrimary.clear();
    for (final e in groups.entries) {
      for (final o in e.value) {
        singerPrimary[o] = e.key;
      }
    }
  }

  static String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _stripPrefix(String s) => debrand(s)
      .replaceFirst(RegExp(r'^(تحميل\s+)?(اغنية|أغنية|اغاني|أغاني|ألبوم|البوم|إلبوم)\s+'), '')
      .replaceFirst(RegExp(r'\s*-?\s*mp3$', caseSensitive: false), '')
      .trim();

  static String? _absolute(String? src) {
    if (src == null) return null;
    final s = src.trim();
    if (s.isEmpty || s.startsWith('data:')) return null;
    if (s.startsWith('http')) return s;
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('/')) return '$base$s';
    return '$base/$s';
  }

  static String? _imageOf(Element? root, {String? ownerId}) {
    if (root == null) return null;
    for (final img in root.querySelectorAll('img')) {
      final src = _absolute(img.attributes['data-src'] ?? img.attributes['src']);
      if (src == null) continue;
      return cleanImage(src, ownerId: ownerId);
    }
    return null;
  }

  static String? _meta(Document doc, String name) {
    final el = doc.querySelector('meta[property="$name"]') ?? doc.querySelector('meta[name="$name"]');
    final v = el?.attributes['content']?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  static int? _parseInt(String? s) {
    if (s == null) return null;
    return int.tryParse(normalizeArabic(s).replaceAll(RegExp(r'[^0-9]'), ''));
  }

  static int? _durationFrom(String text) {
    final m = RegExp(r'الوقت\s*:?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(text);
    if (m == null) return null;
    final a = int.parse(m.group(1)!);
    final b = int.parse(m.group(2)!);
    final c = m.group(3) == null ? null : int.parse(m.group(3)!);
    final total = c == null ? a * 60 + b : a * 3600 + b * 60 + c;
    return total > 0 ? total : null;
  }

  /// Climbs from a link to the largest ancestor that still holds only one song.
  static Element _itemContainer(Element start) {
    var current = start;
    while (true) {
      final parent = current.parent;
      if (parent == null || parent.localName == 'body' || parent.localName == 'html') return current;
      final ids = parent
          .querySelectorAll('a[href*="/song/"]')
          .map((e) => _idFrom(e.attributes['href'], 'song'))
          .whereType<String>()
          .toSet();
      if (ids.length > 1) return current;
      current = parent;
    }
  }

  List<Song> _extractSongs(Document doc, {String? singer, String? singerId, String? fallbackImage, String? album}) {
    final byId = <String, List<Element>>{};
    for (final a in doc.querySelectorAll('a[href*="/song/"]')) {
      final id = _idFrom(a.attributes['href'], 'song');
      if (id == null) continue;
      (byId[id] ??= <Element>[]).add(a);
    }
    final songs = <Song>[];
    byId.forEach((id, anchors) {
      final container = _itemContainer(anchors.first);
      var title = '';
      for (final a in anchors) {
        final t = _stripPrefix(_clean(a.text));
        if (t.length > title.length) title = t;
      }
      if (title.isEmpty) {
        title = _stripPrefix(_clean(anchors.first.attributes['title'] ??
            container.querySelector('img')?.attributes['alt'] ??
            ''));
      }
      if (title.isEmpty) return;
      final text = _clean(container.text);
      final singerLink = container.querySelector('a[href*="/singer/"]');
      final itemSinger = singer ?? (singerLink == null ? '' : _stripPrefix(_clean(singerLink.text)));
      final itemSingerId = singerId ?? _idFrom(singerLink?.attributes['href'], 'singer');
      final song = Song(
        id: id,
        title: title,
        singer: itemSinger,
        singerId: itemSingerId,
        album: album,
        image: _imageOf(container, ownerId: itemSingerId) ?? fallbackImage,
        durationSec: _durationFrom(text),
        listens: _parseInt(RegExp(r'[إا]ستماع\s*:?\s*([\d,٠-٩]+)').firstMatch(text)?.group(1)),
      );
      songs.add(song);
    });
    _indexSongs(songs);
    return songs;
  }

  /// Climbs from a link to the largest ancestor that still holds only one album.
  static Element _albumContainer(Element start) {
    var current = start;
    while (true) {
      final parent = current.parent;
      if (parent == null || parent.localName == 'body' || parent.localName == 'html') return current;
      final ids = parent
          .querySelectorAll('a[href*="/album/"]')
          .map((e) => _idFrom(e.attributes['href'], 'album'))
          .whereType<String>()
          .toSet();
      if (ids.length > 1) return current;
      current = parent;
    }
  }

  /// Album links that belong to the site's menu (shown on every page), not to
  /// a singer: "سبوع", "عيد ميلاد", "اغانى شهر رمضان"… More are learned from
  /// category pages (which list no albums of their own) and from the catalogue.
  static final Set<String> menuAlbumIds = {'444', '1024', '1051'};

  List<Album> _extractAlbums(Document doc) {
    final byId = <String, List<Element>>{};
    for (final a in doc.querySelectorAll('a[href*="/album/"]')) {
      final id = _idFrom(a.attributes['href'], 'album');
      if (id != null && !menuAlbumIds.contains(id)) (byId[id] ??= <Element>[]).add(a);
    }
    final albums = <Album>[];
    byId.forEach((id, anchors) {
      var raw = '';
      for (final a in anchors) {
        final t = _clean(a.text);
        if (t.length > raw.length) raw = t;
      }
      // The cover usually sits next to the link, not inside it.
      final container = _albumContainer(anchors.first);
      if (raw.isEmpty) raw = _clean(container.querySelector('img')?.attributes['alt'] ?? '');
      if (raw.isEmpty) return;
      final year = RegExp(r'(19|20)\d{2}').allMatches(raw).map((m) => m.group(0)).lastOrNull;
      var title = _stripPrefix(raw);
      if (year != null && title.endsWith(year)) title = title.substring(0, title.length - year.length).trim();
    // The /n/ section writes a missing year as " 0" ("وصاف 0").
    title = title.replaceFirst(RegExp(r'\s+0$'), '');
      // "هلق شو - باسكال مشعلانى": album title, then the singer.
      String? singerName;
      final dash = title.lastIndexOf(' - ');
      if (dash > 0) {
        singerName = _stripPrefix(title.substring(dash + 3));
        title = title.substring(0, dash).trim();
      }
      albums.add(Album(
        id: id,
        title: title.isEmpty ? raw : title,
        year: year,
        image: _imageOf(container),
        singerName: (singerName == null || singerName.isEmpty) ? null : singerName,
      ));
    });
    return albums;
  }

  List<Singer> _extractSingers(Document doc, {String? categoryId}) {
    final seen = <String>{};
    final singers = <Singer>[];
    for (final a in doc.querySelectorAll('a[href*="/singer/"]')) {
      final id = _idFrom(a.attributes['href'], 'singer');
      if (id == null || seen.contains(id)) continue;
      final name = _stripPrefix(_clean(a.text));
      if (name.isEmpty) continue;
      seen.add(id);
      singers.add(Singer(id: id, name: name, image: _imageOf(a, ownerId: id), categoryId: categoryId));
    }
    return singers;
  }

  // ---------------------------------------------------------------- song index (local search)

  void _indexSongs(Iterable<Song> songs) {
    for (final s in songs) {
      final old = _songIndex[s.id];
      _songIndex[s.id] = old == null ? s : old.merge(s);
    }
    _indexSaveTimer?.cancel();
    _indexSaveTimer = Timer(const Duration(seconds: 5), _saveIndex);
  }

  Future<void> _saveIndex() async {
    await _saveBlockedImages();
    final file = _indexFile;
    if (file == null) return;
    try {
      final list = _songIndex.values.take(20000).map((s) => s.toJson()).toList();
      await file.writeAsString(jsonEncode(list));
    } catch (_) {}
  }

  int get indexedSongCount => _songIndex.length;

  /// Lets search and singer lookups use the full catalogue once it's loaded.
  void attachCatalog(CatalogStore catalog) {
    _catalog = catalog;
    menuAlbumIds.addAll(catalog.menuAlbumIds);
    if (catalog.singers.isNotEmpty) _allSingers = catalog.singers.values.toList();
  }

  List<Song> searchSongsLocal(String query, {int limit = 60}) {
    final catalog = _catalog;
    if (catalog != null && catalog.ready) {
      // The catalogue knows every song; add any newer ones seen since.
      final found = catalog.search(query, limit: limit);
      final ids = found.map((s) => s.id).toSet();
      for (final s in _songIndex.values) {
        if (found.length >= limit + 20) break;
        if (!ids.contains(s.id) && !catalog.hasSong(s.id) && matchScore(query, '${s.singer} ${s.title}') > 0) {
          found.add(s);
        }
      }
      return found;
    }
    final scored = <MapEntry<Song, int>>[];
    for (final s in _songIndex.values) {
      final a = matchScore(query, s.title);
      final b = matchScore(query, '${s.singer} ${s.title}');
      final score = a > b ? a + 5 : b;
      if (score > 0) scored.add(MapEntry(s, score));
    }
    scored.sort((x, y) {
      final c = y.value.compareTo(x.value);
      if (c != 0) return c;
      return (y.key.listens ?? 0).compareTo(x.key.listens ?? 0);
    });
    return scored.take(limit).map((e) => e.key).toList();
  }

  // ---------------------------------------------------------------- public API

  Future<List<Song>> latestSongs({bool refresh = false}) async {
    // Read again every hour, so «أحدث الأغاني» keeps up with the site.
    final body = await _getPage('/nowlastsongsnow.html', maxAge: const Duration(hours: 1), refresh: refresh);
    return _extractSongs(html_parser.parse(body));
  }

  Future<List<Album>> latestAlbums({bool refresh = false}) async {
    final body = await _getPage('/lastalbums.html', maxAge: const Duration(hours: 6), refresh: refresh);
    return _extractAlbums(html_parser.parse(body));
  }

  /// Albums released in [year], in the site's order (newest first).
  Future<List<Album>> albumsOfYear(int year, {bool refresh = false}) async {
    final current = year >= DateTime.now().year;
    final body = await _getPage('/lastalbums.html?id=$year',
        maxAge: current ? const Duration(hours: 6) : const Duration(days: 30), refresh: refresh);
    return [
      for (final a in _extractAlbums(html_parser.parse(body)))
        Album(id: a.id, title: a.title, year: '$year', image: a.image, singerName: a.singerName)
    ];
  }

  /// The years the site has album lists for, newest first.
  Future<List<int>> albumYears() async {
    final now = DateTime.now().year;
    try {
      final body = await _getPage('/lastalbums.html?id=$now', maxAge: const Duration(days: 7));
      final years = <int>{
        for (final m in RegExp(r'lastalbums\.html\?id=((?:19|20)\d{2})').allMatches(body)) int.parse(m.group(1)!)
      }.toList()
        ..sort((a, b) => b.compareTo(a));
      if (years.length >= 5) return years;
    } catch (_) {}
    return [for (var y = now; y >= 1977; y--) y];
  }

  Future<List<Singer>> categorySingers(String categoryId, {bool refresh = false}) async {
    final body = await _getPage('/cat/$categoryId.html', maxAge: const Duration(days: 3), refresh: refresh);
    final doc = html_parser.parse(body);
    // Category pages list singers only, so any album link here is the menu.
    for (final a in doc.querySelectorAll('a[href*="/album/"]')) {
      final id = _idFrom(a.attributes['href'], 'album');
      if (id != null) menuAlbumIds.add(id);
    }
    final singers = _extractSingers(doc, categoryId: categoryId);
    unawaited(_saveBlockedImages());
    return singers;
  }

  /// Every singer from every category; used for search.
  Future<List<Singer>> allSingers() {
    if (_allSingers != null) return Future.value(_allSingers);
    return _allSingersLoading ??= () async {
      final byId = <String, Singer>{};
      for (final c in categories) {
        try {
          for (final s in await categorySingers(c.id)) {
            byId.putIfAbsent(s.id, () => s);
          }
        } catch (_) {}
      }
      final list = byId.values.toList();
      if (list.isNotEmpty) _allSingers = list;
      _allSingersLoading = null;
      return list;
    }();
  }

  Future<List<Singer>> searchSingers(String query, {int limit = 30}) async {
    final singers = await allSingers();
    final scored = <MapEntry<Singer, int>>[];
    for (final s in singers) {
      final score = matchScore(query, s.name);
      if (score > 0) scored.add(MapEntry(s, score));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.take(limit).map((e) => e.key).toList();
  }

  Future<SingerDetails> singer(String id, {bool refresh = false}) async {
    // A singer with pages in several sections: all of them, as one singer.
    id = singerPrimary[id] ?? id;
    final others = singerOthers[id] ?? const <String>[];
    var details = await _singerPage(id, refresh: refresh);
    for (final other in others) {
      try {
        details = _mergeSinger(details, await _singerPage(other, refresh: refresh), id);
      } catch (_) {}
    }
    return details;
  }

  /// [more] added to [main]: songs and albums it already has show once.
  SingerDetails _mergeSinger(SingerDetails main, SingerDetails more, String id) {
    final seen = {for (final s in main.songs) normalizeArabic(s.title.split(' - ').first)};
    final songs = [
      ...main.songs,
      for (final s in more.songs)
        if (seen.add(normalizeArabic(s.title.split(' - ').first)))
          Song(
            id: s.id,
            title: s.title,
            singer: main.singer.name,
            singerId: id,
            album: s.album,
            image: s.image,
            durationSec: s.durationSec,
            listens: s.listens,
            audioUrl: s.audioUrl,
          ),
    ];
    final haveAlbums = {for (final a in main.albums) normalizeArabic(a.title)};
    final albums = [
      ...main.albums,
      for (final a in more.albums)
        if (haveAlbums.add(normalizeArabic(a.title))) a,
    ]..sort((a, b) => (int.tryParse(b.year ?? '') ?? 0).compareTo(int.tryParse(a.year ?? '') ?? 0));
    return SingerDetails(
      singer: main.singer.image == null && more.singer.image != null
          ? Singer(id: id, name: main.singer.name, image: more.singer.image)
          : main.singer,
      songs: songs,
      albums: albums,
    );
  }

  Future<SingerDetails> _singerPage(String id, {bool refresh = false}) async {
    final body = await _getPage(pagePath('singer', id), maxAge: const Duration(hours: 12), refresh: refresh);
    final doc = html_parser.parse(body);
    var name = _stripPrefix(_clean(doc.querySelector('h1')?.text ?? ''));
    if (name.isEmpty) {
      name = _stripPrefix(_clean((doc.querySelector('title')?.text ?? '').split('-').skip(1).firstOrNull ?? ''));
    }
    final image = cleanImage(_absolute(_meta(doc, 'og:image')), ownerId: id);
    final songs = _extractSongs(doc, singer: name, singerId: id, fallbackImage: image);
    return SingerDetails(
      singer: Singer(id: id, name: name, image: image),
      songs: songs,
      albums: _extractAlbums(doc),
    );
  }

  Future<AlbumDetails> album(String id, {bool refresh = false}) async {
    final body = await _getPage(pagePath('album', id), maxAge: const Duration(days: 2), refresh: refresh);
    final doc = html_parser.parse(body);
    final raw = _clean(doc.querySelector('h1')?.text ?? '');
    final year = RegExp(r'(19|20)\d{2}').allMatches(raw).map((m) => m.group(0)).lastOrNull;
    var title = _stripPrefix(raw);
    if (year != null && title.endsWith(year)) title = title.substring(0, title.length - year.length).trim();
    // The /n/ section writes a missing year as " 0" ("وصاف 0").
    title = title.replaceFirst(RegExp(r'\s+0$'), '');
    // The older section's pages also link the site menu's "singers" (sad songs…):
    // its own singer links are the /a/ ones.
    // The site's menu also links its collections as "singers" (حزينه، منوعات…),
    // sometimes before the album's own singer: those are skipped.
    final singerLink = doc.querySelector('h1 a[href*="/singer/"]') ??
        (isArchiveId(id) ? _realSingerLink(doc, pagePath('singer', id).startsWith('/n/') ? '/n/singer/' : '/a/singer/') : null) ??
        _realSingerLink(doc, '/singer/');
    final singerName = singerLink == null ? null : _stripPrefix(_clean(singerLink.text));
    final singerId = _idFrom(singerLink?.attributes['href'], 'singer');
    final image = cleanImage(_absolute(_meta(doc, 'og:image')), ownerId: singerId);
    final songs = _extractSongs(doc,
        singer: singerName, singerId: singerId, fallbackImage: image, album: title.isEmpty ? null : title);
    return AlbumDetails(
      album: Album(id: id, title: title.isEmpty ? 'ألبوم' : title, year: year, image: image),
      songs: songs,
      singerName: singerName,
      singerId: singerId,
      image: image,
    );
  }

  /// Like [resolveSong], but makes sure the link still answers. Old links
  /// (kept with recent, liked and playlist songs, or from a song page read
  /// weeks ago) can stop working when the site moves its files; then the
  /// song page is read again for the new link.
  Future<Song> resolveWorking(Song song) async {
    if (song.id.startsWith('u:')) return song; // «أغانيي»: its own link or file
    final r = await resolveSong(song);
    final url = r.audioUrl;
    if (url == null) return resolveSong(song, fresh: true);
    final status = await _linkStatus(url);
    if (status == null || status == 200 || status == 206) return r; // fine, or no way to tell (offline)
    return resolveSong(song, fresh: true);
  }

  /// The HTTP status for the first bytes of [url], or null if unreachable.
  Future<int?> _linkStatus(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      audioHeaders.forEach(req.headers.set);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
      final res = await req.close().timeout(const Duration(seconds: 10));
      await res.drain<void>().catchError((_) {});
      return res.statusCode;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Fills in the MP3 link (and better details) from the song's own page.
  /// The song's audio link. With [fresh], the link kept with the song (in
  /// recent, liked or a playlist) is ignored and the song page is read again,
  /// for when an old link stopped working.
  Future<Song> resolveSong(Song song, {bool fresh = false}) async {
    if (song.id.startsWith('u:')) return song; // «أغانيي»: its own link or file
    if (!fresh) {
      if (song.audioUrl != null && song.audioUrl!.isNotEmpty) return song;
      final cached = _songIndex[song.id];
      if (cached?.audioUrl != null) return song.merge(cached!);
    }
    final body = await _getPage(pagePath('song', song.id), maxAge: const Duration(days: 60), refresh: fresh);
    final doc = html_parser.parse(body);
    var audio = _meta(doc, 'og:audio') ?? _meta(doc, 'og:audio:url') ?? _meta(doc, 'og:audio:secure_url');
    audio ??= doc.querySelector('audio source')?.attributes['src'] ?? doc.querySelector('audio')?.attributes['src'];
    audio ??= doc
        .querySelectorAll('a[href]')
        .map((a) => a.attributes['href']!)
        .where((h) => h.toLowerCase().endsWith('.mp3'))
        .firstOrNull;
    if (audio == null) throw ApiException('لم يتم العثور على رابط الأغنية');
    final rawSinger = _meta(doc, 'og:audio:artist') ?? _meta(doc, 'music:musician');
    final singerName = rawSinger == null ? null : _stripPrefix(rawSinger);
    Element? singerLink;
    for (final a in doc.querySelectorAll('a[href*="/singer/"]')) {
      if (singerName != null && _clean(a.text).contains(singerName)) {
        singerLink = a;
        break;
      }
      if (!isPseudoSingerName(_stripPrefix(_clean(a.text)))) singerLink ??= a;
    }
    final albumName = _meta(doc, 'og:audio:album');
    _readAlbum(doc, song.id);
    final rawTitle = _meta(doc, 'og:audio:title');
    final resolvedSingerId = _idFrom(singerLink?.attributes['href'], 'singer') ?? song.singerId;
    final resolved = song.merge(Song(
      id: song.id,
      title: rawTitle == null ? song.title : _stripPrefix(rawTitle),
      singer: singerName ?? '',
      singerId: resolvedSingerId,
      album: albumName == null ? null : _stripPrefix(albumName),
      image: cleanImage(_absolute(_meta(doc, 'og:image')), ownerId: resolvedSingerId),
      durationSec: _durationFrom(_clean(doc.body?.text ?? '')),
      audioUrl: _absolute(audio)?.replaceAll(' ', '%20'),
    ));
    _indexSongs([resolved]);
    _extractSongs(doc); // related songs feed the search index
    return resolved;
  }

  final Map<String, (String, String)> _songAlbum = {};

  /// The album a song is on (its id and title), from the song's page; null
  /// when the page names none.
  Future<(String, String)?> albumOfSong(Song song) async {
    if (song.id.startsWith('u:')) return null;
    if (_songAlbum.containsKey(song.id)) return _songAlbum[song.id];
    final body = await _getPage(pagePath('song', song.id), maxAge: const Duration(days: 60));
    _readAlbum(html_parser.parse(body), song.id);
    return _songAlbum[song.id];
  }

  void _readAlbum(Document doc, String songId) {
    final raw = _meta(doc, 'og:audio:album');
    final albumName = raw == null ? '' : _stripPrefix(raw);
    // The album is the breadcrumb link; the menu's album links are others.
    var link = doc.querySelector('a[itemprop="item"][href*="/album/"]');
    if (link == null && albumName.isNotEmpty) {
      final name = normalizeArabic(albumName.replaceFirst(RegExp(r'^ألبوم\s+'), ''));
      link = doc
          .querySelectorAll('a[href*="/album/"]')
          .where((a) => name.isNotEmpty && normalizeArabic(_clean(a.text)).contains(name))
          .firstOrNull;
    }
    final id = _idFrom(link?.attributes['href'], 'album');
    if (id != null) _songAlbum[songId] = (id, albumName);
  }

  /// Songs the site lists as related on a song's page (used for "song radio").
  Future<List<Song>> relatedSongs(String songId) async {
    final body = await _getPage(pagePath('song', songId), maxAge: const Duration(days: 60));
    return _extractSongs(html_parser.parse(body)).where((s) => s.id != songId).toList();
  }
}
