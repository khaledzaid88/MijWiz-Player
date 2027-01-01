import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../catalog/catalog_store.dart';
import '../data/catalog_api.dart';
import 'package:http/http.dart' as http;

import '../platform/desktop.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_channel.dart';

class UpdateInfo {
  const UpdateInfo({
    required this.build,
    required this.assetUrl,
    required this.downloadUrl,
    required this.size,
    this.version,
    this.notes = const [],
  });

  /// Internal build number (what decides that it's newer).
  final int build;

  /// The version people see, such as "2.1" (null for old "build-N" releases).
  final String? version;

  /// The release's "what's new" lines.
  final List<String> notes;

  String get label => version ?? '$build';
  final String assetUrl; // API address (needs the token if the repository is private)
  final String downloadUrl; // direct link (works without a token for a public repository)
  final int size;
}

/// Checks the GitHub repository for a newer build and installs it over the
/// current app (same signing key, so liked songs and playlists stay).
/// The repository is public, so no token is needed; an optional token is
/// still used if one was saved (for a private repository).
class Updater extends ChangeNotifier {
  static const String repo = 'khaledzaid88/MijWiz-Player';
  static const _kToken = 'gh_token';
  static const _kLastCheck = 'update_last_check';
  static const _kLastRun = 'last_run_version';
  static const String whatsNewPage = 'https://khaledzaid88.github.io/MijWiz-Player/whats-new/';

  /// The "ما الجديد؟" page, opened at [version] when given.
  static Uri whatsNewUri([String? version]) =>
      Uri.parse(version == null || version.isEmpty ? whatsNewPage : '$whatsNewPage#v$version');

  static Future<void> openWhatsNew([String? version]) async {
    try {
      await launchUrl(whatsNewUri(version), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// Phone notification when a new version is out (checked by Android every few hours).
  bool notifyUpdates = true;

  Future<void> setNotifyUpdates(bool on) async {
    notifyUpdates = on;
    notifyListeners();
    await AppChannel.setUpdateNotifications(on);
  }

  /// The version this install was before, when MijWiz has just been updated.
  String? updatedFrom;

  /// Old versions were named "1.0.<build>"; newer ones "2.0", "2.6.1"…
  static bool _oldScheme(String v) => v.startsWith('1.0.');

  /// "2.6.1", or the build number for old "1.0.<build>" versions.
  String get currentLabel => _oldScheme(currentVersion) ? '$currentBuild' : currentVersion;

  /// The version people see (null for old "1.0.<build>" versions).
  String? get currentShortVersion => _oldScheme(currentVersion) ? null : currentVersion;

  late SharedPreferences _prefs;
  String? _token;
  int currentBuild = 0;
  String currentVersion = '';

  UpdateInfo? available;
  bool checking = false;
  double? progress; // 0..1 while downloading
  String? error;

  bool get hasToken => _token != null && _token!.isNotEmpty;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _token = _prefs.getString(_kToken);
    try {
      final info = await PackageInfo.fromPlatform();
      currentVersion = info.version;
      // Old versions were named "1.0.<build>"; newer ones are "2.0", "2.1"… and the
      // build comes from the version code, to which Flutter adds 1000 × (chip type)
      // in per-chip APKs (arm64 → +2000).
      final code = int.tryParse(info.buildNumber) ?? 0;
      final parts = info.version.split('.');
      currentBuild = (_oldScheme(info.version) && parts.length >= 3 ? int.tryParse(parts.last) : null) ?? (code % 1000);
    } catch (_) {}
    final last = _prefs.getString(_kLastRun);
    if (currentVersion.isNotEmpty && last != currentVersion) {
      // Older versions didn't record themselves: an onboarded install is an update.
      if (last != null || (_prefs.getBool('onboarded_v1') ?? false)) updatedFrom = last ?? '';
      await _prefs.setString(_kLastRun, currentVersion);
    }
    notifyUpdates = await AppChannel.updateNotificationsEnabled();
  }

  Future<void> setToken(String token) async {
    _token = token.trim();
    await _prefs.setString(_kToken, _token!);
    notifyListeners();
  }

  Future<void> clearToken() async {
    _token = null;
    available = null;
    await _prefs.remove(_kToken);
    notifyListeners();
  }

  /// True when an automatic check is due (at most twice a day).
  bool get autoCheckDue {
    final last = _prefs.getInt(_kLastCheck) ?? 0;
    return DateTime.now().millisecondsSinceEpoch - last > const Duration(hours: 12).inMilliseconds;
  }

  Map<String, String> get _headers => {
        if (hasToken) 'Authorization': 'Bearer $_token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  /// Returns the newer build if there is one.
  Future<UpdateInfo?> check() async {
    checking = true;
    error = null;
    notifyListeners();
    try {
      // GitHub's release list isn't in date order, so read the whole list
      // (and "latest" too) and pick the highest build number.
      final resp = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=100'), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode == 401) throw Exception('مفتاح GitHub المحفوظ غير صالح');
      if (resp.statusCode == 403) throw Exception('تم تجاوز عدد مرات التحقق مؤقتاً، حاول بعد قليل');
      if (resp.statusCode == 404) throw Exception('المستودع غير متاح (ربما أصبح خاصاً: أضف مفتاح GitHub)');
      if (resp.statusCode != 200) throw Exception('تعذر التحقق من التحديثات (${resp.statusCode})');
      await _prefs.setInt(_kLastCheck, DateTime.now().millisecondsSinceEpoch);
      UpdateInfo? best;
      final releases = List<Map<String, dynamic>>.of(jsonDecodeList(resp.body));
      try {
        final latest = await http
            .get(Uri.parse('https://api.github.com/repos/$repo/releases/latest'), headers: _headers)
            .timeout(const Duration(seconds: 20));
        if (latest.statusCode == 200) {
          final m = jsonDecode(latest.body);
          if (m is Map) releases.add(Map<String, dynamic>.from(m));
        }
      } catch (_) {}
      for (final r in releases) {
        final tag = (r['tag_name'] ?? '').toString();
        final m = RegExp(r'build-(\d+)').firstMatch(tag);
        if (m == null) continue;
        final build = int.parse(m.group(1)!);
        final version = RegExp(r'^v(\d+(?:\.\d+)+)').firstMatch(tag)?.group(1);
        final notes = (r['body'] ?? '')
            .toString()
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.startsWith('- '))
            .map((l) => l.substring(2).trim())
            .toList();
        final assets = (r['assets'] as List? ?? const []);
        for (final a in assets) {
          final name = (a['name'] ?? '').toString();
          // The phone takes the APK; Windows takes the installer.
          if (!name.endsWith(isDesktop ? '-Setup.exe' : '.apk')) continue;
          if (best == null || build > best.build) {
            best = UpdateInfo(
              build: build,
              assetUrl: a['url'].toString(),
              downloadUrl: (a['browser_download_url'] ?? '').toString(),
              size: (a['size'] as num?)?.toInt() ?? 0,
              version: version,
              notes: notes,
            );
          }
        }
      }
      available = (best != null && best.build > currentBuild) ? best : null;
      return available;
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  /// Downloads the newest weekly catalogue if it changed since the last one.
  Future<bool> updateCatalog(CatalogStore catalog, CatalogApi api) async {
    try {
      final resp = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases/tags/catalog'), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) return false;
      final release = jsonDecode(resp.body) as Map<String, dynamic>;
      final assets = (release['assets'] as List? ?? const []).whereType<Map>().toList();
      // catalog2: the catalogue with the site's older section merged in
      // (MijWiz 3.1+); catalog: the main section only, for older versions.
      // catalog3 also has the site's /n/ section (MijWiz 3.2+).
      final asset = assets.where((a) => a['name'] == 'catalog3.json.gz').firstOrNull ??
          assets.where((a) => a['name'] == 'catalog2.json.gz').firstOrNull ??
          assets.where((a) => a['name'] == 'catalog.json.gz').firstOrNull;
      if (asset == null) return false;
      final stamp = (asset['updated_at'] ?? '').toString();
      if (stamp.isEmpty || stamp == catalog.installedStamp) return false;
      final bytes = await _download(asset['url'].toString(), (asset['browser_download_url'] ?? '').toString());
      return await catalog.installUpdate(bytes, stamp, api);
    } catch (_) {
      return false;
    }
  }

  /// Fresh listen counts for «الرائج الآن» (trending.json.gz, read twice a
  /// day), when newer than the ones the app has.
  Future<bool> updateTrending(CatalogStore catalog) async {
    try {
      if (!catalog.ready) return false;
      final resp = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases/tags/catalog'), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) return false;
      final release = jsonDecode(resp.body) as Map<String, dynamic>;
      final asset = (release['assets'] as List? ?? const [])
          .whereType<Map>()
          .where((a) => a['name'] == 'trending.json.gz')
          .firstOrNull;
      if (asset == null) return false;
      final stamp = (asset['updated_at'] ?? '').toString();
      if (stamp.isEmpty || stamp == catalog.trendingStamp) return false;
      final bytes = await _download(asset['url'].toString(), (asset['browser_download_url'] ?? '').toString());
      return await catalog.installTrending(bytes, stamp);
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List> _download(String assetUrl, String directUrl) async {
    final client = http.Client();
    try {
      if (!hasToken && directUrl.isNotEmpty) {
        final r = await client.get(Uri.parse(directUrl));
        if (r.statusCode != 200) throw Exception('download failed (${r.statusCode})');
        return r.bodyBytes;
      }
      final first = http.Request('GET', Uri.parse(assetUrl))
        ..followRedirects = false
        ..headers.addAll({'Authorization': 'Bearer $_token', 'Accept': 'application/octet-stream'});
      var resp = await client.send(first);
      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        final location = resp.headers['location'];
        await resp.stream.drain<void>();
        if (location == null) throw Exception('no download link');
        resp = await client.send(http.Request('GET', Uri.parse(location)));
      }
      if (resp.statusCode != 200) throw Exception('download failed (${resp.statusCode})');
      return await resp.stream.toBytes();
    } finally {
      client.close();
    }
  }

  /// Downloads the APK and opens Android's installer.
  Future<bool> downloadAndInstall(UpdateInfo u) async {
    error = null;
    progress = 0;
    notifyListeners();
    final client = http.Client();
    try {
      http.StreamedResponse resp;
      if (!hasToken && u.downloadUrl.isNotEmpty) {
        // Public repository: the direct link works as it is.
        resp = await client.send(http.Request('GET', Uri.parse(u.downloadUrl)));
      } else {
        final first = http.Request('GET', Uri.parse(u.assetUrl))
          ..followRedirects = false
          ..headers.addAll({'Authorization': 'Bearer $_token', 'Accept': 'application/octet-stream'});
        resp = await client.send(first);
      }
      // With a token, GitHub answers with a redirect to a temporary download
      // link that must be fetched without the key.
      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        final location = resp.headers['location'];
        await resp.stream.drain<void>();
        if (location == null) throw Exception('رابط التنزيل غير متوفر');
        resp = await client.send(http.Request('GET', Uri.parse(location)));
      }
      if (resp.statusCode != 200) throw Exception('تعذر تنزيل التحديث (${resp.statusCode})');
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${isDesktop ? 'MijWiz-Setup.exe' : 'MijWiz-update.apk'}');
      final sink = file.openWrite();
      final total = resp.contentLength ?? u.size;
      var received = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          progress = received / total;
          notifyListeners();
        }
      }
      await sink.close();
      progress = null;
      notifyListeners();
      if (isDesktop) {
        // The installer replaces MijWiz and opens it again; this copy closes.
        await Process.start(file.path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART'],
            mode: ProcessStartMode.detached);
        Future<void>.delayed(const Duration(milliseconds: 600), () => exit(0));
        return true;
      }
      final result = await AppChannel.installApk(file.path);
      if (result == 'permission') {
        throw Exception('اسمح لمِجوِز بتثبيت التطبيقات من صفحة الإعدادات اللي انفتحت، وبعدها اضغط «تحديث الآن» مرة ثانية.');
      }
      return true;
    } catch (e) {
      progress = null;
      error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    } finally {
      client.close();
    }
  }
}

List<Map<String, dynamic>> jsonDecodeList(String body) {
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return const [];
  }
  if (decoded is! List) return const [];
  return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}
