import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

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

  void addRecent(Song song) {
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
