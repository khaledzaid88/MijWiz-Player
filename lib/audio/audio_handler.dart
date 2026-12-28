import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart' as session;

import '../platform/desktop.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../radio/radio_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../catalog/catalog_store.dart';
import '../catalog/discovery.dart';
import '../catalog/taxonomy.dart';
import '../data/catalog_api.dart';
import '../data/download_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';

/// Plays songs in the background and exposes them to the lock screen,
/// notification, Bluetooth / car controls and Android Auto.
class MijwizAudioHandler extends BaseAudioHandler with SeekHandler {
  MijwizAudioHandler(this.api, this.library) {
    _init();
  }

  final CatalogApi api;
  CatalogStore? catalog;
  final LibraryStore library;
  // Two players take turns: while one plays, the next song waits ready in
  // the other, so it starts with no gap — or under the end of this one when
  // the transition is an overlap. Each has its own equalizer.
  final AndroidEqualizer _eqA = AndroidEqualizer();
  final AndroidEqualizer _eqB = AndroidEqualizer();
  late final AudioPlayer _pA = _makePlayer(_eqA);
  late final AudioPlayer _pB = _makePlayer(_eqB);
  int _active = 0;

  /// The player of the song playing now.
  AudioPlayer get _player => _active == 0 ? _pA : _pB;

  /// The other player: holds the next song, or the end of the last one fading out.
  AudioPlayer get _standby => _active == 0 ? _pB : _pA;

  /// The phone's equalizer for the song playing now (Android).
  AndroidEqualizer get equalizer => _active == 0 ? _eqA : _eqB;

  AudioPlayer _makePlayer(AndroidEqualizer eq) => AudioPlayer(
        // Interruptions are handled in _init, so that a car or headphones
        // disconnecting always cancels an automatic resume.
        handleInterruptions: false,
        audioPipeline: isDesktop ? null : AudioPipeline(androidAudioEffects: [eq]),
        // Keep up to 15 minutes ahead in memory (normally 50 s), so a whole song
        // is loaded early and weak signal doesn't stop it.
        audioLoadConfiguration: const AudioLoadConfiguration(
          androidLoadControl: AndroidLoadControl(
            minBufferDuration: Duration(minutes: 3),
            maxBufferDuration: Duration(minutes: 15),
            bufferForPlaybackDuration: Duration(milliseconds: 2500),
            bufferForPlaybackAfterRebufferDuration: Duration(seconds: 8),
            prioritizeTimeOverSizeThresholds: true,
            backBufferDuration: Duration(seconds: 30),
          ),
        ),
      );

  // Position and buffer of whichever player is current, for the screens.
  final StreamController<Duration> _posCtl = StreamController<Duration>.broadcast();
  final StreamController<Duration> _bufCtl = StreamController<Duration>.broadcast();

  DownloadStore? downloads;
  final StreamController<String> _errors = StreamController<String>.broadcast();

  List<Song> _songs = [];
  List<Song>? _unshuffled;
  int _index = -1;
  int _loadToken = 0;
  int _errorsInRow = 0;
  bool _loading = false;
  bool _handlingCompletion = false;
  bool _stopped = false;

  // Autoplay: the list that inspired the queue, and where suggestions begin.
  List<Song> _seed = const [];
  String? _seedTag;
  int _autoplayFrom = -1;
  bool _appending = false;

  /// Index of the first suggested song in the queue, or -1.
  int get autoplayFrom => _autoplayFrom;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  AudioServiceShuffleMode _shuffle = AudioServiceShuffleMode.none;

  List<Song> get songs => List.unmodifiable(_songs);
  int get currentIndex => _index;
  Song? get currentSong => (_index >= 0 && _index < _songs.length) ? _songs[_index] : null;
  Stream<Duration> get positionStream => _posCtl.stream;
  Stream<Duration> get bufferedStream => _bufCtl.stream;
  Duration get position => _resumeAt ?? _player.position;
  Duration? get duration => _player.duration;
  Stream<String> get errors => _errors.stream;

  Future<void> _init() async {
    try {
      final s = await session.AudioSession.instance;
      await s.configure(const session.AudioSessionConfiguration.music());
      // Headphones or the car disconnected: pause, and never resume by itself.
      s.becomingNoisyEventStream.listen((_) => _pauseForDisconnect());
      s.devicesChangedEventStream.listen((e) {
        if (e.devicesRemoved.any((d) => d.isOutput && _isExternalOutput(d.type))) _pauseForDisconnect();
      });
      s.interruptionEventStream.listen(_onInterruption);
    } catch (_) {}
    for (final p in [_pA, _pB]) {
      bool cur() => identical(p, _player);
      p.bufferedPositionStream.listen((b) {
        if (!cur()) return;
        _bufCtl.add(b);
        _watchBuffer(b);
      });
      p.playbackEventStream.listen(
        (_) {
          if (cur()) _broadcast();
        },
        onError: (Object e, StackTrace st) {
          _debug('player ${identical(p, _pA) ? 'A' : 'B'}${cur() ? '' : ' (standby)'}: $e');
          if (!cur()) return;
          _errors.add('حدث خطأ أثناء التشغيل');
          _broadcast();
        },
      );
      p.playingStream.listen((_) {
        if (cur()) _broadcast();
      });
      p.positionStream.listen((pos) {
        if (!cur()) return;
        if (_resumeAt == null) _posCtl.add(pos);
        _watchFade(pos);
        _countListen(pos);
        _watchNext(pos);
        _saveSessionSoon();
      });
      p.icyMetadataStream.listen((m) {
        if (cur()) _onIcy(m);
      });
      p.processingStateStream.listen((state) {
        if (state == ProcessingState.completed && cur()) _onCompleted();
      });
      p.durationStream.listen((d) {
        if (!cur()) return;
        final item = mediaItem.value;
        if (item != null && d != null && item.duration != d) {
          mediaItem.add(item.copyWith(duration: d));
        }
      });
    }
    library.addListener(_onLibraryChanged);
    _broadcast();
  }

  // ---------------------------------------------------------------- interruptions

  bool _resumeAfterInterruption = false;
  DateTime? _interruptedAt;

  static bool _isExternalOutput(session.AudioDeviceType type) => !const {
        'unknown',
        'builtInEarpiece',
        'builtInSpeaker',
        'builtInSpeakerSafe',
        'builtInMic',
        'telephony',
        'bluetoothSco', // calls in the car: ending a call must not pause the music
        'remoteSubmix',
        'echoReference',
        'fm',
        'fmTuner',
        'tvTuner',
      }.contains(type.name);

  void _pauseForDisconnect() {
    _resumeAfterInterruption = false;
    _interruptedAt = null;
    if (_player.playing) unawaited(_player.pause());
  }

  /// Calls, navigation prompts and other apps taking the sound.
  void _onInterruption(session.AudioInterruptionEvent e) {
    final type = e.type;
    if (e.begin) {
      if (type == session.AudioInterruptionType.duck) {
        // Android lowers the music by itself for a navigation prompt and
        // brings it back after; lowering it here too could leave it low for
        // good when the "done" signal never comes.
      } else if (_player.playing) {
        // A short interruption (a call) may resume; another app taking over may not.
        _resumeAfterInterruption = type == session.AudioInterruptionType.pause;
        _interruptedAt = DateTime.now();
        unawaited(_player.pause());
      }
    } else {
      if (type == session.AudioInterruptionType.duck) {
        _restoreVolume();
      } else {
        final at = _interruptedAt;
        if (type == session.AudioInterruptionType.pause &&
            _resumeAfterInterruption &&
            at != null &&
            DateTime.now().difference(at) < const Duration(minutes: 5)) {
          unawaited(_player.play());
        }
        _resumeAfterInterruption = false;
        _interruptedAt = null;
      }
    }
  }

  // ---------------------------------------------------------------- state

  static const Map<ProcessingState, AudioProcessingState> _stateMap = {
    ProcessingState.idle: AudioProcessingState.idle,
    ProcessingState.loading: AudioProcessingState.loading,
    ProcessingState.buffering: AudioProcessingState.buffering,
    ProcessingState.ready: AudioProcessingState.ready,
    ProcessingState.completed: AudioProcessingState.completed,
  };

  void _broadcast() {
    final playing = _player.playing;
    var processing = _stateMap[_player.processingState] ?? AudioProcessingState.idle;
    if (_loading) processing = AudioProcessingState.loading;
    if (processing == AudioProcessingState.idle && currentSong != null && !_stopped) {
      processing = AudioProcessingState.ready; // keep the notification while a song is chosen
    }
    final song = currentSong;
    final extras = song != null && !song.isRadio;
    _likedShown = extras && library.isLiked(song.id);
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        // Shown by Android Auto (and the notification on Android 13+) as
        // extra buttons; not for live radio, where they mean nothing.
        if (extras) ...[
          _likedShown
              ? MediaControl.custom(androidIcon: 'drawable/mw_like_on', label: 'إزالة من المفضلة', name: _kLike)
              : MediaControl.custom(androidIcon: 'drawable/mw_like', label: 'إضافة إلى المفضلة', name: _kLike),
          _shuffle == AudioServiceShuffleMode.none
              ? MediaControl.custom(androidIcon: 'drawable/mw_shuffle', label: 'تشغيل عشوائي', name: _kShuffle)
              : MediaControl.custom(
                  androidIcon: 'drawable/mw_shuffle_on',
                  label: _smart ? 'إيقاف العشوائي الذكي' : 'عشوائي ذكي',
                  name: _kShuffle),
          switch (_repeat) {
            AudioServiceRepeatMode.one =>
              MediaControl.custom(androidIcon: 'drawable/mw_repeat_one', label: 'تكرار الأغنية', name: _kRepeat),
            AudioServiceRepeatMode.none =>
              MediaControl.custom(androidIcon: 'drawable/mw_repeat', label: 'التكرار متوقف', name: _kRepeat),
            _ => MediaControl.custom(androidIcon: 'drawable/mw_repeat_on', label: 'تكرار القائمة', name: _kRepeat),
          },
          MediaControl.custom(androidIcon: 'drawable/mw_inspire', label: 'إلهام: أغانٍ تشبهها', name: _kInspire),
        ],
      ],
      // No seekForward/seekBackward: cars and widgets would show ±10 s buttons
      // instead of previous / next.
      systemActions: const {
        MediaAction.seek,
        MediaAction.skipToQueueItem,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
        MediaAction.playFromMediaId,
        MediaAction.playFromSearch,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: processing,
      playing: playing,
      updatePosition: _resumeAt ?? _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _index < 0 ? null : _index,
      repeatMode: _repeat,
      shuffleMode: _shuffle,
    ));
    _pushWidget(playing);
  }

  // ---------------------------------------------------------------- home-screen widget

  static const _widget = MethodChannel('mijwiz/widget');
  String _widgetKey = '';

  /// Sends the song and its state to the home-screen widget when they change.
  void _pushWidget(bool playing) {
    if (isDesktop) return;
    final s = currentSong;
    final art = s == null
        ? null
        : s.isRadio
            ? CatalogApi.displayImage(s.image)
            : (catalog?.imageForSong(s) ?? CatalogApi.displayImage(s.image));
    final liked = s != null && !s.isRadio && library.isLiked(s.id);
    final key = '${s?.id}|$playing|$liked|$art';
    if (key == _widgetKey) return;
    _widgetKey = key;
    _widget.invokeMethod<void>('update', {
      'title': s?.title ?? '',
      'singer': s?.singer ?? '',
      'playing': playing,
      'liked': liked,
      'radio': s?.isRadio ?? false,
      'art': art,
      'headers': CatalogApi.imageHeaders,
    }).catchError((Object _) {});
  }

  static const _kLike = 'mw_like';
  static const _kShuffle = 'mw_shuffle';
  static const _kRepeat = 'mw_repeat';
  static const _kInspire = 'mw_inspire';

  /// Whether the like button last sent to the car showed "liked".
  bool _likedShown = false;

  /// A like changed in the app (or by sync): update the car's button.
  void _onLibraryChanged() {
    final song = currentSong;
    final liked = song != null && !song.isRadio && library.isLiked(song.id);
    if (liked != _likedShown) _broadcast();
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case _kLike:
        final song = currentSong;
        if (song != null && !song.isRadio) library.toggleLike(song);
        _broadcast();
      case _kShuffle:
        toggleShuffle();
      case _kRepeat:
        cycleRepeat();
      case 'mw_alarm':
        await _alarm(extras?['source'] as String? ?? 'liked');
      case 'mw_open':
        // App shortcuts and the quick-settings tile.
        await _restoring;
        final what = extras?['what'] as String? ?? '';
        if (what == 'liked' && library.liked.isNotEmpty) {
          await playSongs(library.liked, shuffle: true);
        } else if (what == 'daylist') {
          await _alarmSource('daylist', start: true);
        } else if (what == 'downloads') {
          await _alarmSource('downloads', start: true);
        }
      case 'mw_widget_toggle':
        // From the home-screen widget: play/pause, or pick up where you left off.
        await _restoring;
        if (currentSong == null) {
          final recent = library.recent.take(30).toList();
          if (recent.isNotEmpty) await playSongs(recent);
        } else if (_player.playing) {
          await pause();
        } else {
          await play();
        }
      case _kInspire:
        final n = await inspire();
        _errors.add(n > 0 ? 'إلهام: $n أغنية تشبه «${currentSong?.title ?? ''}»' : 'ما لقينا أغاني تشبهها');
      default:
        return super.customAction(name, extras);
    }
  }

  MediaItem toMediaItem(Song s, {String? id}) {
    if (s.isRadio) {
      final logo = (s.image == null || s.image!.isEmpty) ? null : Uri.tryParse(s.image!);
      return MediaItem(
        id: id ?? s.id,
        title: s.title,
        artist: _nowPlaying ?? s.singer,
        album: 'راديو فلسطين',
        artUri: logo ?? CatalogApi.fallbackArtUri,
        playable: true,
        extras: const {'live': true},
      );
    }
    s = library.display(s);
    final image = CatalogApi.displayImage(s.image) ?? catalog?.imageForSong(s);
    final localArt = image != null && image.startsWith('/');
    return MediaItem(
        id: id ?? s.id,
        title: s.title,
        artist: s.singer.isEmpty ? null : s.singer,
        album: (s.album == null || s.album!.isEmpty) ? 'MijWiz' : s.album,
        // No real picture → MijWiz artwork on the lock screen and in the car.
        artUri: image == null ? CatalogApi.fallbackArtUri : (localArt ? Uri.file(image) : Uri.tryParse(image)),
        artHeaders: image == null || localArt ? null : CatalogApi.imageHeaders,
        duration: (s.durationSec == null || s.durationSec == 0) ? null : Duration(seconds: s.durationSec!),
        playable: true,
      );
  }

  void _publishQueue() => queue.add(_songs.map((s) => toMediaItem(s)).toList());

  // ---------------------------------------------------------------- queue building

  /// Replaces the queue with [list] and starts playing.
  /// [inspirationTag] is the category the list came from (for example "m:romantic");
  /// suggestions after the list ends then stay in that category.
  Future<void> playSongs(List<Song> list,
      {int startIndex = 0, bool shuffle = false, String? inspirationTag, String? fromPlaylist}) async {
    _radioRetries = 0;
    if (list.isEmpty) return;
    _fromPlaylist = fromPlaylist;
    _seed = List.of(list);
    _seedTag = inspirationTag;
    _autoplayFrom = -1;
    _inspiredFrom = -1;
    _inspiredBy = null;
    _beforeInspire = null;
    _songs = List.of(list);
    _unshuffled = null;
    _shuffle = AudioServiceShuffleMode.none;
    _smart = false;
    _smartIds.clear();
    var start = startIndex.clamp(0, _songs.length - 1);
    if (shuffle) {
      _unshuffled = List.of(_songs);
      _songs.shuffle(Random());
      _shuffle = AudioServiceShuffleMode.all;
      start = 0;
    }
    _publishQueue();
    await _playIndex(start);
  }

  /// Plays [seed] followed by a mix it inspires: songs by the same singer and
  /// similar songs (not the rest of the search results).
  Future<void> playSongMix(Song seed) async {
    final mix = <Song>[seed];
    final cat = catalog;
    if (cat != null && cat.ready) {
      final exclude = <String>{seed.id};
      final singerId = seed.singerId;
      final sameSinger = singerId == null
          ? <Song>[]
          : (cat.songsOfSinger(singerId).where((s) => s.id != seed.id).toList()
            ..sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0)));
      // A varied handful of the singer's best-loved songs.
      final singerPick = (sameSinger.take(24).toList()..shuffle(Random())).take(8).toList();
      exclude.addAll(singerPick.map((s) => s.id));
      final similar = cat.similarTo([seed], exclude: exclude, count: 17);
      var a = 0, b = 0;
      while (a < similar.length || b < singerPick.length) {
        for (var k = 0; k < 2 && a < similar.length; k++) {
          mix.add(similar[a++]);
        }
        if (b < singerPick.length) mix.add(singerPick[b++]);
      }
    }
    await playSongs(mix);
    // Later suggestions stay inspired by the chosen song; the queue shows the
    // mix under "مقترحة لك".
    _seed = [seed];
    if (mix.length > 1) {
      _autoplayFrom = 1;
      _publishQueue();
    }
  }

  // ---------------------------------------------------------------- inspiration

  /// Where the list made by [inspire] starts in the queue (-1: none), and
  /// the song that inspired it.
  int _inspiredFrom = -1;
  int get inspiredFrom => _inspiredFrom;
  Song? _inspiredBy;
  Song? get inspiredBy => _inspiredBy;

  /// The queue as it was before the last [inspire], for "تراجع".
  ({List<Song> songs, List<Song>? unshuffled, int index, List<Song> seed, String? seedTag, int autoplayFrom,
      AudioServiceShuffleMode shuffle, int inspiredFrom, Song? inspiredBy})? _beforeInspire;

  /// "Play more like this": the song playing now goes on, and everything
  /// after it becomes a list it inspires. Returns how many songs were added
  /// (0: nothing found; the queue is left as it was).
  Future<int> inspire({InspireMode mode = InspireMode.mix, String? tag}) async {
    final current = currentSong;
    if (current == null || current.isRadio) return 0;
    final likedIds = library.liked.map((s) => s.id).toSet();
    var list = catalog?.inspiredBy(current,
            mode: mode,
            tag: tag,
            exclude: library.recent.take(40).map((s) => s.id).toSet(),
            liked: likedIds,
            plays: library.playCounts) ??
        const <Song>[];
    if (list.isEmpty && mode != InspireMode.singer) {
      // Not in the catalogue: the songs the site lists as related.
      try {
        list = (await api.relatedSongs(current.id)).where((s) => !library.isSuppressed(s)).take(30).toList();
      } catch (_) {}
    }
    if (list.isEmpty || currentSong != current) return 0;
    _beforeInspire = (
      songs: List.of(_songs),
      unshuffled: _unshuffled == null ? null : List.of(_unshuffled!),
      index: _index,
      seed: _seed,
      seedTag: _seedTag,
      autoplayFrom: _autoplayFrom,
      shuffle: _shuffle,
      inspiredFrom: _inspiredFrom,
      inspiredBy: _inspiredBy,
    );
    _songs = [..._songs.take(_index + 1), ...list];
    _fromPlaylist = null;
    _unshuffled = null;
    _shuffle = AudioServiceShuffleMode.none;
    _smart = false;
    _smartIds.clear();
    _seed = [current];
    _seedTag = mode == InspireMode.tag ? tag : null;
    _autoplayFrom = -1;
    _inspiredFrom = _index + 1;
    _inspiredBy = current;
    _publishQueue();
    _broadcast();
    return list.length;
  }

  /// Undoes the last [inspire] (only while the same song is playing).
  bool undoInspire() {
    final b = _beforeInspire;
    final current = currentSong;
    if (b == null || current == null || b.index < 0 || b.index >= b.songs.length || b.songs[b.index] != current) {
      return false;
    }
    _songs = b.songs;
    _unshuffled = b.unshuffled;
    _index = b.index;
    _seed = b.seed;
    _seedTag = b.seedTag;
    _autoplayFrom = b.autoplayFrom;
    _shuffle = b.shuffle;
    _inspiredFrom = b.inspiredFrom;
    _inspiredBy = b.inspiredBy;
    _beforeInspire = null;
    _publishQueue();
    _broadcast();
    return true;
  }

  void addToQueue(Song s) {
    _songs.add(s);
    _unshuffled?.add(s);
    _publishQueue();
    if (_index < 0) _playIndex(_songs.length - 1);
  }

  void playNext(Song s) {
    if (_index < 0) {
      addToQueue(s);
      return;
    }
    _songs.insert(_index + 1, s);
    if (_unshuffled != null) {
      final cur = currentSong;
      final ui = cur == null ? -1 : _unshuffled!.indexOf(cur);
      _unshuffled!.insert(ui + 1, s);
    }
    _publishQueue();
  }

  void removeFromQueue(int i) {
    if (i < 0 || i >= _songs.length || i == _index) return;
    final s = _songs.removeAt(i);
    _unshuffled?.remove(s);
    if (i < _index) _index--;
    if (_autoplayFrom > i) _autoplayFrom--;
    if (_inspiredFrom > i) _inspiredFrom--;
    _publishQueue();
    _broadcast();
  }

  /// Removes several songs from the queue (never the one playing).
  void removeManyFromQueue(Set<int> indexes) {
    for (final i in indexes.toList()..sort((a, b) => b.compareTo(a))) {
      if (i < 0 || i >= _songs.length || i == _index) continue;
      final s = _songs.removeAt(i);
      _unshuffled?.remove(s);
      if (i < _index) _index--;
      if (_autoplayFrom > i) _autoplayFrom--;
      if (_inspiredFrom > i) _inspiredFrom--;
    }
    _publishQueue();
    _broadcast();
  }

  /// Shuffles what's after the song playing again (shuffle stays on).
  void reshuffle() {
    if (_index < 0 || _index >= _songs.length - 1) return;
    final rest = _songs.sublist(_index + 1)..shuffle(Random());
    _songs = [..._songs.take(_index + 1), ...rest];
    if (_shuffle == AudioServiceShuffleMode.none) {
      _unshuffled ??= List.of(_songs);
      _shuffle = AudioServiceShuffleMode.all;
    }
    _publishQueue();
    _broadcast();
  }

  void moveInQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _songs.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final current = currentSong;
    final s = _songs.removeAt(oldIndex);
    _songs.insert(newIndex.clamp(0, _songs.length), s);
    if (current != null) _index = _songs.indexOf(current);
    _publishQueue();
    _broadcast();
  }

  // ---------------------------------------------------------------- loading songs

  Future<void> _playIndex(int i) async {
    if (i < 0 || i >= _songs.length) return;
    // A restored session resumes only its own song where it was.
    if (_resumeAt != null && _songs[i].id != _resumeSongId) {
      _resumeAt = null;
      _posCtl.add(Duration.zero);
    }
    if (_resumeAt == null && _nextReady(i)) {
      await _handoff();
      return;
    }
    _dropStandby();
    final token = ++_loadToken;
    _stopped = false;
    _index = i;
    _loading = true;
    final song = _songs[i];
    mediaItem.add(toMediaItem(song));
    _broadcast();
    _saveSessionSoon(now: true);
    try {
      if (_player.playing) await _fadeOutAndPause();
      _cancelRamp();
      _fadingOut = false;
      _nowPlaying = null;
      final local = song.isRadio ? null : (downloads?.pathOf(song.id) ?? await _prefetchedPath(song.id));
      Song resolved;
      if (song.isRadio) {
        // Live radio: the station's own stream.
        resolved = song;
        mediaItem.add(toMediaItem(song));
        await _player.setAudioSource(AudioSource.uri(Uri.parse(song.audioUrl!), tag: song.id));
      } else {
        var played = false;
        resolved = song;
        if (local != null) {
          // Downloaded (or loaded ahead): plays from the phone, no internet needed.
          try {
            await _player.setAudioSource(AudioSource.file(local, tag: song.id));
            played = true;
          } on PlayerInterruptedException {
            rethrow;
          } catch (e) {
            if (token != _loadToken) return;
            _debug('file failed ${song.id}: $e');
            // A broken copy loaded ahead: drop it and play from the internet.
            if (downloads?.pathOf(song.id) == null) {
              try {
                await File(local).delete();
              } catch (_) {}
            }
          }
        }
        if (!played) {
          Future<void> load(Song r) async {
            _songs[i] = r;
            final ui = _unshuffled?.indexOf(r) ?? -1;
            if (ui >= 0) _unshuffled![ui] = r;
            mediaItem.add(toMediaItem(r));
            _publishQueue();
            await _player.setAudioSource(
              AudioSource.uri(Uri.parse(r.audioUrl!), headers: _headersFor(r), tag: r.id),
            );
          }

          final hadLink = song.audioUrl != null;
          try {
            resolved = await api.resolveSong(song);
            if (token != _loadToken) return;
            await load(resolved);
          } on PlayerInterruptedException {
            rethrow;
          } catch (e) {
            if (token != _loadToken) return;
            _debug('load failed ${song.id}${hadLink ? ' (kept link)' : ''}: $e');
            if (LibraryStore.isMine(song.id)) rethrow; // «أغانيي»: no page to read again
            // The link kept with the song (in recent, liked or a playlist) may
            // be old: read the song page again and try once more.
            resolved = await api.resolveSong(song, fresh: true);
            if (token != _loadToken) return;
            _debug('fresh link ${song.id}: ${resolved.audioUrl != song.audioUrl ? 'changed' : 'same'}');
            await load(resolved);
          }
        }
      }
      if (token != _loadToken) return;
      final resume = _resumeAt;
      if (resume != null) {
        _resumeAt = null;
        if (resume > Duration.zero) await _player.seek(resume);
      }
      _loading = false;
      _errorsInRow = 0;
      unawaited(_applySavedEqualizer());
      final fade = library.fadeSeconds;
      if (fade > 0) {
        await _player.setVolume(0);
        unawaited(_player.play());
        unawaited(_ramp(1, Duration(seconds: fade)));
      } else {
        await _player.setVolume(1);
        unawaited(_player.play());
      }
      if (resolved.isRadio) {
        _countSong = null;
      } else {
        _startListenCount(resolved);
        unawaited(_prefetch(i + 1));
      }
    } catch (e) {
      _debug('load failed ${song.id}: $e');
      if (token != _loadToken) return;
      _loading = false;
      if (song.isRadio) {
        _errors.add('تعذّر تشغيل ${song.title} الآن. قد يكون البث متوقفاً.');
        return;
      }
      _errorsInRow++;
      _errors.add('تعذر تشغيل "${song.title}"');
      if (_errorsInRow < 3 && i < _songs.length - 1) {
        await _playIndex(i + 1);
        return;
      }
      _errorsInRow = 0;
    } finally {
      if (token == _loadToken) {
        _loading = false;
        _broadcast();
      }
    }
  }

  Future<void> _prefetch(int i) async {
    if (i < 0 || i >= _songs.length || _songs[i].audioUrl != null || _songs[i].isRadio) return;
    if (downloads?.isDownloaded(_songs[i].id) ?? false) return;
    try {
      final r = await api.resolveSong(_songs[i]);
      if (i < _songs.length && _songs[i].id == r.id) _songs[i] = r;
    } catch (_) {}
  }

  // ---------------------------------------------------------------- loading ahead

  int _aheadFor = -1;
  String? _aheadLoading;
  Directory? _aheadDir;

  Future<Directory> _aheadDirectory() async {
    final d = _aheadDir ??= Directory('${(await getTemporaryDirectory()).path}/ahead');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<String?> _prefetchedPath(String songId) async {
    try {
      final f = File('${(await _aheadDirectory()).path}/$songId.mp3');
      return await f.exists() ? f.path : null;
    } catch (_) {
      return null;
    }
  }

  /// Once the current song is fully loaded, quietly load the next one to the
  /// phone so it starts at once and doesn't stop if the signal gets weak.
  void _watchBuffer(Duration buffered) {
    final d = _player.duration;
    if (d == null || _loading || _aheadFor == _index) return;
    if (buffered >= d - const Duration(seconds: 2)) {
      _aheadFor = _index;
      unawaited(_loadAhead(_index + 1));
    }
  }

  Future<void> _loadAhead(int i) async {
    if (i < 0 || i >= _songs.length) return;
    final song = _songs[i];
    if (song.isRadio || (downloads?.isDownloaded(song.id) ?? false) || _aheadLoading == song.id) return;
    // «أغانيي»: files are already on the phone, and links are kept online on purpose.
    if (LibraryStore.isMine(song.id)) return;
    if (await _prefetchedPath(song.id) != null) return;
    _aheadLoading = song.id;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    File? part;
    try {
      final dir = await _aheadDirectory();
      final r = await api.resolveWorking(song);
      if (i < _songs.length && _songs[i].id == r.id) _songs[i] = r;
      final url = r.audioUrl;
      if (url == null) return;
      final req = await client.getUrl(Uri.parse(url));
      CatalogApi.audioHeaders.forEach(req.headers.set);
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        return;
      }
      part = File('${dir.path}/${song.id}.part');
      await res.pipe(part.openWrite());
      final size = await part.length();
      if (size < 64 * 1024 || (res.contentLength > 0 && size != res.contentLength)) {
        await part.delete();
        return;
      }
      await part.rename('${dir.path}/${song.id}.mp3');
      await _trimAhead(dir);
    } catch (_) {
      try {
        if (part != null && await part.exists()) await part.delete();
      } catch (_) {}
    } finally {
      client.close(force: true);
      if (_aheadLoading == song.id) _aheadLoading = null;
    }
  }

  /// Keeps only the few most recent songs loaded ahead.
  Future<void> _trimAhead(Directory dir) async {
    final files = await dir.list().where((e) => e is File && e.path.endsWith('.mp3')).cast<File>().toList();
    if (files.length <= 6) return;
    final stamped = <MapEntry<File, DateTime>>[];
    for (final f in files) {
      stamped.add(MapEntry(f, await f.lastModified()));
    }
    stamped.sort((a, b) => b.value.compareTo(a.value));
    final current = currentSong?.id;
    for (final e in stamped.skip(6)) {
      if (current != null && e.key.path.endsWith('/$current.mp3')) continue;
      try {
        await e.key.delete();
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------- radio

  /// Station list and pins, for Android Auto's radio folder.
  RadioStore? radio;
  String? _nowPlaying;
  int _radioRetries = 0;

  /// The song or programme a station says is on now (ICY metadata).
  void _onIcy(IcyMetadata? m) {
    final song = currentSong;
    if (song == null || !song.isRadio) return;
    var title = m?.info?.title?.trim();
    if (title == null || title.isEmpty) return;
    // Many stations send UTF-8 that arrives read as Latin-1.
    try {
      title = utf8.decode(latin1.encode(title));
    } catch (_) {}
    if (title == _nowPlaying) return;
    _nowPlaying = title;
    mediaItem.add(toMediaItem(song));
  }

  Future<void> _onCompleted() async {
    // A live stream that stops has dropped: reconnect a few times.
    final live = currentSong;
    if (live != null && live.isRadio) {
      if (_radioRetries++ < 3) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (currentSong?.id == live.id) await _playIndex(_index);
      } else {
        _errors.add('انقطع بث ${live.title}.');
      }
      return;
    }
    // A song played again (repeat one) counts again once it's been listened to.
    final again = _countSong;
    if (again != null) _startListenCount(again);
    if (_handlingCompletion) return;
    _handlingCompletion = true;
    try {
      if (_sleepAfterSong) {
        // Sleep timer set to "end of this song".
        _sleepAfterSong = false;
        _sleepChanged.add(null);
        await _player.pause();
        await _player.seek(Duration.zero);
        await _player.setVolume(1);
        return;
      }
      if (_repeat == AudioServiceRepeatMode.one) {
        await _player.seek(Duration.zero);
        unawaited(_player.play());
      } else if (_nextReady(_index + 1)) {
        await _handoff();
      } else if (_index < _songs.length - 1) {
        await _playIndex(_index + 1);
      } else if (_repeat != AudioServiceRepeatMode.none && _songs.isNotEmpty) {
        await _playIndex(0);
      } else if (await _appendSimilar()) {
        await _playIndex(_index + 1);
      } else {
        await _player.pause();
        await _player.seek(Duration.zero);
      }
    } finally {
      _handlingCompletion = false;
    }
  }

  // ---------------------------------------------------------------- transport controls

  @override
  Future<void> play() async {
    await _restoring;
    if (_index < 0) {
      if (_songs.isNotEmpty) await _playIndex(0);
      return;
    }
    if (_player.processingState == ProcessingState.idle || _resumeAt != null) {
      await _playIndex(_index);
      return;
    }
    _restoreVolume();
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    _resumeAfterInterruption = false;
    _endFadeAway();
    await _player.pause();
    _saveSessionSoon(now: true);
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _dropStandby();
    _saveSessionSoon(now: true);
    await _player.stop();
    playbackState.add(playbackState.value.copyWith(processingState: AudioProcessingState.idle, playing: false));
  }

  @override
  Future<void> seek(Duration position) async {
    if (_resumeAt != null) {
      _resumeAt = position;
      _posCtl.add(position);
      _broadcast();
      return;
    }
    if (_fadingOut) {
      _cancelRamp();
      _fadingOut = false;
      await _player.setVolume(1);
    }
    await _player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    if (_index < _songs.length - 1) {
      await _playIndex(_index + 1);
    } else if (_songs.isNotEmpty && _repeat != AudioServiceRepeatMode.none) {
      await _playIndex(0);
    } else if (await _appendSimilar()) {
      await _playIndex(_index + 1);
    }
  }

  /// When the list has ended: add songs similar to the list that started it.
  /// Only ever called after the last song, so a shuffled list never mixes
  /// with suggestions. Each new batch is based on the original list again.
  Future<bool> _appendSimilar() async {
    if (_songs.any((s) => s.isRadio)) return false;
    if (!library.autoplay || _appending || _songs.isEmpty) return false;
    _appending = true;
    try {
      final exclude = <String>{
        ..._songs.map((s) => s.id),
        ...library.recent.take(40).map((s) => s.id),
      };
      final seed = _seed.isEmpty ? _songs : _seed;
      var more = catalog?.similarTo(seed, tag: _seedTag, exclude: exclude) ?? const <Song>[];
      if (more.isEmpty && currentSong != null) {
        // No catalogue match: fall back to the songs the site lists as related.
        try {
          more = (await api.relatedSongs(currentSong!.id))
              .where((s) => !exclude.contains(s.id) && !library.isSuppressed(s))
              .take(20)
              .toList();
        } catch (_) {}
      }
      if (more.isEmpty) return false;
      final first = _autoplayFrom < 0;
      if (first) _autoplayFrom = _songs.length;
      _songs.addAll(more);
      _unshuffled?.addAll(more);
      _publishQueue();
      if (first) _errors.add('انتهت القائمة • نكمل بأغانٍ مشابهة');
      return true;
    } finally {
      _appending = false;
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3) || _index <= 0) {
      await _player.seek(Duration.zero);
    } else {
      await _playIndex(_index - 1);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => _playIndex(index);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode == AudioServiceRepeatMode.group ? AudioServiceRepeatMode.all : repeatMode;
    _broadcast();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final current = currentSong;
    if (shuffleMode == AudioServiceShuffleMode.none && _smart) _setSmart(false);
    if (shuffleMode == AudioServiceShuffleMode.none) {
      if (_unshuffled != null) {
        _songs = List.of(_unshuffled!);
        _unshuffled = null;
        _index = current == null ? -1 : _songs.indexOf(current);
      }
    } else if (_unshuffled == null && _songs.isNotEmpty) {
      _unshuffled = List.of(_songs);
      final rest = List.of(_songs);
      if (current != null) rest.remove(current);
      rest.shuffle(Random());
      _songs = [if (current != null) current, ...rest];
      _index = current == null ? -1 : 0;
    }
    _shuffle = shuffleMode == AudioServiceShuffleMode.none ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all;
    _publishQueue();
    _broadcast();
  }

  void cycleRepeat() {
    final next = switch (_repeat) {
      AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
      AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
      _ => AudioServiceRepeatMode.none,
    };
    setRepeatMode(next);
  }

  /// Off → shuffle → smart shuffle (shuffle plus a fitting song you haven't
  /// got in the list after every three) → off.
  void toggleShuffle() {
    if (_shuffle == AudioServiceShuffleMode.none) {
      setShuffleMode(AudioServiceShuffleMode.all);
    } else if (!_smart) {
      _setSmart(true);
    } else {
      _setSmart(false);
      setShuffleMode(AudioServiceShuffleMode.none);
    }
  }

  bool _smart = false;
  final Set<String> _smartIds = {};

  /// Whether smart shuffle is on (shown as a second shuffle state).
  bool get smartShuffle => _smart;

  /// Songs added by smart shuffle (marked in the queue).
  bool isSmartPick(Song s) => _smartIds.contains(s.id);

  void _setSmart(bool on) {
    if (on == _smart) return;
    _smart = on;
    if (on) {
      final cat = catalog;
      if (cat != null && cat.ready && _index >= 0) {
        final rest = _songs.sublist(_index + 1);
        final picks = Discovery(cat, library).smartPicks(_songs, (rest.length / 3).ceil().clamp(3, 40));
        final out = <Song>[];
        var p = 0;
        for (var i = 0; i < rest.length; i++) {
          out.add(rest[i]);
          if (i % 3 == 2 && p < picks.length) out.add(picks[p++]);
        }
        while (out.length < 6 && p < picks.length) {
          out.add(picks[p++]);
        }
        _smartIds.addAll(picks.take(p).map((s) => s.id));
        _songs = [..._songs.take(_index + 1), ...out];
      }
    } else if (_smartIds.isNotEmpty) {
      final current = currentSong;
      _songs = [
        for (var i = 0; i < _songs.length; i++)
          if (i == _index || !_smartIds.contains(_songs[i].id)) _songs[i]
      ];
      _index = current == null ? -1 : _songs.indexOf(current);
      _smartIds.clear();
    }
    _publishQueue();
    _broadcast();
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }


  // ---------------------------------------------------------------- next song ready (gapless, overlap)

  int _readyIndex = -1;
  String? _readyId;
  bool _readying = false;
  int _readyToken = 0;
  Timer? _fadeAwayTimer;
  AudioPlayer? _fadingAway;

  /// True when the other player holds song [i] and it's the next one.
  bool _nextReady(int i) =>
      i == _index + 1 &&
      i == _readyIndex &&
      i < _songs.length &&
      _songs[i].id == _readyId &&
      (_standby.processingState == ProcessingState.ready || _standby.processingState == ProcessingState.buffering);

  void _dropStandby() {
    _readyToken++;
    _readyIndex = -1;
    _readyId = null;
    _endFadeAway();
    if (_standby.processingState != ProcessingState.idle) unawaited(_standby.stop());
  }

  void _endFadeAway() {
    _fadeAwayTimer?.cancel();
    _fadeAwayTimer = null;
    final p = _fadingAway;
    _fadingAway = null;
    if (p != null) {
      unawaited(p.stop().then((_) => p.setVolume(1)));
    }
  }

  /// Near the end of a song, gets the next one ready in the other player;
  /// in overlap mode, starts it under the end of this one.
  void _watchNext(Duration pos) {
    final d = _player.duration;
    final song = currentSong;
    if (d == null || song == null || song.isRadio || _loading) return;
    if (_repeat == AudioServiceRepeatMode.one || _sleepAfterSong) return;
    final remaining = d - pos;
    final next = _index + 1;
    if (next >= _songs.length || _songs[next].isRadio) return;
    // Ready the next song near the end: once this one is fully loaded (so the
    // two don't share the connection), or in the last 20 s anyway. A song that
    // failed to get ready isn't tried again for a while: it loads the usual
    // way when its turn comes.
    final fullyLoaded = _player.bufferedPosition >= d - const Duration(seconds: 2);
    if (!_readying &&
        (_readyIndex != next || _songs[next].id != _readyId) &&
        _fadingAway == null &&
        remaining < const Duration(seconds: 40) &&
        (fullyLoaded || remaining < const Duration(seconds: 20)) &&
        !_readyFailedRecently(_songs[next].id)) {
      unawaited(_getReady(next));
    }
    final fade = library.fadeSeconds;
    if (library.crossfade &&
        fade > 0 &&
        _player.playing &&
        d.inSeconds >= fade * 3 &&
        remaining <= Duration(seconds: fade) &&
        remaining > const Duration(milliseconds: 300) &&
        _nextReady(next) &&
        !_handingOff) {
      unawaited(_handoff(overlap: remaining));
    }
  }

  Future<void> _getReady(int i) async {
    debugReadyCalls++;
    final song = _songs[i];
    final token = ++_readyToken;
    _readying = true;
    final sb = _standby;
    try {
      final local = downloads?.pathOf(song.id) ?? await _prefetchedPath(song.id);
      AudioSource src;
      if (local != null) {
        src = AudioSource.file(local, tag: song.id);
      } else {
        final r = await api.resolveWorking(song);
        if (token != _readyToken || i >= _songs.length || _songs[i].id != song.id) return;
        _songs[i] = r;
        src = AudioSource.uri(Uri.parse(r.audioUrl!), headers: _headersFor(r), tag: r.id);
      }
      if (token != _readyToken || !identical(sb, _standby)) return;
      await sb.setVolume(1);
      await sb.setAudioSource(src);
      if (token != _readyToken || i >= _songs.length || _songs[i].id != song.id) {
        unawaited(sb.stop());
        return;
      }
      _readyIndex = i;
      _readyId = song.id;
    } catch (e) {
      // Not ready: the song will load the usual way when its turn comes.
      _readyFailId = song.id;
      _readyFailAt = DateTime.now();
      _debug('ready failed ${song.id}: $e');
    } finally {
      if (token == _readyToken) _readying = false;
    }
  }

  /// The site's headers for its own links; none for «أغانيي» links and files.
  Map<String, String>? _headersFor(Song s) => LibraryStore.isMine(s.id) ? null : CatalogApi.audioHeaders;

  String? _readyFailId;
  DateTime? _readyFailAt;

  bool _readyFailedRecently(String id) =>
      _readyFailId == id && _readyFailAt != null && DateTime.now().difference(_readyFailAt!) < const Duration(minutes: 2);

  /// The last few problems, for checking (kept in memory only).
  final List<String> debugLog = [];
  int debugReadyCalls = 0;

  void _debug(String line) {
    debugLog.add('${DateTime.now().toIso8601String().substring(11, 19)} $line');
    if (debugLog.length > 60) debugLog.removeAt(0);
  }

  bool _handingOff = false;

  /// Moves to the next song, already loaded in the other player: at once (no
  /// gap), or under the last [overlap] of this one.
  Future<void> _handoff({Duration? overlap}) async {
    if (_handingOff) return;
    _handingOff = true;
    try {
      final old = _player;
      final i = _readyIndex;
      _readyIndex = -1;
      _readyId = null;
      _readyToken++;
      _loadToken++;
      _endFadeAway();
      _cancelRamp();
      _fadingOut = false;
      _active = 1 - _active;
      _index = i;
      _loading = false;
      _stopped = false;
      _nowPlaying = null;
      final song = _songs[i];
      final p = _player;
      mediaItem.add(toMediaItem(song));
      unawaited(_applySavedEqualizer(force: true));
      if (overlap != null) {
        await p.setVolume(0);
        unawaited(p.play());
        unawaited(_ramp(1, overlap));
        // The end of the last song fades away under the new one.
        _fadingAway = old;
        final start = old.volume;
        final steps = max(1, overlap.inMilliseconds ~/ 100);
        var step = 0;
        _fadeAwayTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
          step++;
          old.setVolume((start * (1 - step / steps)).clamp(0.0, 1.0).toDouble());
          if (step >= steps) {
            t.cancel();
            _endFadeAway();
          }
        });
      } else {
        unawaited(old.stop());
        final fade = library.fadeSeconds;
        if (!library.crossfade && fade > 0) {
          // "Fade" transitions: this song fades in, as when it loads normally.
          await p.setVolume(0);
          unawaited(p.play());
          unawaited(_ramp(1, Duration(seconds: fade)));
        } else {
          await p.setVolume(1);
          unawaited(p.play());
        }
      }
      _errorsInRow = 0;
      _radioRetries = 0;
      _startListenCount(song);
      unawaited(_prefetch(i + 1));
      _aheadFor = -1;
      _broadcast();
      _saveSessionSoon(now: true);
    } finally {
      _handingOff = false;
    }
  }

  // ---------------------------------------------------------------- last session

  static const _kSession = 'last_session_v1';
  Duration? _resumeAt;
  String? _resumeSongId;
  Timer? _saveTimer;
  DateTime _savedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Remembers the queue, the song and where it was, so the next time the app
  /// opens it's right there in the player, paused.
  void _saveSessionSoon({bool now = false}) {
    if (now) {
      _saveTimer?.cancel();
      _saveTimer = null;
      unawaited(_saveSession());
      return;
    }
    if (DateTime.now().difference(_savedAt) < const Duration(seconds: 10)) return;
    _savedAt = DateTime.now();
    unawaited(_saveSession());
  }

  Future<void> _saveSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final song = currentSong;
      if (song == null || _songs.isEmpty) return;
      // Keep up to 150 songs around the current one.
      final from = max(0, _index - 50);
      final list = _songs.sublist(from, min(_songs.length, from + 150));
      await prefs.setString(
          _kSession,
          jsonEncode({
            'songs': list.map((s) => s.toJson()).toList(),
            'index': _index - from,
            'pos': (_resumeAt ?? _player.position).inMilliseconds,
            'repeat': _repeat.index,
            'seedTag': _seedTag,
          }));
    } catch (_) {}
  }

  /// Puts the last session back (paused) when the app starts.
  Future<void>? _restoring;

  /// Brings back the last song and queue, paused where it stopped.
  Future<void> restoreSession() => _restoring ??= _restoreSession();

  Future<void> _restoreSession() async {
    if (_index >= 0 || _songs.isNotEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kSession);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final list = [
        for (final e in (j['songs'] as List? ?? const [])) Song.fromJson(Map<String, dynamic>.from(e as Map))
      ];
      final idx = (j['index'] as num?)?.toInt() ?? -1;
      if (list.isEmpty || idx < 0 || idx >= list.length || _index >= 0) return;
      _songs = list;
      _index = idx;
      _seedTag = j['seedTag'] as String?;
      _seed = const [];
      final r = (j['repeat'] as num?)?.toInt() ?? 0;
      _repeat = AudioServiceRepeatMode.values[r.clamp(0, AudioServiceRepeatMode.values.length - 1)];
      final song = _songs[idx];
      // Radio is live: start it fresh. A song resumes where it was.
      _resumeAt = song.isRadio ? Duration.zero : Duration(milliseconds: (j['pos'] as num?)?.toInt() ?? 0);
      _resumeSongId = song.id;
      mediaItem.add(toMediaItem(song));
      _publishQueue();
      _posCtl.add(_resumeAt!);
      _broadcast();
    } catch (_) {}
  }

  // ---------------------------------------------------------------- alarm

  /// Fills the queue for an alarm or a shortcut. Returns false if empty.
  Future<bool> _alarmSource(String source, {bool start = false}) async {
    List<Song> list = const [];
    var shuffle = true;
    final cat = catalog;
    switch (source) {
      case 'last':
        if (currentSong != null) {
          if (start) await play();
          return true;
        }
      case 'daylist':
        if (cat != null && cat.ready) list = Discovery(cat, library).daylist()?.songs ?? const [];
        shuffle = false;
      case 'downloads':
        list = (downloads?.songs ?? const <Song>[]);
      default:
        list = library.liked;
    }
    // Nothing there (or no internet for the catalogue): fall back on what's
    // on the phone, then the liked songs, then the last session.
    if (list.isEmpty) list = (downloads?.songs ?? const <Song>[]);
    if (list.isEmpty) list = library.liked;
    if (list.isEmpty) list = library.recent.take(40).toList();
    if (list.isEmpty) {
      if (currentSong != null && start) await play();
      return currentSong != null;
    }
    if (start) await playSongs(list, shuffle: shuffle);
    return true;
  }

  /// The song alarm: starts quietly and rises over a minute. Downloaded songs
  /// come first when there's no connection.
  Future<void> _alarm(String source) async {
    await _restoring;
    await _player.setVolume(0.15);
    _alarmRamp?.cancel();
    final ok = await _alarmSource(source, start: true);
    if (!ok) return;
    await _player.setVolume(0.15);
    var v = 0.15;
    _alarmRamp = Timer.periodic(const Duration(seconds: 2), (t) {
      v += 0.03;
      if (v >= 1 || !_player.playing && v > 0.4) {
        t.cancel();
        _player.setVolume(1);
        return;
      }
      _player.setVolume(v);
    });
  }

  Timer? _alarmRamp;

  // ---------------------------------------------------------------- fades

  Timer? _rampTimer;
  Completer<void>? _rampDone;
  bool _fadingOut = false;

  void _cancelRamp() {
    _rampTimer?.cancel();
    _rampTimer = null;
    if (_rampDone != null && !_rampDone!.isCompleted) _rampDone!.complete();
    _rampDone = null;
  }

  /// Full volume, unless a fade is moving it right now.
  void _restoreVolume() {
    if (_rampTimer == null && !_fadingOut && _player.volume < 1) _player.setVolume(1);
  }

  /// Moves the volume smoothly to [target] over [over].
  Future<void> _ramp(double target, Duration over) {
    _cancelRamp();
    final done = Completer<void>();
    _rampDone = done;
    final p = _player;
    final start = p.volume;
    final steps = max(1, over.inMilliseconds ~/ 100);
    var step = 0;
    _rampTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      step++;
      final v = start + (target - start) * (step / steps);
      p.setVolume(v.clamp(0.0, 1.0).toDouble());
      if (step >= steps) {
        t.cancel();
        if (!done.isCompleted) done.complete();
      }
    });
    return done.future;
  }

  /// Fades the end of a song out when "smooth transitions" is on.
  // ---------------------------------------------------------------- what counts as listened

  /// A song goes into "recently played" (and counts for suggestions and the
  /// artist ranking) only after 30 seconds of real listening, or half of a
  /// song shorter than a minute. Skips and seeking ahead don't count.
  static const Duration listenThreshold = Duration(seconds: 30);

  Song? _countSong;
  String? _fromPlaylist;
  Duration _listened = Duration.zero;
  Duration? _lastPos;
  bool _counted = false;

  void _startListenCount(Song song) {
    _countSong = song;
    _listened = Duration.zero;
    _lastPos = null;
    _counted = false;
  }

  void _countListen(Duration pos) {
    final song = _countSong;
    final last = _lastPos;
    _lastPos = pos;
    if (song == null || _counted || last == null || !_player.playing) return;
    final delta = pos - last;
    // Only time that actually played: a jump (seek) or going back doesn't count.
    if (delta <= Duration.zero || delta > const Duration(seconds: 2)) return;
    _listened += delta;
    final d = _player.duration;
    final need = d != null && d < const Duration(minutes: 1) ? d ~/ 2 : listenThreshold;
    if (_listened >= need) {
      _counted = true;
      // Private session, or a playlist kept out of the taste: not recorded.
      final fp = _fromPlaylist;
      if (library.privateSession || (fp != null && library.isExcluded(fp))) return;
      library.addRecent(song);
    }
  }

  void _watchFade(Duration pos) {
    if (library.crossfade) return; // overlap mode: see _watchNext
    final fade = library.fadeSeconds;
    final d = _player.duration;
    if (fade <= 0 || d == null || !_player.playing || _fadingOut) return;
    if (d.inSeconds < fade * 3 || _repeat == AudioServiceRepeatMode.one || _sleepAfterSong) return;
    final remaining = d - pos;
    if (remaining <= Duration(seconds: fade) && remaining > Duration.zero) {
      _fadingOut = true;
      unawaited(_ramp(0, remaining));
    }
  }

  Future<void> _fadeOutAndPause() async {
    final fade = library.fadeSeconds;
    if (fade > 0 && _player.volume > 0.05 && !_fadingOut) {
      await _ramp(0, Duration(milliseconds: min(800, fade * 250)));
    }
    await _player.pause();
  }

  // ---------------------------------------------------------------- sleep timer

  Timer? _sleepTimer;
  DateTime? _sleepAt;
  bool _sleepAfterSong = false;
  final StreamController<void> _sleepChanged = StreamController<void>.broadcast();

  /// Fires whenever the sleep timer is set, changed or finished.
  Stream<void> get sleepChanges => _sleepChanged.stream;
  DateTime? get sleepAt => _sleepAt;
  bool get sleepAfterSong => _sleepAfterSong;
  bool get sleepActive => _sleepAt != null || _sleepAfterSong;

  /// [after] = stop after this long; [endOfSong] = stop when the current song ends;
  /// both null/false = cancel.
  void setSleepTimer({Duration? after, bool endOfSong = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAt = null;
    _sleepAfterSong = endOfSong;
    if (after != null) {
      _sleepAt = DateTime.now().add(after);
      _sleepTimer = Timer(after, _sleepNow);
    }
    _sleepChanged.add(null);
  }

  Future<void> _sleepNow() async {
    _sleepTimer = null;
    _sleepAt = null;
    _sleepChanged.add(null);
    if (_player.playing) {
      await _ramp(0, const Duration(seconds: 8)); // gentle fade-out
      await _player.pause();
    }
    _cancelRamp();
    _fadingOut = false;
    await _player.setVolume(1);
  }

  // ---------------------------------------------------------------- equalizer

  static const _kEqOn = 'eq_enabled';
  static const _kEqGains = 'eq_gains';
  static const _kEqPreset = 'eq_preset';
  bool _eqApplied = false;

  /// Applies the saved equalizer once the audio output exists.
  Future<void> _applySavedEqualizer({bool force = false}) async {
    if ((_eqApplied && !force) || isDesktop) return;
    _eqApplied = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final on = prefs.getBool(_kEqOn) ?? false;
      final gains = (prefs.getStringList(_kEqGains) ?? const []).map(double.tryParse).toList();
      final params = await equalizer.parameters.timeout(const Duration(seconds: 5));
      for (var i = 0; i < params.bands.length && i < gains.length; i++) {
        final g = gains[i];
        if (g != null) await params.bands[i].setGain(g.clamp(params.minDecibels, params.maxDecibels).toDouble());
      }
      await equalizer.setEnabled(on);
    } catch (_) {
      _eqApplied = false; // try again with the next song
    }
  }

  /// Saves and applies equalizer settings (called by the equalizer screen).
  Future<void> saveEqualizer({required bool enabled, required List<double> gains, String? preset}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEqOn, enabled);
    await prefs.setStringList(_kEqGains, gains.map((g) => g.toStringAsFixed(2)).toList());
    if (preset != null) {
      await prefs.setString(_kEqPreset, preset);
    } else {
      await prefs.remove(_kEqPreset);
    }
    await equalizer.setEnabled(enabled);
  }

  Future<String?> savedEqualizerPreset() async =>
      (await SharedPreferences.getInstance()).getString(_kEqPreset);

  Future<bool> savedEqualizerEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_kEqOn) ?? false;

  // ---------------------------------------------------------------- Android Auto

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    switch (parentMediaId) {
      case AudioService.browsableRootId:
        return [
          MediaItem(id: 'liked', title: 'الأغاني المفضلة', playable: false),
          MediaItem(id: 'recent', title: 'استمعت مؤخراً', playable: false),
          MediaItem(id: 'playlists', title: 'قوائم التشغيل', playable: false),
          if ((downloads?.count ?? 0) > 0) MediaItem(id: 'downloads', title: 'التنزيلات', playable: false),
          MediaItem(id: 'latest', title: 'أحدث الأغاني', playable: false),
          if (catalog?.ready ?? false) MediaItem(id: 'browse', title: 'اكتشف', playable: false),
          if ((radio?.stations.length ?? 0) > 0) MediaItem(id: 'radio', title: 'راديو فلسطين', playable: false),
        ];
      case 'browse':
        return [
          for (final c in allCategories)
            if (c.dimension == Dimension.mood || c.dimension == Dimension.chart || c.dimension == Dimension.region)
              if ((catalog?.countFor(c.tag) ?? 0) > 0) MediaItem(id: 'tag:${c.tag}', title: c.nameAr, playable: false),
        ];
      case AudioService.recentRootId:
        final last = currentSong ?? (library.recent.isEmpty ? null : library.recent.first);
        return last == null ? [] : [toMediaItem(last, id: 'recent|${last.id}')];
      case 'playlists':
        return [
          for (final p in library.playlists) MediaItem(id: 'pl:${p.id}', title: p.name, playable: false),
        ];
      default:
        final list = await _listForContext(parentMediaId);
        return [for (final s in list.take(200)) toMediaItem(s, id: '$parentMediaId|${s.id}')];
    }
  }

  Future<List<Song>> _listForContext(String ctx) async {
    if (ctx == 'radio') return [for (final s in radio?.ordered ?? const <RadioStation>[]) s.toSong()];
    if (ctx == 'liked') return List.of(library.liked);
    if (ctx == 'recent') return List.of(library.recent);
    if (ctx == 'downloads') return List.of(downloads?.songs ?? const <Song>[]);
    if (ctx == 'latest') {
      try {
        return await api.latestSongs();
      } catch (_) {
        return [];
      }
    }
    if (ctx.startsWith('tag:')) return (catalog?.songsFor(ctx.substring(4)) ?? const <Song>[]).take(200).toList();
    if (ctx.startsWith('pl:')) return List.of(library.playlistById(ctx.substring(3))?.songs ?? const <Song>[]);
    return [];
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    await _restoring;
    final sep = mediaId.lastIndexOf('|');
    // The "resume" card (after a restart, or in the car): carry on from where
    // the song stopped, with the same queue.
    if (mediaId.startsWith('recent|') && currentSong?.id == mediaId.substring(7)) {
      await play();
      return;
    }
    if (sep < 0) {
      final idx = _songs.indexWhere((s) => s.id == mediaId);
      if (idx >= 0) await _playIndex(idx);
      return;
    }
    final ctx = mediaId.substring(0, sep);
    final list = await _listForContext(ctx);
    final songId = mediaId.substring(sep + 1);
    final idx = list.indexWhere((s) => s.id == songId);
    await playSongs(list, startIndex: idx < 0 ? 0 : idx, inspirationTag: ctx.startsWith('tag:') ? ctx.substring(4) : null);
  }

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async {
    if (query.trim().isEmpty) {
      final pool = library.liked.isNotEmpty ? library.liked : library.recent;
      if (pool.isNotEmpty) await playSongs(pool, shuffle: true);
      return;
    }
    final songs = api.searchSongsLocal(query);
    if (songs.isNotEmpty) {
      // "Play <song>" in the car: that song, then a mix inspired by it.
      await playSongMix(songs.first);
      return;
    }
    try {
      final singers = await api.searchSingers(query);
      if (singers.isNotEmpty) {
        final d = await api.singer(singers.first.id);
        await playSongs(d.songs);
      }
    } catch (_) {}
  }
}
