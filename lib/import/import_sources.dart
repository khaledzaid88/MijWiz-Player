import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// One song as another app lists it. [parts] is usually [title, singer];
/// when [ordered] is false we don't know which part is which.
class ImportedTrack {
  ImportedTrack(this.parts, {this.ordered = true});

  final List<String> parts;
  final bool ordered;

  String get label => parts.where((p) => p.trim().isNotEmpty).join(' — ');
  String get key => parts.map((p) => p.trim().toLowerCase()).join('|');
}

class ImportedPlaylist {
  ImportedPlaylist({required this.name, required this.source, required this.tracks});

  String name;
  final String source;
  final List<ImportedTrack> tracks;
}

class ImportException implements Exception {
  ImportException(this.message, {this.page});

  final String message;

  /// A page worth opening inside MijWiz to read the songs from.
  final Uri? page;

  @override
  String toString() => message;
}

class _Page {
  _Page(this.url, this.body, {this.appLink});
  final Uri url;
  final String body;

  /// A redirect to an app link (anghami://…, intent://…) that we didn't follow.
  final String? appLink;
}

/// Reads public playlist links from other music apps — names only.
class PlaylistImporter {
  static const _ua = 'Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';
  static const int maxTracks = 1500;

  static final RegExp _urlRe = RegExp(r'''https?://[^\s<>"'،]+''', caseSensitive: false);

  /// The first link inside shared text ("Listen to … on Anghami https://…").
  static Uri? findUrl(String text) {
    final m = _urlRe.firstMatch(text);
    if (m == null) return null;
    var s = m.group(0)!;
    while (s.isNotEmpty && '.,;:!?)]}»'.contains(s[s.length - 1])) {
      s = s.substring(0, s.length - 1);
    }
    return Uri.tryParse(s);
  }

  static String serviceName(Uri u) {
    final h = u.host.toLowerCase();
    if (h.contains('anghami')) return 'أنغامي';
    if (h.contains('spotify')) return 'سبوتيفاي';
    if (h.contains('deezer') || h.startsWith('dzr.')) return 'ديزر';
    if (h.contains('apple.com')) return 'آبل ميوزك';
    if (h.contains('youtube') || h.contains('youtu.be')) return 'يوتيوب';
    if (h.contains('soundcloud')) return 'ساوند كلاود';
    return h.replaceFirst('www.', '');
  }

  // ---------------------------------------------------------------- links

  static Future<ImportedPlaylist> fromUrl(Uri url) async {
    final service = serviceName(url);
    final host = url.host.toLowerCase();
    ImportedPlaylist? result;
    if (host.contains('deezer') || host.startsWith('dzr.')) {
      result = await _deezer(url);
    } else if (host.contains('spotify')) {
      result = await _spotify(url);
    } else if (host.contains('youtube') || host.contains('youtu.be')) {
      result = await _youtube(url);
    } else if (host.contains('anghami')) {
      result = await _anghami(url);
    } else {
      final page = await _get(url);
      result = parsePage(page.body, page.url, source: service);
      if (result == null) {
        throw ImportException('لم نجد أغاني في هذه الصفحة.', page: page.url);
      }
    }
    if (result.tracks.isEmpty) {
      throw ImportException('القائمة فارغة أو خاصة. تأكد أنها عامة ثم حاول مجدداً.', page: url);
    }
    if (result.name.trim().isEmpty) result.name = 'قائمة من $service';
    return result;
  }

  static final RegExp _kindId = RegExp(r'/(playlist|album)/([A-Za-z0-9]+)');

  static Future<ImportedPlaylist> _deezer(Uri url) async {
    var m = _kindId.firstMatch(url.path);
    if (m == null) {
      final page = await _get(url);
      m = _kindId.firstMatch(page.url.path) ?? _kindId.firstMatch(page.appLink ?? '') ?? _kindId.firstMatch(page.body);
    }
    if (m == null) throw ImportException('هذا الرابط ليس قائمة أو ألبوماً على ديزر.');
    final kind = m.group(1)!, id = m.group(2)!;
    final j = await _getJson(Uri.parse('https://api.deezer.com/$kind/$id'));
    if (j['error'] != null) throw ImportException('القائمة غير متاحة. تأكد أنها عامة.');
    final tracks = <ImportedTrack>[];
    void addAll(dynamic data) {
      for (final t in (data as List? ?? const [])) {
        if (t is! Map) continue;
        final title = (t['title_short'] ?? t['title'] ?? '').toString();
        final artist = (t['artist'] is Map ? t['artist']['name'] : '')?.toString() ?? '';
        if (title.isNotEmpty) tracks.add(ImportedTrack([title, artist]));
      }
    }

    final node = j['tracks'];
    if (node is Map) {
      addAll(node['data']);
      var next = node['next']?.toString();
      while (next != null && next.isNotEmpty && tracks.length < maxTracks) {
        final more = await _getJson(Uri.parse(next));
        addAll(more['data']);
        next = more['next']?.toString();
      }
    }
    return ImportedPlaylist(name: (j['title'] ?? '').toString(), source: 'ديزر', tracks: tracks);
  }

  static Future<ImportedPlaylist> _spotify(Uri url) async {
    final re = RegExp(r'/(playlist|album|track)/([A-Za-z0-9]+)');
    var m = re.firstMatch(url.path);
    if (m == null) {
      // spotify.link short links
      final page = await _get(url);
      m = re.firstMatch(page.url.path) ??
          RegExp(r'open\.spotify\.com/(playlist|album|track)/([A-Za-z0-9]+)').firstMatch(page.body);
    }
    if (m == null) throw ImportException('هذا الرابط ليس قائمة على سبوتيفاي.');
    final embed = Uri.parse('https://open.spotify.com/embed/${m.group(1)}/${m.group(2)}');
    final page = await _get(embed);
    final result = parsePage(page.body, page.url, source: 'سبوتيفاي');
    if (result != null) return result;
    final open = Uri.parse('https://open.spotify.com/${m.group(1)}/${m.group(2)}');
    final page2 = await _get(open);
    return parsePage(page2.body, page2.url, source: 'سبوتيفاي') ??
        (throw ImportException('لم نتمكن من قراءة القائمة مباشرة.', page: open));
  }

  static Future<ImportedPlaylist> _youtube(Uri url) async {
    final list = url.queryParameters['list'];
    if (list == null || list.isEmpty) throw ImportException('هذا الرابط ليس قائمة تشغيل على يوتيوب.');
    final page = await _get(Uri.parse('https://www.youtube.com/playlist?list=$list&hl=ar'));
    return parsePage(page.body, page.url, source: 'يوتيوب') ??
        (throw ImportException('لم نتمكن من قراءة القائمة مباشرة.', page: page.url));
  }

  static final RegExp _anghamiId =
      RegExp(r'(?:play\.anghami\.com|anghami:/|anghami\.com)/(playlist|album)/(\d+)', caseSensitive: false);

  /// open.anghami.com short links lead to play.anghami.com/playlist/<id>.
  static Uri? anghamiPage(String text) {
    final m = _anghamiId.firstMatch(text);
    return m == null ? null : Uri.parse('https://play.anghami.com/${m.group(1)!.toLowerCase()}/${m.group(2)}');
  }

  static Future<ImportedPlaylist> _anghami(Uri url) async {
    var target = anghamiPage(url.toString());
    if (target == null) {
      final page = await _get(url);
      target = anghamiPage(page.url.toString()) ?? anghamiPage(page.appLink ?? '') ?? anghamiPage(page.body);
      if (target == null) {
        final direct = parsePage(page.body, page.url, source: 'أنغامي');
        if (direct != null) return direct;
        throw ImportException('لم نتمكن من فتح الرابط.', page: page.url);
      }
    }
    final page = await _get(target);
    final result = parsePage(page.body, page.url, source: 'أنغامي');
    if (result != null) return result;
    throw ImportException('أنغامي لا تعرض القائمة إلا داخل الصفحة.', page: target);
  }

  // ---------------------------------------------------------------- pages

  /// Finds a song list in a page's embedded data (JSON-LD, Next.js data,
  /// app state, YouTube's initial data).
  static ImportedPlaylist? parsePage(String body, Uri url, {required String source}) {
    dom.Document doc;
    try {
      doc = html_parser.parse(body);
    } catch (_) {
      return null;
    }
    final blobs = <String>[];
    for (final s in doc.querySelectorAll('script')) {
      final type = (s.attributes['type'] ?? '').toLowerCase();
      final id = s.attributes['id'] ?? '';
      final text = s.text;
      if (text.length < 40) continue;
      if (type.contains('json') || id == '__NEXT_DATA__' || id == 'serialized-server-data') {
        blobs.add(text);
      } else if (text.contains('ytInitialData')) {
        final m = RegExp(r'ytInitialData\s*=\s*(\{.+?\})\s*;\s*$', dotAll: true).firstMatch(text.trim());
        if (m != null) blobs.add(m.group(1)!);
      }
    }
    final best = tracksFromJsonBlobs(blobs, youtube: url.host.contains('youtube'));
    if (best.tracks.isEmpty) return null;
    final name = best.name ?? _metaName(doc) ?? '';
    return ImportedPlaylist(name: cleanName(name), source: source, tracks: best.tracks);
  }

  static String? _metaName(dom.Document doc) {
    for (final sel in const ['meta[property="og:title"]', 'meta[name="twitter:title"]']) {
      final c = doc.querySelector(sel)?.attributes['content'];
      if (c != null && c.trim().isNotEmpty) return c;
    }
    final t = doc.querySelector('title')?.text;
    return t != null && t.trim().isNotEmpty ? t : null;
  }

  static String cleanName(String s) {
    var n = s.trim();
    n = n.split(RegExp(r'\s+\|\s+')).first;
    n = n.replaceAll(RegExp(r'\s*[-–]\s*(?:playlist|album|قائمة|ألبوم).*$', caseSensitive: false), '');
    n = n.replaceAll(
        RegExp(r'\s+(?:on|في|على)\s+(?:Apple Music|Spotify|Anghami|Deezer|YouTube|أنغامي).*$', caseSensitive: false), '');
    n = n.replaceAll(RegExp(r'\s*-\s*YouTube$'), '');
    return n.trim();
  }

  static ({List<ImportedTrack> tracks, String? name}) tracksFromJsonBlobs(List<String> blobs, {bool youtube = false}) {
    final best = _Best();
    for (var raw in blobs) {
      raw = raw.trim();
      if (raw.startsWith('{&q;') || raw.startsWith('[&q;')) {
        // Angular transfer state
        raw = raw
            .replaceAll('&q;', '"')
            .replaceAll('&s;', "'")
            .replaceAll('&l;', '<')
            .replaceAll('&g;', '>')
            .replaceAll('&a;', '&');
      }
      dynamic data;
      try {
        data = jsonDecode(raw);
      } catch (_) {
        continue;
      }
      if (data is String && (data.startsWith('{') || data.startsWith('['))) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      if (data is List) _consider(data, null, best, youtube);
      _walk(data, best, 0, youtube);
    }
    return (tracks: best.tracks, name: best.name);
  }

  static void _walk(dynamic node, _Best best, int depth, bool youtube) {
    if (depth > 60) return;
    if (node is Map) {
      for (final v in node.values) {
        if (v is List && v.isNotEmpty) _consider(v, node, best, youtube);
        if (v is Map || v is List) _walk(v, best, depth + 1, youtube);
      }
    } else if (node is List) {
      for (final v in node) {
        if (v is Map || v is List) _walk(v, best, depth + 1, youtube);
      }
    }
  }

  static void _consider(List list, Map? owner, _Best best, bool youtube) {
    var maps = 0;
    final out = <ImportedTrack>[];
    for (final item in list) {
      if (item is! Map) continue;
      maps++;
      final t = _trackFromMap(_unwrap(item), youtube);
      if (t != null) out.add(t);
    }
    if (maps == 0 || out.length < maps * 0.6 || out.length <= best.tracks.length) return;
    best.tracks = out.take(maxTracks).toList();
    final n = owner == null ? null : (_text(owner['name']) ?? _text(owner['title']));
    best.name = n;
  }

  static Map _unwrap(Map m) {
    var cur = m;
    for (var i = 0; i < 3; i++) {
      if (cur.length == 1 && cur.values.first is Map) {
        cur = cur.values.first as Map;
      } else {
        break;
      }
    }
    return cur;
  }

  static ImportedTrack? _trackFromMap(Map m, bool youtube) {
    final title = _text(m['title']) ??
        _text(m['name']) ??
        _text(m['trackName']) ??
        _text(m['songName']) ??
        _text(m['song_name']);
    if (title == null || title.length > 200) return null;
    final artist = _artist(m['artist']) ??
        _text(m['artistName']) ??
        _artist(m['artists']) ??
        _artist(m['byArtist']) ??
        _artist(m['primaryArtists']) ??
        _text(m['artist_name']) ??
        _text(m['singer']) ??
        _text(m['subtitle']) ??
        _text(m['shortBylineText']);
    if (artist == null || artist.length > 200) return null;
    if (youtube) {
      final channel = artist.replaceAll(RegExp(r'\s*-\s*Topic$|VEVO$|\s*Official$', caseSensitive: false), '').trim();
      final split = title.split(RegExp(r'\s+[-–|]\s+'));
      if (split.length >= 2) return ImportedTrack([split[0], split[1]], ordered: false);
      return ImportedTrack([title, channel]);
    }
    return ImportedTrack([title, artist]);
  }

  static String? _text(dynamic v) {
    if (v == null) return null;
    if (v is String) {
      final s = v.trim();
      return s.isEmpty ? null : s;
    }
    if (v is Map) {
      if (v['simpleText'] != null) return _text(v['simpleText']);
      if (v['runs'] is List) {
        return _text((v['runs'] as List).map((r) => r is Map ? (r['text'] ?? '') : '').join());
      }
      return _text(v['text']) ?? _text(v['name']);
    }
    return null;
  }

  static String? _artist(dynamic v) {
    if (v == null) return null;
    if (v is String || v is Map) return _text(v);
    if (v is List) {
      final names = v.map((e) => e is String ? e : (e is Map ? _text(e['name']) ?? _text(e['title']) : null));
      final s = names.whereType<String>().where((e) => e.trim().isNotEmpty).join(', ');
      return s.isEmpty ? null : s;
    }
    return null;
  }

  // ---------------------------------------------------------------- plain text

  static final RegExp _duration = RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$');

  /// Songs from a page's visible text: each row ends with its length (3:45).
  static List<ImportedTrack> tracksFromPageText(String text) {
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    if (lines.where(_duration.hasMatch).length < 2) return const [];
    final out = <ImportedTrack>[];
    final buf = <String>[];
    for (final l in lines) {
      if (_duration.hasMatch(l)) {
        final parts = buf.length > 3 ? buf.sublist(buf.length - 3) : List<String>.of(buf);
        if (parts.isNotEmpty) out.add(ImportedTrack(parts, ordered: false));
        buf.clear();
      } else if (!_junk(l)) {
        buf.add(l);
      }
    }
    return out;
  }

  static bool _junk(String l) =>
      l.length > 120 || RegExp(r'^[\d\s•·.,#]+$').hasMatch(l) || const {'e', 'E', 'explicit', 'Explicit'}.contains(l);

  /// Song names typed or pasted one per line: "song - singer".
  static List<ImportedTrack> tracksFromList(String text) {
    final fromPage = tracksFromPageText(text);
    if (fromPage.length >= 2) return fromPage;
    final out = <ImportedTrack>[];
    for (var l in text.split('\n')) {
      l = l.trim();
      if (l.isEmpty || _urlRe.hasMatch(l) || _junk(l)) continue;
      l = l.replaceFirst(RegExp(r'^\d+\s*[\.\)\-–:]\s*'), '');
      final parts = l.split(RegExp(r'\s+[-–—|/]\s+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (parts.isEmpty) continue;
      out.add(ImportedTrack(parts.take(3).toList(), ordered: false));
      if (out.length >= maxTracks) break;
    }
    return out;
  }

  // ---------------------------------------------------------------- network

  static Future<_Page> _get(Uri url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = _ua;
    try {
      var current = url;
      String? appLink;
      for (var hop = 0; hop < 8; hop++) {
        final req = await client.getUrl(current);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptLanguageHeader, 'ar,en;q=0.8');
        req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/json;q=0.9,*/*;q=0.8');
        final res = await req.close().timeout(const Duration(seconds: 25));
        if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc == null) break;
          final next = current.resolve(loc);
          if (next.scheme != 'http' && next.scheme != 'https') {
            appLink = loc;
            break;
          }
          current = next;
          continue;
        }
        final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
        if (res.statusCode >= 400) {
          throw ImportException(res.statusCode == 404 ? 'الرابط غير موجود.' : 'الموقع رفض الطلب (${res.statusCode}).',
              page: current);
        }
        return _Page(current, body, appLink: appLink);
      }
      return _Page(current, '', appLink: appLink);
    } on ImportException {
      rethrow;
    } on TimeoutException {
      throw ImportException('انتهت مهلة الاتصال. تأكد من الإنترنت ثم حاول مجدداً.');
    } on SocketException {
      throw ImportException('لا يوجد اتصال بالإنترنت.');
    } on HandshakeException {
      throw ImportException('تعذّر الاتصال الآمن بالموقع.', page: url);
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> _getJson(Uri url) async {
    final page = await _get(url);
    try {
      return Map<String, dynamic>.from(jsonDecode(page.body) as Map);
    } catch (_) {
      throw ImportException('ردّ غير متوقع من الموقع.');
    }
  }
}

class _Best {
  List<ImportedTrack> tracks = const [];
  String? name;
}
