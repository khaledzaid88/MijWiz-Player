import 'dart:math';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import '../platform/desktop.dart';

/// The listener's own data: liked songs, playlists, history and play counts.
class LibraryStore extends ChangeNotifier {
  late SharedPreferences _prefs;

  final List<Song> liked = [];
  final List<Song> recent = [];
  final List<Playlist> playlists = [];
  final Map<String, int> playCounts = {};
  final Set<String> _likedIds = {};
  final Map<String, String> hiddenAlbums = {}; // id -> title

  static const _kLiked = 'lib_liked';
  static const _kRecent = 'lib_recent';
  static const _kPlaylists = 'lib_playlists';
  static const _kCounts = 'lib_counts';
  static const _kHiddenAlbums = 'lib_hidden_albums';
  static const _kAutoplay = 'autoplay_similar';
  static const _kFade = 'fade_seconds';

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _loadPersonal();
    liked
      ..clear()
      ..addAll(_readSongs(_kLiked));
    _likedIds
      ..clear()
      ..addAll(liked.map((s) => s.id));
    recent
      ..clear()
      ..addAll(_readSongs(_kRecent));
    playlists.clear();
    final rawPl = _prefs.getString(_kPlaylists);
    if (rawPl != null) {
      try {
        for (final e in jsonDecode(rawPl) as List) {
          playlists.add(Playlist.fromJson(Map<String, dynamic>.from(e as Map)));
        }
      } catch (_) {}
    }
    hiddenAlbums.clear();
    final rawHidden = _prefs.getString(_kHiddenAlbums);
    if (rawHidden != null) {
      try {
        (jsonDecode(rawHidden) as Map).forEach((k, v) => hiddenAlbums[k.toString()] = v.toString());
      } catch (_) {}
    }
    playCounts.clear();
    final rawCounts = _prefs.getString(_kCounts);
    if (rawCounts != null) {
      try {
        (jsonDecode(rawCounts) as Map).forEach((k, v) => playCounts[k.toString()] = (v as num).toInt());
      } catch (_) {}
    }
  }

  /// Reads everything again (after a restore or a sync from another phone).
  Future<void> reload() async {
    await load();
    notifyListeners();
  }

  List<Song> _readSongs(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => Song.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  void _writeSongs(String key, List<Song> songs) {
    _prefs.setString(key, jsonEncode(songs.map((s) => s.toJson()).toList()));
  }

  void _writePlaylists() {
    _prefs.setString(_kPlaylists, jsonEncode(playlists.map((p) => p.toJson()).toList()));
  }


  // ================================================================ personal (2.6)
  // Taste controls, pins, playlist folders and followed singers. Each is one
  // JSON setting, synced with the account as a whole.

  static const kHiddenSongs = 'taste_hidden_songs';
  static const kHiddenSingers = 'taste_hidden_singers';
  static const kExcludedPlaylists = 'taste_excluded_playlists';
  static const kPins = 'lib_pins';
  static const kFolders = 'lib_folders';
  static const kFollows = 'lib_follows';
  static const _kPrivateUntil = 'private_until';
  static const kMySongs = 'my_songs';
  static const kSongEdits = 'song_edits';
  static const personalKeys = {kHiddenSongs, kHiddenSingers, kExcludedPlaylists, kPins, kFolders, kFollows, kMySongs, kSongEdits};

  /// song id -> {t: title, s: singer, u: hidden until (ms), 0 = for good}
  final Map<String, Map<String, dynamic>> hiddenSongs = {};

  /// singer key -> {n: name, u: until}
  final Map<String, Map<String, dynamic>> hiddenSingers = {};
  final Set<String> excludedPlaylists = {};

  /// Pinned on top: {k: kind (playlist|singer|album|tag|liked|downloads), id, t: title, img}
  final List<Map<String, dynamic>> pins = [];

  /// Playlist folders: {id, n: name, p: [playlist ids]}
  final List<Map<String, dynamic>> folders = [];

  /// singer key -> {n: name, id: singerId, img, known: [song ids], fresh: [song ids], at: ms}
  final Map<String, Map<String, dynamic>> follows = {};

  Map<String, dynamic> _json(String key, Object fallback) {
    try {
      final raw = _prefs.getString(key);
      if (raw == null) return {'v': fallback};
      return {'v': jsonDecode(raw)};
    } catch (_) {
      return {'v': fallback};
    }
  }

  void _loadPersonal() {
    Map<String, Map<String, dynamic>> mapOf(String key) {
      final v = _json(key, const {})['v'];
      final out = <String, Map<String, dynamic>>{};
      if (v is Map) v.forEach((k, e) => out[k.toString()] = Map<String, dynamic>.from(e as Map));
      return out;
    }

    List<Map<String, dynamic>> listOf(String key) {
      final v = _json(key, const [])['v'];
      return [if (v is List) for (final e in v) Map<String, dynamic>.from(e as Map)];
    }

    hiddenSongs
      ..clear()
      ..addAll(mapOf(kHiddenSongs));
    hiddenSingers
      ..clear()
      ..addAll(mapOf(kHiddenSingers));
    excludedPlaylists
      ..clear()
      ..addAll([for (final e in (_json(kExcludedPlaylists, const [])['v'] as List? ?? const [])) e.toString()]);
    pins
      ..clear()
      ..addAll(listOf(kPins));
    folders
      ..clear()
      ..addAll(listOf(kFolders));
    follows
      ..clear()
      ..addAll(mapOf(kFollows));
    _mySongs
      ..clear()
      ..addAll(listOf(kMySongs));
    songEdits
      ..clear()
      ..addAll(mapOf(kSongEdits));
  }

  // ---------------------------------------------------------------- «أغانيي»

  /// Songs Khaled added himself (from the phone or a link). Kept with his
  /// account only, for playing in the app. Ids start with "u:". A song from
  /// the phone carries this phone's id and shows only on this phone.
  final List<Map<String, dynamic>> _mySongs = [];

  /// Changed title / singer / picture per song id: {"t", "s", "img"}.
  final Map<String, Map<String, dynamic>> songEdits = {};

  static bool isMine(String id) => id.startsWith('u:');

  /// This install's id (not synced), to tell this phone's files apart.
  String get deviceId {
    var id = _prefs.getString('device_id');
    if (id == null) {
      id = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 30).toRadixString(36)}';
      _prefs.setString('device_id', id);
    }
    return id;
  }

  /// «أغانيي» that can play here, newest first.
  List<Song> get mySongs => [
        for (final m in _mySongs.reversed)
          if (m['dev'] == null || m['dev'] == deviceId) display(Song.fromJson(Map<String, dynamic>.from(m['song'] as Map)))
      ];

  /// Adds songs; [local] songs (content:// from this phone) show on this phone only.
  void addMySongs(List<Song> songs, {bool local = false}) {
    for (final s in songs) {
      _mySongs.add({'song': s.toJson(), if (local) 'dev': deviceId, 'at': DateTime.now().millisecondsSinceEpoch});
    }
    _savePersonal(kMySongs, {'v': _mySongs});
  }

  void removeMySong(String id) {
    _mySongs.removeWhere((m) => (m['song'] as Map?)?['id'] == id);
    songEdits.remove(id);
    _savePersonal(kMySongs, {'v': _mySongs});
    _savePersonal(kSongEdits, {'v': songEdits});
  }

  /// The song as Khaled named it (title, singer, picture changed by him).
  Song display(Song s) {
    final e = songEdits[s.id];
    if (e == null) return s;
    final img = e['img'] as String?;
    final imgOk = img != null && img.isNotEmpty && (!isLocalPath(img) || File(img).existsSync());
    return Song(
      id: s.id,
      title: (e['t'] as String?)?.trim().isNotEmpty == true ? e['t'] as String : s.title,
      singer: (e['s'] as String?)?.trim().isNotEmpty == true ? e['s'] as String : s.singer,
      singerId: s.singerId,
      album: s.album,
      image: imgOk ? img : s.image,
      durationSec: s.durationSec,
      listens: s.listens,
      audioUrl: s.audioUrl,
    );
  }

  bool isEdited(String id) => songEdits.containsKey(id);

  void editSong(String id, {String? title, String? singer, String? image, bool clearImage = false}) {
    final e = Map<String, dynamic>.from(songEdits[id] ?? const {});
    if (title != null) e['t'] = title.trim();
    if (singer != null) e['s'] = singer.trim();
    if (image != null) e['img'] = image;
    if (clearImage) e.remove('img');
    e.removeWhere((k, v) => v == null || (v is String && v.isEmpty));
    if (e.isEmpty) {
      songEdits.remove(id);
    } else {
      songEdits[id] = e;
    }
    _savePersonal(kSongEdits, {'v': songEdits});
  }

  void resetEdits(String id) {
    songEdits.remove(id);
    _savePersonal(kSongEdits, {'v': songEdits});
  }

  void _savePersonal(String key, Object value) {
    _prefs.setString(key, jsonEncode(value));
    notifyListeners();
  }

  // ---------------------------------------------------------------- time of day

  static const _kSlotPlays = 'slot_plays';

  /// Part of the day: 0 morning (5–11), 1 noon (11–16), 2 evening (16–20),
  /// 3 night (20–24), 4 late night (0–5).
  static int slotOf(DateTime t) {
    final h = t.hour;
    if (h >= 5 && h < 11) return 0;
    if (h >= 11 && h < 16) return 1;
    if (h >= 16 && h < 20) return 2;
    if (h >= 20) return 3;
    return 4;
  }

  /// What was listened to in each part of the day: slot -> song id -> count.
  Map<int, Map<String, int>> get slotPlays {
    final out = <int, Map<String, int>>{};
    final v = _json(_kSlotPlays, const {})['v'];
    if (v is Map) {
      v.forEach((k, m) {
        final slot = int.tryParse('$k');
        if (slot != null && m is Map) out[slot] = {for (final e in m.entries) '${e.key}': (e.value as num).toInt()};
      });
    }
    return out;
  }

  void _addSlotPlay(String id) {
    final all = slotPlays;
    final slot = slotOf(DateTime.now());
    final m = all[slot] ?? <String, int>{};
    m[id] = (m[id] ?? 0) + 1;
    if (m.length > 250) {
      final keep = (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(200);
      m
        ..clear()
        ..addEntries(keep);
    }
    all[slot] = m;
    _prefs.setString(_kSlotPlays, jsonEncode({for (final e in all.entries) '${e.key}': e.value}));
  }

  // ---------------------------------------------------------------- taste

  static String singerKey(Song s) => (s.singerId?.isNotEmpty ?? false) ? s.singerId! : s.singer;

  bool _stillOn(Map<String, dynamic>? e) {
    if (e == null) return false;
    final u = (e['u'] as num?)?.toInt() ?? 0;
    return u == 0 || u > DateTime.now().millisecondsSinceEpoch;
  }

  bool isSongHidden(String id) => _stillOn(hiddenSongs[id]);
  bool isSingerHidden(Song s) => _stillOn(hiddenSingers[singerKey(s)]) || _stillOn(hiddenSingers[s.singer]);

  /// Left out of suggestions, mixes, inspiration and discovery.
  bool isSuppressed(Song s) => isSongHidden(s.id) || isSingerHidden(s);

  void hideSong(Song s, {Duration? forHowLong}) {
    hiddenSongs[s.id] = {
      't': s.title,
      's': s.singer,
      'u': forHowLong == null ? 0 : DateTime.now().add(forHowLong).millisecondsSinceEpoch,
    };
    _savePersonal(kHiddenSongs, hiddenSongs);
  }

  void hideSinger(Song s) {
    hiddenSingers[singerKey(s)] = {'n': s.singer.split(' - ').first, 'u': 0};
    _savePersonal(kHiddenSingers, hiddenSingers);
  }

  void unhideSong(String id) {
    hiddenSongs.remove(id);
    _savePersonal(kHiddenSongs, hiddenSongs);
  }

  void unhideSinger(String key) {
    hiddenSingers.remove(key);
    _savePersonal(kHiddenSingers, hiddenSingers);
  }

  /// Private session: nothing played counts for history or taste, for 6 hours.
  bool get privateSession => (_prefs.getInt(_kPrivateUntil) ?? 0) > DateTime.now().millisecondsSinceEpoch;
  DateTime? get privateUntil {
    final u = _prefs.getInt(_kPrivateUntil) ?? 0;
    return u > DateTime.now().millisecondsSinceEpoch ? DateTime.fromMillisecondsSinceEpoch(u) : null;
  }

  set privateSession(bool on) {
    _prefs.setInt(_kPrivateUntil, on ? DateTime.now().add(const Duration(hours: 6)).millisecondsSinceEpoch : 0);
    notifyListeners();
  }

  bool isExcluded(String playlistId) => excludedPlaylists.contains(playlistId);

  void setExcluded(String playlistId, bool excluded) {
    excluded ? excludedPlaylists.add(playlistId) : excludedPlaylists.remove(playlistId);
    _savePersonal(kExcludedPlaylists, excludedPlaylists.toList());
  }

  // ---------------------------------------------------------------- pins

  static const maxPins = 6;

  bool isPinned(String kind, String id) => pins.any((p) => p['k'] == kind && p['id'] == id);

  /// Pins or unpins; returns false when there are already [maxPins].
  bool togglePin(String kind, String id, String title, {String? image}) {
    final i = pins.indexWhere((p) => p['k'] == kind && p['id'] == id);
    if (i >= 0) {
      pins.removeAt(i);
    } else {
      if (pins.length >= maxPins) return false;
      pins.add({'k': kind, 'id': id, 't': title, if (image != null) 'img': image});
    }
    _savePersonal(kPins, pins);
    return true;
  }

  void reorderPins(int from, int to) {
    if (from < 0 || from >= pins.length) return;
    final p = pins.removeAt(from);
    pins.insert(to.clamp(0, pins.length), p);
    _savePersonal(kPins, pins);
  }

  // ---------------------------------------------------------------- folders

  Map<String, dynamic>? folderOf(String playlistId) {
    for (final f in folders) {
      if ((f['p'] as List? ?? const []).contains(playlistId)) return f;
    }
    return null;
  }

  String createFolder(String name) {
    final id = 'f${DateTime.now().millisecondsSinceEpoch}';
    folders.add({'id': id, 'n': name, 'p': <String>[]});
    _savePersonal(kFolders, folders);
    return id;
  }

  void renameFolder(String id, String name) {
    for (final f in folders) {
      if (f['id'] == id) f['n'] = name;
    }
    _savePersonal(kFolders, folders);
  }

  /// Deletes the folder; its playlists stay, outside any folder.
  void deleteFolder(String id) {
    folders.removeWhere((f) => f['id'] == id);
    _savePersonal(kFolders, folders);
  }

  /// Moves a playlist into [folderId], or out of every folder when null.
  void movePlaylistToFolder(String playlistId, String? folderId) {
    for (final f in folders) {
      (f['p'] as List).remove(playlistId);
    }
    if (folderId != null) {
      for (final f in folders) {
        if (f['id'] == folderId) f['p'] = [...(f['p'] as List), playlistId];
      }
    }
    _savePersonal(kFolders, folders);
  }

  // ---------------------------------------------------------------- followed singers

  bool isFollowing(String key) => follows.containsKey(key);

  void toggleFollow({required String key, required String name, String? singerId, String? image, List<String> knownSongIds = const []}) {
    if (follows.remove(key) == null) {
      follows[key] = {
        'n': name,
        if (singerId != null) 'id': singerId,
        if (image != null) 'img': image,
        'known': knownSongIds,
        'fresh': <String>[],
        'at': DateTime.now().millisecondsSinceEpoch,
      };
    }
    _savePersonal(kFollows, follows);
  }

  /// Song ids new from followed singers, newest first, not yet seen.
  List<String> get freshFromFollowed => [
        for (final f in follows.values) ...[for (final id in (f['fresh'] as List? ?? const [])) id.toString()]
      ];

  /// After a catalogue update: songs by followed singers that weren't known
  /// before become "new". Returns how many are new this time.
  int updateFollowed(List<String> Function(String singerId) songIdsOf) {
    var added = 0;
    for (final f in follows.values) {
      final id = f['id'] as String?;
      if (id == null) continue;
      final now = songIdsOf(id);
      if (now.isEmpty) continue;
      final known = {for (final k in (f['known'] as List? ?? const [])) k.toString()};
      if (known.isEmpty) {
        f['known'] = now; // first time: nothing is "new"
        continue;
      }
      final fresh = [for (final s in now) if (!known.contains(s)) s];
      if (fresh.isEmpty) continue;
      added += fresh.length;
      f['fresh'] = [...fresh, ...(f['fresh'] as List? ?? const [])].take(30).toList();
      f['known'] = now;
    }
    if (added > 0) _savePersonal(kFollows, follows);
    return added;
  }

  void markFreshSeen() {
    var changed = false;
    for (final f in follows.values) {
      if ((f['fresh'] as List? ?? const []).isNotEmpty) {
        f['fresh'] = <String>[];
        changed = true;
      }
    }
    if (changed) _savePersonal(kFollows, follows);
  }

  // ---------------------------------------------------------------- likes

  bool isLiked(String songId) => _likedIds.contains(songId);

  void toggleLike(Song song) {
    if (_likedIds.remove(song.id)) {
      liked.removeWhere((s) => s.id == song.id);
    } else {
      _likedIds.add(song.id);
      liked.insert(0, song);
    }
    _writeSongs(_kLiked, liked);
    notifyListeners();
  }

  // ---------------------------------------------------------------- autoplay

  /// Play similar songs after a list ends (on by default).
  bool get autoplay => _prefs.getBool(_kAutoplay) ?? true;

  set autoplay(bool on) {
    _prefs.setBool(_kAutoplay, on);
    notifyListeners();
  }

  /// Seconds of fade between songs (0 = off).
  int get fadeSeconds => _prefs.getInt(_kFade) ?? 0;

  set fadeSeconds(int s) {
    _prefs.setInt(_kFade, s);
    notifyListeners();
  }

  static const kCrossfade = 'crossfade_overlap';

  /// With a transition length set: the next song starts under the end of
  /// this one (true, like a DJ), or this one fades out first (false).
  bool get crossfade => _prefs.getBool(kCrossfade) ?? true;

  set crossfade(bool on) {
    _prefs.setBool(kCrossfade, on);
    notifyListeners();
  }

  // ---------------------------------------------------------------- hidden albums

  bool isAlbumHidden(String albumId) => hiddenAlbums.containsKey(albumId);

  void hideAlbum(Album album) {
    hiddenAlbums[album.id] = album.title;
    _prefs.setString(_kHiddenAlbums, jsonEncode(hiddenAlbums));
    notifyListeners();
  }

  void unhideAlbum(String albumId) {
    hiddenAlbums.remove(albumId);
    _prefs.setString(_kHiddenAlbums, jsonEncode(hiddenAlbums));
    notifyListeners();
  }

  // ---------------------------------------------------------------- history

  /// When each song was played (newest last, up to 1,000), for «أفضل 5 هالأسبوع».
  static const _kPlayLog = 'play_log';

  List<(String, int)> get playLog {
    try {
      final v = jsonDecode(_prefs.getString(_kPlayLog) ?? '[]') as List;
      return [for (final e in v) ((e as List)[0] as String, (e[1] as num).toInt())];
    } catch (_) {
      return const [];
    }
  }

  void _logPlay(String id) {
    final log = playLog.map((e) => [e.$1, e.$2]).toList()..add([id, DateTime.now().millisecondsSinceEpoch]);
    if (log.length > 1000) log.removeRange(0, log.length - 1000);
    _prefs.setString(_kPlayLog, jsonEncode(log));
  }

  /// The most played songs since [since] (from the log; songs looked up in
  /// recent, liked and «أغانيي»). Falls back on all-time counts when the log
  /// is too short. Returns the songs and whether they're from [since].
  (List<Song>, bool) topSince(DateTime since, {int count = 5}) {
    final from = since.millisecondsSinceEpoch;
    final n = <String, int>{};
    for (final (id, at) in playLog) {
      if (at >= from) n[id] = (n[id] ?? 0) + 1;
    }
    final known = <String, Song>{
      for (final s in [...liked, ...recent]) s.id: s,
    };
    List<Song> pick(Map<String, int> counts) => (counts.entries.where((e) => known.containsKey(e.key)).toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .take(count)
        .map((e) => display(known[e.key]!))
        .toList();
    final week = pick(n);
    if (week.length >= 3) return (week, true);
    return (pick(playCounts), false);
  }

  void addRecent(Song song) {
    _addSlotPlay(song.id);
    _logPlay(song.id);
    recent.removeWhere((s) => s.id == song.id);
    recent.insert(0, song);
    if (recent.length > 80) recent.removeRange(80, recent.length);
    playCounts[song.id] = (playCounts[song.id] ?? 0) + 1;
    // Keep stored copies of liked / playlist songs fresh (e.g. resolved links).
    final li = liked.indexWhere((s) => s.id == song.id);
    if (li >= 0) liked[li] = liked[li].merge(song);
    _writeSongs(_kRecent, recent);
    _prefs.setString(_kCounts, jsonEncode(playCounts));
    notifyListeners();
  }

  void clearRecent() {
    recent.clear();
    _writeSongs(_kRecent, recent);
    notifyListeners();
  }

  int playCount(String songId) => playCounts[songId] ?? 0;

  // ---------------------------------------------------------------- playlists

  Playlist? playlistById(String id) {
    for (final p in playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  Playlist createPlaylist(String name) {
    final p = Playlist(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name.trim());
    playlists.insert(0, p);
    _writePlaylists();
    notifyListeners();
    return p;
  }

  void renamePlaylist(String id, String name) {
    final p = playlistById(id);
    if (p == null) return;
    p.name = name.trim();
    _writePlaylists();
    notifyListeners();
  }

  void deletePlaylist(String id) {
    playlists.removeWhere((p) => p.id == id);
    _writePlaylists();
    notifyListeners();
  }

  /// Returns false when the song is already in the playlist.
  bool addToPlaylist(String id, Song song) {
    final p = playlistById(id);
    if (p == null || p.songs.any((s) => s.id == song.id)) return false;
    p.songs.add(song);
    _writePlaylists();
    notifyListeners();
    return true;
  }

  /// Adds many songs at once (skipping ones already there); returns how many were added.
  int addAllToPlaylist(String id, Iterable<Song> songs) {
    final p = playlistById(id);
    if (p == null) return 0;
    final have = p.songs.map((s) => s.id).toSet();
    var added = 0;
    for (final s in songs) {
      if (have.add(s.id)) {
        p.songs.add(s);
        added++;
      }
    }
    _writePlaylists();
    notifyListeners();
    return added;
  }

  void removeFromPlaylist(String id, String songId) {
    final p = playlistById(id);
    if (p == null) return;
    p.songs.removeWhere((s) => s.id == songId);
    _writePlaylists();
    notifyListeners();
  }

  void reorderPlaylist(String id, int oldIndex, int newIndex) {
    final p = playlistById(id);
    if (p == null) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final s = p.songs.removeAt(oldIndex);
    p.songs.insert(newIndex, s);
    _writePlaylists();
    notifyListeners();
  }
}
