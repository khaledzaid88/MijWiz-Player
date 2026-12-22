import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_api.dart';
import 'models.dart';

/// Songs saved on the phone for listening without internet.
class DownloadStore extends ChangeNotifier {
  DownloadStore(this.api);

  final CatalogApi api;

  static const _kItems = 'downloads_v1';
  static const _kWifiOnly = 'downloads_wifi_only';

  late SharedPreferences _prefs;
  Directory? _dir;

  /// Downloaded songs, newest first, with their file paths.
  final List<Song> _songs = [];
  final Map<String, String> _paths = {};
  final Map<String, int> _sizes = {};

  /// Songs waiting or downloading, with progress 0..1 (or null while starting).
  final Map<String, double?> progress = {};
  final List<Song> _queue = [];
  bool _running = false;

  final StreamController<String> _messages = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;

  List<Song> get songs => List.unmodifiable(_songs);
  int get count => _songs.length;
  int get totalBytes => _sizes.values.fold(0, (a, b) => a + b);
  bool get busy => _running || _queue.isNotEmpty;
  int get pending => _queue.length + (_running ? 1 : 0);

  bool get wifiOnly => _prefs.getBool(_kWifiOnly) ?? true;
  set wifiOnly(bool v) {
    _prefs.setBool(_kWifiOnly, v);
    notifyListeners();
  }

  bool isDownloaded(String songId) => _paths.containsKey(songId);
  bool isQueued(String songId) => progress.containsKey(songId);
  String? pathOf(String songId) => _paths[songId];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/downloads');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dir = dir;
    } catch (_) {}
    final raw = _prefs.getString(_kItems);
    if (raw == null) return;
    try {
      for (final e in jsonDecode(raw) as List) {
        final m = Map<String, dynamic>.from(e as Map);
        final path = m['path'].toString();
        final f = File(path);
        if (!await f.exists()) continue; // removed outside the app
        final song = Song.fromJson(Map<String, dynamic>.from(m['song'] as Map));
        _songs.add(song);
        _paths[song.id] = path;
        _sizes[song.id] = await f.length();
      }
    } catch (_) {}
  }

  void _save() {
    _prefs.setString(
      _kItems,
      jsonEncode([
        for (final s in _songs) {'song': s.toJson(), 'path': _paths[s.id]},
      ]),
    );
  }

  /// Adds songs to the download queue (already saved or queued ones are skipped).
  int enqueue(Iterable<Song> songs) {
    var added = 0;
    for (final s in songs) {
      if (isDownloaded(s.id) || isQueued(s.id)) continue;
      _queue.add(s);
      progress[s.id] = null;
      added++;
    }
    if (added > 0) {
      notifyListeners();
      unawaited(_run());
    }
    return added;
  }

  void cancelAll() {
    for (final s in _queue) {
      progress.remove(s.id);
    }
    _queue.clear();
    notifyListeners();
  }

  Future<bool> _networkAllowed() async {
    if (!wifiOnly) return true;
    try {
      final r = await Connectivity().checkConnectivity();
      return r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return true;
    }
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    var done = 0;
    var failed = 0;
    try {
      while (_queue.isNotEmpty) {
        if (!await _networkAllowed()) {
          _messages.add('التنزيل متوقف: اتصل بشبكة Wi-Fi أو غيّر الإعداد');
          cancelAll();
          break;
        }
        final song = _queue.removeAt(0);
        try {
          await _download(song);
          done++;
        } catch (_) {
          failed++;
        } finally {
          progress.remove(song.id);
          notifyListeners();
        }
      }
    } finally {
      _running = false;
      notifyListeners();
    }
    if (done + failed > 1 || failed > 0) {
      _messages.add(failed == 0 ? 'اكتمل تنزيل $done أغنية' : 'تم تنزيل $done، وتعذر تنزيل $failed');
    } else if (done == 1) {
      _messages.add('تم التنزيل، يمكنك سماعها دون إنترنت');
    }
  }

  Future<void> _download(Song song) async {
    final dir = _dir;
    if (dir == null) throw StateError('no storage');
    final resolved = await api.resolveWorking(song);
    final url = resolved.audioUrl;
    if (url == null) throw StateError('no link');
    if (!url.startsWith('http')) throw StateError('already on the phone');
    final client = http.Client();
    final tmp = File('${dir.path}/${song.id}.part');
    try {
      final req = http.Request('GET', Uri.parse(url));
      if (!song.id.startsWith('u:')) req.headers.addAll(CatalogApi.audioHeaders);
      final resp = await client.send(req).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) throw StateError('HTTP ${resp.statusCode}');
      final total = resp.contentLength ?? 0;
      final sink = tmp.openWrite();
      var received = 0;
      var lastNotify = DateTime.now();
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && DateTime.now().difference(lastNotify).inMilliseconds > 250) {
          progress[song.id] = received / total;
          lastNotify = DateTime.now();
          notifyListeners();
        }
      }
      await sink.close();
      if (received < 10000) throw StateError('file too small');
      final file = await tmp.rename('${dir.path}/${song.id}.mp3');
      final saved = resolved;
      _songs.removeWhere((s) => s.id == song.id);
      _songs.insert(0, saved);
      _paths[song.id] = file.path;
      _sizes[song.id] = received;
      _save();
    } catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<void> remove(String songId) async {
    final path = _paths.remove(songId);
    _sizes.remove(songId);
    _songs.removeWhere((s) => s.id == songId);
    _save();
    notifyListeners();
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  Future<void> removeAll() async {
    final paths = _paths.values.toList();
    _paths.clear();
    _sizes.clear();
    _songs.clear();
    _save();
    notifyListeners();
    for (final p in paths) {
      try {
        await File(p).delete();
      } catch (_) {}
    }
  }
}

String formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}
