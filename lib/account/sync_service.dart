import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_config.dart';

enum SyncStatus { off, syncing, synced, waiting, error }

/// Keeps the listener's data the same on every phone signed in to the same
/// Google account: liked songs, playlists, listening history and counts,
/// hidden albums, tag corrections, radio pins and settings.
///
/// It works on the phone's stored data (SharedPreferences), the same data the
/// backup file holds. Every item carries the time it last changed; the newest
/// change wins, and deletions are remembered so a removed song or playlist
/// doesn't come back from another phone.
///
/// In Firestore, under users/<uid>/ (only that user can read or write it):
///   data/liked     {items: {songId: {at, s} | {at, d}}}
///   data/state     {recent: {songId: {at, s}}, recentCleared, counts: {songId: n},
///                   maps: {key: {k: {at, v} | {at, d}}}, prefs: {key: {at, t, v} | {at, d}}}
///   playlists/<id> {at, p} | {at, d}
class SyncService extends ChangeNotifier with WidgetsBindingObserver {
  SyncService({required this.onRemoteApplied});

  /// Called after changes from the account were written to this phone, with
  /// the storage keys that changed, so the app can reload them.
  final Future<void> Function(Set<String> keys) onRemoteApplied;

  static const kLiked = 'lib_liked';
  static const kRecent = 'lib_recent';
  static const kPlaylists = 'lib_playlists';
  static const kCounts = 'lib_counts';
  static const kHidden = 'lib_hidden_albums';
  static const kOverrides = 'tag_overrides_v1';

  /// Settings that follow the account. The equalizer's band levels stay on
  /// each phone (phones have different bands).
  static const syncedPrefs = {
    'theme_id',
    'theme_before_holiday',
    'autoplay_similar',
    'fade_seconds',
    'crossfade_overlap',
    'eq_enabled',
    'eq_preset',
    'radio_pins',
    'downloads_wifi_only',
    'taste_hidden_songs',
    'taste_hidden_singers',
    'taste_excluded_playlists',
    'lib_pins',
    'lib_folders',
    'lib_follows',
    'my_songs',
    'song_edits',
  };

  static const _kMeta = 'sync_meta_v1';
  static const _recentCap = 80;
  static const _remoteRecentCap = 120;

  bool _ready = false;
  bool _googleReady = false;
  bool get available => FirebaseConfig.ready && _ready;

  User? user;
  SyncStatus status = SyncStatus.off;
  DateTime? lastSync;
  String? lastError;

  SharedPreferences? _p;
  FirebaseFirestore? _db;
  String? _uid;
  final List<StreamSubscription> _subs = [];
  StreamSubscription<User?>? _authSub;
  Timer? _debounce;
  Timer? _tick;
  Future<void> _chain = Future.value();
  int _pending = 0;

  /// Times and last-synced fingerprints, per section:
  /// {uid, at: {section: {id: ms}}, snap: {...}, recentCleared}
  Map<String, dynamic> _meta = {};
  Map<String, dynamic> _remoteRecent = {};

  // ------------------------------------------------------------------ start

  Future<void> init() async {
    if (!FirebaseConfig.ready) return;
    try {
      await Firebase.initializeApp(options: FirebaseConfig.options);
      _db = FirebaseFirestore.instance;
      _p = await SharedPreferences.getInstance();
      _ready = true;
      WidgetsBinding.instance.addObserver(this);
      _authSub = FirebaseAuth.instance.authStateChanges().listen(_onUser);
    } catch (e) {
      lastError = 'Firebase: $e';
      _ready = false;
    }
    notifyListeners();
  }

  Future<void> _initGoogle() async {
    if (_googleReady) return;
    await GoogleSignIn.instance.initialize(serverClientId: FirebaseConfig.webClientId);
    _googleReady = true;
  }

  /// Signs in with a Google account. Returns null on success, '' when the
  /// person closed the account picker, or a message to show.
  Future<String?> signIn() async {
    if (!available) return 'الحسابات غير متاحة في هذه النسخة.';
    try {
      await _initGoogle();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) return 'لم يصل رمز الدخول من Google.';
      await FirebaseAuth.instance.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      return null;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return '';
      lastError = 'Google: ${e.code.name} ${e.description ?? ''}';
      notifyListeners();
      return 'تعذّر تسجيل الدخول (${e.code.name}).';
    } on FirebaseAuthException catch (e) {
      lastError = 'Auth: ${e.code} ${e.message ?? ''}';
      notifyListeners();
      return 'تعذّر تسجيل الدخول (${e.code}).';
    } catch (e) {
      lastError = '$e';
      notifyListeners();
      return 'تعذّر تسجيل الدخول.';
    }
  }

  /// Signs out. Everything stays on this phone; it just stops syncing.
  Future<void> signOut() async {
    await _run(_pushLocal);
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await FirebaseAuth.instance.signOut();
  }

  /// Deletes this account's copy of the data (the phone keeps its own) and signs out.
  Future<String?> deleteMyData() async {
    final uid = _uid;
    final db = _db;
    if (uid == null || db == null) return 'لست مسجّلاً.';
    try {
      _stopListening();
      final root = db.collection('users').doc(uid);
      final batch = db.batch();
      batch.delete(root.collection('data').doc('liked'));
      batch.delete(root.collection('data').doc('state'));
      final pls = await root.collection('playlists').get();
      for (final d in pls.docs) {
        batch.delete(d.reference);
      }
      await batch.commit().timeout(const Duration(seconds: 20));
      _meta = {};
      await _p?.remove(_kMeta);
      try {
        await FirebaseAuth.instance.currentUser?.delete();
      } catch (_) {
        // Deleting the sign-in itself may need a fresh sign-in; the data is gone anyway.
      }
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
      await FirebaseAuth.instance.signOut();
      return null;
    } catch (e) {
      lastError = '$e';
      notifyListeners();
      return 'تعذّر الحذف. تأكد من الاتصال بالإنترنت وحاول مجدداً.';
    }
  }

  /// Something changed on this phone: send it shortly (changes are batched).
  void localChanged() {
    if (_uid == null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () => _run(_pushLocal));
  }

  /// Sends and fetches now.
  Future<void> syncNow() async {
    if (_uid == null) return;
    await _run(_pushLocal);
    await _run(_pullOnce);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _debounce?.cancel();
      _run(_pushLocal);
    }
  }

  // ------------------------------------------------------------------ session

  Future<void> _onUser(User? u) async {
    user = u;
    if (u == null) {
      _stopListening();
      _uid = null;
      status = SyncStatus.off;
      notifyListeners();
      return;
    }
    if (_uid == u.uid) return;
    _uid = u.uid;
    status = SyncStatus.syncing;
    notifyListeners();
    _loadMeta(u.uid);
    final first = (_meta['snap'] as Map?)?.isEmpty ?? true;
    if (first) {
      // First time on this phone with this account: take the account's data
      // first, then add what only this phone has (it never overwrites).
      await _run(() async {
        await _pull(fromServer: true);
        await _pushLocal(initial: true);
      });
    } else {
      await _run(() async {
        await _pushLocal();
        await _pull(fromServer: true);
      });
    }
    _listen();
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _run(_pushLocal));
  }

  void _stopListening() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _tick?.cancel();
    _debounce?.cancel();
  }

  DocumentReference<Map<String, dynamic>> _doc(String name) =>
      _db!.collection('users').doc(_uid).collection('data').doc(name);
  CollectionReference<Map<String, dynamic>> get _plCol => _db!.collection('users').doc(_uid).collection('playlists');

  void _listen() {
    _stopListening();
    // Changes still waiting on this phone are sent before the account's are taken,
    // so they're never lost.
    _subs.add(_doc('liked').snapshots().listen(
        (s) => _run(() async {
              await _pushLocal();
              await _applyLiked(s.data());
            }),
        onError: _fail));
    _subs.add(_doc('state').snapshots().listen(
        (s) => _run(() async {
              await _pushLocal();
              await _applyState(s.data());
            }),
        onError: _fail));
    _subs.add(_plCol.snapshots().listen(
        (q) => _run(() async {
              await _pushLocal();
              await _applyPlaylists({for (final d in q.docs) d.id: d.data()});
            }),
        onError: _fail));
  }

  Future<void> _pullOnce() => _pull(fromServer: true);

  Future<void> _pull({required bool fromServer}) async {
    final opt = GetOptions(source: fromServer ? Source.serverAndCache : Source.cache);
    try {
      final liked = await _doc('liked').get(opt).timeout(const Duration(seconds: 15));
      final state = await _doc('state').get(opt).timeout(const Duration(seconds: 15));
      final pls = await _plCol.get(opt).timeout(const Duration(seconds: 15));
      await _applyLiked(liked.data(), notify: false);
      await _applyState(state.data(), notify: false);
      await _applyPlaylists({for (final d in pls.docs) d.id: d.data()}, notify: false);
      await _flushApplied();
      lastSync = DateTime.now();
      if (_pending == 0) status = SyncStatus.synced;
    } on TimeoutException {
      status = SyncStatus.waiting;
    } catch (e) {
      _fail(e);
    }
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() job) {
    final next = _chain.then((_) => job()).catchError((Object e) => _fail(e));
    _chain = next;
    return next;
  }

  void _fail(Object e) {
    lastError = '$e';
    status = SyncStatus.error;
    notifyListeners();
  }

  // ------------------------------------------------------------------ meta

  void _loadMeta(String uid) {
    Map<String, dynamic> m = {};
    try {
      final raw = _p!.getString(_kMeta);
      if (raw != null) m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    if (m['uid'] != uid) m = {'uid': uid, 'at': <String, dynamic>{}, 'snap': <String, dynamic>{}};
    _meta = m;
  }

  void _saveMeta() => _p?.setString(_kMeta, jsonEncode(_meta));

  Map<String, dynamic> _at(String section) =>
      (_meta['at'] as Map).putIfAbsent(section, () => <String, dynamic>{}) as Map<String, dynamic>;
  Map<String, dynamic> get _snap => _meta['snap'] as Map<String, dynamic>;

  int _num(Object? v) => v is num ? v.toInt() : 0;

  // ------------------------------------------------------------------ local data helpers

  List<Map<String, dynamic>> _list(String key) {
    try {
      final raw = _p!.getString(key);
      if (raw == null) return [];
      return (jsonDecode(raw) as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    } catch (_) {
      return [];
    }
  }

  Map<String, dynamic> _map(String key) {
    try {
      final raw = _p!.getString(key);
      if (raw == null) return {};
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  /// Items of a stored map, flattened so each can carry its own time.
  /// Tag corrections are {songs: {id: …}, singers: {id: …}} → "songs|id".
  Map<String, Object?> _mapItems(String key) {
    final m = _map(key);
    if (key != kOverrides) return m;
    final out = <String, Object?>{};
    for (final group in m.entries) {
      if (group.value is Map) {
        (group.value as Map).forEach((k, v) => out['${group.key}|$k'] = v);
      }
    }
    return out;
  }

  Future<void> _writeMapItems(String key, Map<String, Object?> items) async {
    if (key != kOverrides) {
      await _p!.setString(key, jsonEncode(items));
      return;
    }
    final out = <String, Map<String, Object?>>{'songs': {}, 'singers': {}};
    items.forEach((k, v) {
      final i = k.indexOf('|');
      if (i <= 0) return;
      out.putIfAbsent(k.substring(0, i), () => {})[k.substring(i + 1)] = v;
    });
    await _p!.setString(key, jsonEncode(out));
  }

  static Map<String, dynamic> _slimSong(Map<String, dynamic> s) =>
      Map<String, dynamic>.from(s)..remove('audio');

  static Map<String, dynamic> _slimPlaylist(Map<String, dynamic> p) => Map<String, dynamic>.from(p)
    ..['songs'] = ((p['songs'] as List?) ?? const [])
        .whereType<Map>()
        .map((s) => _slimSong(Map<String, dynamic>.from(s)))
        .toList();

  static String _hash(Object? v) {
    final s = jsonEncode(v);
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return '${s.length}:$h';
  }

  Map<String, dynamic>? _typedPref(String key) {
    final v = _p!.get(key);
    if (v == null) return null;
    if (v is String) return {'t': 's', 'v': v};
    if (v is bool) return {'t': 'b', 'v': v};
    if (v is int) return {'t': 'i', 'v': v};
    if (v is double) return {'t': 'd', 'v': v};
    if (v is List) return {'t': 'l', 'v': v.map((e) => e.toString()).toList()};
    return null;
  }

  Future<void> _setTypedPref(String key, Map t) async {
    final v = t['v'];
    switch (t['t']) {
      case 's':
        await _p!.setString(key, v.toString());
      case 'b':
        await _p!.setBool(key, v == true);
      case 'i':
        await _p!.setInt(key, _num(v));
      case 'd':
        await _p!.setDouble(key, (v as num).toDouble());
      case 'l':
        await _p!.setStringList(key, (v as List).map((e) => e.toString()).toList());
    }
  }

  // ------------------------------------------------------------------ phone → account

  /// Finds what changed on this phone since the last sync and sends it.
  /// [initial]: first sync of this phone with the account; its items get the
  /// oldest possible time so they never overwrite the account's copy.
  Future<void> _pushLocal({bool initial = false}) async {
    final uid = _uid;
    if (uid == null || _db == null || _p == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final stamp = initial ? 1 : now;

    // Liked songs
    final likedW = <String, Object?>{};
    final likedAt = _at('liked');
    final liked = _list(kLiked);
    final likedIds = liked.map((s) => s['id'].toString()).toList();
    final snapLiked = ((_snap['liked'] as List?) ?? const []).map((e) => e.toString()).toSet();
    for (final s in liked) {
      final id = s['id'].toString();
      if (snapLiked.contains(id)) continue;
      likedAt[id] = stamp;
      likedW[id] = {'at': stamp, 's': _slimSong(s)};
    }
    final likedSet = likedIds.toSet();
    for (final id in snapLiked) {
      if (likedSet.contains(id)) continue;
      likedAt[id] = now;
      likedW[id] = {'at': now, 'd': true};
    }
    _snap['liked'] = likedIds;

    // Playlists
    final plW = <String, Map<String, Object?>>{};
    final plAt = _at('pl');
    final snapPl = Map<String, dynamic>.from((_snap['pl'] as Map?) ?? const {});
    final pls = _list(kPlaylists);
    final seenPl = <String>{};
    for (final pl in pls) {
      final id = pl['id'].toString();
      seenPl.add(id);
      final h = _hash(pl);
      if (snapPl[id] == h) continue;
      plAt[id] = snapPl.containsKey(id) ? now : stamp;
      plW[id] = {'at': plAt[id], 'p': _slimPlaylist(pl)};
      snapPl[id] = h;
    }
    for (final id in snapPl.keys.toList()) {
      if (seenPl.contains(id)) continue;
      plAt[id] = now;
      plW[id] = {'at': now, 'd': true};
      snapPl.remove(id);
    }
    _snap['pl'] = snapPl;

    // Recent: a song moved to the top was just played.
    final recW = <String, Object?>{};
    Object? recentCleared;
    final recAt = _at('rec');
    final recent = _list(kRecent);
    final recIds = recent.map((s) => s['id'].toString()).toList();
    final snapRec = ((_snap['rec'] as List?) ?? const []).map((e) => e.toString()).toList();
    if (recIds.isEmpty && snapRec.isNotEmpty) {
      _meta['recentCleared'] = now;
      recentCleared = now;
    }
    // Songs above the previous top were played since the last sync.
    var top = recent.length;
    if (initial) {
      top = 0;
    } else if (snapRec.isNotEmpty) {
      final j = recIds.indexOf(snapRec.first);
      if (j >= 0) top = j;
    }
    for (var i = 0; i < recent.length; i++) {
      final id = recIds[i];
      int? t;
      if (i < top) {
        t = now - i;
      } else if (!recAt.containsKey(id)) {
        // Older songs on this phone keep their order behind newer ones.
        t = initial ? recent.length - i : now - i;
      }
      if (t == null) continue;
      recAt[id] = t;
      recW[id] = {'at': t, 's': _slimSong(recent[i])};
    }
    recAt.removeWhere((id, _) => !recIds.contains(id) && !_remoteRecent.containsKey(id));
    _snap['rec'] = recIds;
    // Keep the account's history short.
    if (_remoteRecent.length + recW.length > _remoteRecentCap) {
      final merged = <String, int>{
        for (final e in _remoteRecent.entries) e.key: _num((e.value as Map?)?['at']),
        for (final e in recW.entries) e.key: _num((e.value as Map)['at']),
      };
      final order = merged.keys.toList()..sort((a, b) => merged[b]!.compareTo(merged[a]!));
      for (final id in order.skip(_remoteRecentCap)) {
        recW[id] = FieldValue.delete();
      }
    }

    // Play counts (each phone's highest count is kept)
    final countsW = <String, int>{};
    final counts = _map(kCounts);
    final snapCounts = Map<String, dynamic>.from((_snap['counts'] as Map?) ?? const {});
    counts.forEach((id, n) {
      final c = _num(n);
      if (_num(snapCounts[id]) != c) countsW[id] = c;
    });
    _snap['counts'] = counts;

    // Hidden albums and tag corrections
    final mapsW = <String, Map<String, Object?>>{};
    for (final key in const [kHidden, kOverrides]) {
      final at = _at('map:$key');
      final items = _mapItems(key);
      final snapM = Map<String, dynamic>.from((_snap['map:$key'] as Map?) ?? const {});
      final w = <String, Object?>{};
      items.forEach((k, v) {
        final h = _hash(v);
        if (snapM[k] == h) return;
        at[k] = snapM.containsKey(k) ? now : stamp;
        w[k] = {'at': at[k], 'v': v};
        snapM[k] = h;
      });
      for (final k in snapM.keys.toList()) {
        if (items.containsKey(k)) continue;
        at[k] = now;
        w[k] = {'at': now, 'd': true};
        snapM.remove(k);
      }
      _snap['map:$key'] = snapM;
      if (w.isNotEmpty) mapsW[key] = w;
    }

    // Settings
    final prefsW = <String, Object?>{};
    final prefAt = _at('pref');
    final snapPref = Map<String, dynamic>.from((_snap['pref'] as Map?) ?? const {});
    for (final key in syncedPrefs) {
      final t = _typedPref(key);
      final h = t == null ? null : _hash(t);
      if (snapPref[key] == h) continue;
      if (t == null) {
        if (!snapPref.containsKey(key)) continue;
        prefAt[key] = now;
        prefsW[key] = {'at': now, 'd': true};
        snapPref.remove(key);
      } else {
        prefAt[key] = snapPref.containsKey(key) ? now : stamp;
        prefsW[key] = {'at': prefAt[key], ...t};
        snapPref[key] = h;
      }
    }
    _snap['pref'] = snapPref;
    _saveMeta();

    // Send
    final batch = _db!.batch();
    var writes = 0;
    if (likedW.isNotEmpty) {
      batch.set(_doc('liked'), {'items': likedW}, SetOptions(merge: true));
      writes++;
    }
    final state = <String, Object?>{
      if (recW.isNotEmpty) 'recent': recW,
      if (recentCleared != null) 'recentCleared': recentCleared,
      if (countsW.isNotEmpty) 'counts': countsW,
      if (mapsW.isNotEmpty) 'maps': mapsW,
      if (prefsW.isNotEmpty) 'prefs': prefsW,
    };
    if (state.isNotEmpty) {
      batch.set(_doc('state'), state, SetOptions(merge: true));
      writes++;
    }
    plW.forEach((id, data) {
      batch.set(_plCol.doc(id), data);
      writes++;
    });
    if (writes == 0) {
      if (_pending == 0 && status != SyncStatus.error) {
        status = SyncStatus.synced;
        lastSync ??= DateTime.now();
        notifyListeners();
      }
      return;
    }
    _pending++;
    status = SyncStatus.syncing;
    notifyListeners();
    // Firestore keeps the change on the phone and sends it when there's internet.
    unawaited(batch.commit().then((_) {
      _pending--;
      lastSync = DateTime.now();
      if (_pending == 0) status = SyncStatus.synced;
      notifyListeners();
    }).catchError((Object e) {
      _pending--;
      _fail(e);
    }));
    Timer(const Duration(seconds: 12), () {
      if (_pending > 0 && status == SyncStatus.syncing) {
        status = SyncStatus.waiting;
        notifyListeners();
      }
    });
  }

  // ------------------------------------------------------------------ account → phone

  final Set<String> _changedKeys = {};

  Future<void> _flushApplied() async {
    if (_changedKeys.isEmpty) return;
    _saveMeta();
    final keys = Set.of(_changedKeys);
    _changedKeys.clear();
    try {
      await onRemoteApplied(keys);
    } catch (_) {}
    lastSync = DateTime.now();
    notifyListeners();
  }

  Future<void> _applyLiked(Map<String, dynamic>? data, {bool notify = true}) async {
    final items = Map<String, dynamic>.from((data?['items'] as Map?) ?? const {});
    if (items.isEmpty) return;
    final at = _at('liked');
    final liked = _list(kLiked);
    var changed = false;
    items.forEach((id, raw) {
      if (raw is! Map) return;
      final ra = _num(raw['at']);
      if (ra <= _num(at[id])) return;
      at[id] = ra;
      liked.removeWhere((s) => s['id'].toString() == id);
      if (raw['d'] != true && raw['s'] is Map) {
        // Newest likes first.
        var i = 0;
        while (i < liked.length && _num(at[liked[i]['id'].toString()]) >= ra) {
          i++;
        }
        liked.insert(i, Map<String, dynamic>.from(raw['s'] as Map));
      }
      changed = true;
    });
    if (!changed) return;
    await _p!.setString(kLiked, jsonEncode(liked));
    _snap['liked'] = liked.map((s) => s['id'].toString()).toList();
    _changedKeys.add(kLiked);
    if (notify) await _flushApplied();
  }

  Future<void> _applyPlaylists(Map<String, Map<String, dynamic>> docs, {bool notify = true}) async {
    if (docs.isEmpty) return;
    final at = _at('pl');
    final pls = _list(kPlaylists);
    final snapPl = Map<String, dynamic>.from((_snap['pl'] as Map?) ?? const {});
    var changed = false;
    docs.forEach((id, raw) {
      final ra = _num(raw['at']);
      if (ra <= _num(at[id])) return;
      at[id] = ra;
      final i = pls.indexWhere((p) => p['id'].toString() == id);
      if (raw['d'] == true || raw['p'] is! Map) {
        if (i >= 0) pls.removeAt(i);
        snapPl.remove(id);
      } else {
        final p = Map<String, dynamic>.from(raw['p'] as Map);
        if (i >= 0) {
          // Keep this phone's song links where it already has them.
          final mine = {
            for (final s in ((pls[i]['songs'] as List?) ?? const []).whereType<Map>()) s['id'].toString(): s
          };
          p['songs'] = ((p['songs'] as List?) ?? const [])
              .whereType<Map>()
              .map((s) => mine[s['id'].toString()] ?? s)
              .toList();
          pls[i] = p;
        } else {
          pls.insert(0, p);
        }
        snapPl[id] = _hash(p);
      }
      changed = true;
    });
    if (!changed) return;
    await _p!.setString(kPlaylists, jsonEncode(pls));
    _snap['pl'] = snapPl;
    _changedKeys.add(kPlaylists);
    if (notify) await _flushApplied();
  }

  Future<void> _applyState(Map<String, dynamic>? data, {bool notify = true}) async {
    if (data == null) return;

    // Recent
    _remoteRecent = Map<String, dynamic>.from((data['recent'] as Map?) ?? const {});
    final remoteCleared = _num(data['recentCleared']);
    final cleared = remoteCleared > _num(_meta['recentCleared']) ? remoteCleared : _num(_meta['recentCleared']);
    final recAt = _at('rec');
    final recent = _list(kRecent);
    final byId = <String, Map<String, dynamic>>{for (final s in recent) s['id'].toString(): s};
    var recChanged = false;
    _remoteRecent.forEach((id, raw) {
      if (raw is! Map || raw['s'] is! Map) return;
      final ra = _num(raw['at']);
      if (ra <= _num(recAt[id])) return;
      recAt[id] = ra;
      byId[id] = byId[id] ?? Map<String, dynamic>.from(raw['s'] as Map);
      recChanged = true;
    });
    if (remoteCleared > _num(_meta['recentCleared'])) {
      _meta['recentCleared'] = remoteCleared;
      recChanged = true;
    }
    if (recChanged) {
      final ids = byId.keys.where((id) => _num(recAt[id]) > cleared || (!recAt.containsKey(id) && cleared == 0)).toList()
        ..sort((a, b) => _num(recAt[b]).compareTo(_num(recAt[a])));
      final out = ids.take(_recentCap).map((id) => byId[id]!).toList();
      await _p!.setString(kRecent, jsonEncode(out));
      _snap['rec'] = out.map((s) => s['id'].toString()).toList();
      _changedKeys.add(kRecent);
    }

    // Counts: the highest of the phones
    final remoteCounts = Map<String, dynamic>.from((data['counts'] as Map?) ?? const {});
    if (remoteCounts.isNotEmpty) {
      final counts = _map(kCounts);
      var changed = false;
      remoteCounts.forEach((id, n) {
        final c = _num(n);
        if (c > _num(counts[id])) {
          counts[id] = c;
          changed = true;
        }
      });
      if (changed) {
        await _p!.setString(kCounts, jsonEncode(counts));
        _snap['counts'] = counts;
        _changedKeys.add(kCounts);
      }
    }

    // Hidden albums and tag corrections
    final maps = Map<String, dynamic>.from((data['maps'] as Map?) ?? const {});
    for (final key in const [kHidden, kOverrides]) {
      final remote = Map<String, dynamic>.from((maps[key] as Map?) ?? const {});
      if (remote.isEmpty) continue;
      final at = _at('map:$key');
      final items = _mapItems(key);
      final snapM = Map<String, dynamic>.from((_snap['map:$key'] as Map?) ?? const {});
      var changed = false;
      remote.forEach((k, raw) {
        if (raw is! Map) return;
        final ra = _num(raw['at']);
        if (ra <= _num(at[k])) return;
        at[k] = ra;
        if (raw['d'] == true) {
          items.remove(k);
          snapM.remove(k);
        } else {
          items[k] = raw['v'];
          snapM[k] = _hash(raw['v']);
        }
        changed = true;
      });
      if (changed) {
        await _writeMapItems(key, items);
        _snap['map:$key'] = snapM;
        _changedKeys.add(key);
      }
    }

    // Settings
    final prefs = Map<String, dynamic>.from((data['prefs'] as Map?) ?? const {});
    final prefAt = _at('pref');
    final snapPref = Map<String, dynamic>.from((_snap['pref'] as Map?) ?? const {});
    for (final e in prefs.entries) {
      final key = e.key;
      final raw = e.value;
      if (!syncedPrefs.contains(key) || raw is! Map) continue;
      final ra = _num(raw['at']);
      if (ra <= _num(prefAt[key])) continue;
      prefAt[key] = ra;
      try {
        if (raw['d'] == true) {
          await _p!.remove(key);
          snapPref.remove(key);
        } else {
          await _setTypedPref(key, raw);
          final t = _typedPref(key);
          if (t != null) snapPref[key] = _hash(t);
        }
        _changedKeys.add(key);
      } catch (_) {}
    }
    _snap['pref'] = snapPref;

    if (notify) await _flushApplied();
  }

  @override
  void dispose() {
    _stopListening();
    _authSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
