import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../update/app_channel.dart';

/// What a backup file holds, to show before restoring it.
class BackupSummary {
  const BackupSummary({required this.created, required this.liked, required this.playlists, required this.history});
  final DateTime? created;
  final int liked;
  final int playlists;
  final int history;
}

/// A MijWiz backup: one file with the listener's liked songs, playlists,
/// listening history, tag corrections and settings. Restoring merges it into
/// what the phone has; nothing is deleted.
class Backup {
  static const int format = 1;

  static const _kLiked = 'lib_liked';
  static const _kRecent = 'lib_recent';
  static const _kPlaylists = 'lib_playlists';
  static const _kCounts = 'lib_counts';
  static const _kHidden = 'lib_hidden_albums';
  static const _kOverrides = 'tag_overrides_v1';

  /// What belongs to this phone only (downloaded files, update and catalogue state).
  static bool _phoneOnly(String k) =>
      const {'downloads_v1', 'catalog_stamp', 'last_run_version', 'onboarded_v1', 'radio_cache_v1'}.contains(k) ||
      k.startsWith('update_') ||
      k.startsWith('holiday_auto_') ||
      k.startsWith('hidden_images');

  static Future<String> encode() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final data = <String, dynamic>{};
    for (final k in p.getKeys()) {
      if (_phoneOnly(k)) continue;
      final v = p.get(k);
      if (v is String) {
        data[k] = {'t': 's', 'v': v};
      } else if (v is bool) {
        data[k] = {'t': 'b', 'v': v};
      } else if (v is int) {
        data[k] = {'t': 'i', 'v': v};
      } else if (v is double) {
        data[k] = {'t': 'd', 'v': v};
      } else if (v is List) {
        data[k] = {'t': 'l', 'v': v.map((e) => e.toString()).toList()};
      }
    }
    return jsonEncode({'app': 'MijWiz', 'format': format, 'created': DateTime.now().toIso8601String(), 'prefs': data});
  }

  static String fileName() {
    final d = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'MijWiz-backup-${d.year}-${two(d.month)}-${two(d.day)}.mijwiz';
  }

  /// Saves the backup where the person chooses. True when saved.
  static Future<bool> saveAs() async => AppChannel.saveFile(fileName(), await encode());

  /// Sends the backup with the share sheet (WhatsApp, Drive, email…).
  static Future<void> share() async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${fileName()}');
    await f.writeAsString(await encode());
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/octet-stream')], text: 'نسخة احتياطية من MijWiz');
  }

  /// The prefs inside a backup file, or null if it isn't one.
  static Map<String, dynamic>? decode(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['app'] != 'MijWiz' || j['prefs'] is! Map) return null;
      return Map<String, dynamic>.from(j);
    } catch (_) {
      return null;
    }
  }

  static BackupSummary summarize(Map<String, dynamic> backup) {
    final prefs = Map<String, dynamic>.from(backup['prefs'] as Map);
    int count(String key) {
      try {
        final v = (prefs[key] as Map?)?['v'];
        return v is String ? (jsonDecode(v) as List).length : 0;
      } catch (_) {
        return 0;
      }
    }

    return BackupSummary(
      created: DateTime.tryParse((backup['created'] ?? '').toString()),
      liked: count(_kLiked),
      playlists: count(_kPlaylists),
      history: count(_kRecent),
    );
  }

  /// Merges a backup into this phone: liked songs, playlists, history and
  /// counts are combined; settings take the backup's values.
  static Future<void> restore(Map<String, dynamic> backup) async {
    final p = await SharedPreferences.getInstance();
    final prefs = Map<String, dynamic>.from(backup['prefs'] as Map);
    for (final e in prefs.entries) {
      final k = e.key;
      if (_phoneOnly(k) || e.value is! Map) continue;
      final t = (e.value as Map)['t'];
      final v = (e.value as Map)['v'];
      try {
        switch (k) {
          case _kLiked:
            await p.setString(k, _mergeSongLists(p.getString(k), v as String));
          case _kRecent:
            await p.setString(k, _mergeSongLists(p.getString(k), v as String, cap: 80));
          case _kPlaylists:
            await p.setString(k, _mergePlaylists(p.getString(k), v as String));
          case _kCounts:
            final mine = _map(p.getString(k));
            _map(v as String).forEach((id, n) {
              final a = (mine[id] as num?)?.toInt() ?? 0;
              final b = (n as num?)?.toInt() ?? 0;
              mine[id] = a > b ? a : b;
            });
            await p.setString(k, jsonEncode(mine));
          case _kHidden:
          case _kOverrides:
            // The backup fills in what this phone doesn't have.
            final mine = _map(p.getString(k));
            _map(v as String).forEach((key, val) => mine.putIfAbsent(key, () => val));
            await p.setString(k, jsonEncode(mine));
          default:
            if (t == 's') await p.setString(k, v as String);
            if (t == 'b') await p.setBool(k, v as bool);
            if (t == 'i') await p.setInt(k, (v as num).toInt());
            if (t == 'd') await p.setDouble(k, (v as num).toDouble());
            if (t == 'l') await p.setStringList(k, (v as List).map((x) => x.toString()).toList());
        }
      } catch (_) {
        // A part that can't be read is skipped; the rest is restored.
      }
    }
  }

  static Map<String, dynamic> _map(String? raw) {
    if (raw == null) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  static List<dynamic> _list(String? raw) {
    if (raw == null) return [];
    try {
      return List<dynamic>.from(jsonDecode(raw) as List);
    } catch (_) {
      return [];
    }
  }

  /// This phone's songs first, then the backup's ones it doesn't have.
  static String _mergeSongLists(String? mine, String theirs, {int? cap}) {
    final out = _list(mine);
    final ids = out.map((s) => (s as Map)['id'].toString()).toSet();
    for (final s in _list(theirs)) {
      if (s is Map && ids.add(s['id'].toString())) out.add(s);
    }
    return jsonEncode(cap != null && out.length > cap ? out.sublist(0, cap) : out);
  }

  /// Playlists matched by id: songs combined; new playlists added.
  static String _mergePlaylists(String? mine, String theirs) {
    final out = _list(mine).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    for (final pl in _list(theirs).whereType<Map>()) {
      final i = out.indexWhere((m) => m['id'].toString() == pl['id'].toString());
      if (i < 0) {
        out.add(Map<String, dynamic>.from(pl));
        continue;
      }
      final songs = List<dynamic>.from((out[i]['songs'] as List?) ?? const []);
      final ids = songs.map((s) => (s as Map)['id'].toString()).toSet();
      for (final s in (pl['songs'] as List?) ?? const []) {
        if (s is Map && ids.add(s['id'].toString())) songs.add(s);
      }
      out[i]['songs'] = songs;
    }
    return jsonEncode(out);
  }
}
