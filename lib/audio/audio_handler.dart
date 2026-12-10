import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart' as session;
import 'package:just_audio/just_audio.dart';

import '../catalog/catalog_store.dart';
import '../catalog/taxonomy.dart';
import '../data/catalog_api.dart';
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
  final AudioPlayer _player = AudioPlayer();
  final StreamController<String> _errors = StreamController<String>.broadcast();

  List<Song> _songs = [];
  List<Song>? _unshuffled;
  int _index = -1;
  int _loadToken = 0;
  int _errorsInRow = 0;
  bool _loading = false;
  bool _handlingCompletion = false;
  bool _stopped = false;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  AudioServiceShuffleMode _shuffle = AudioServiceShuffleMode.none;

  List<Song> get songs => List.unmodifiable(_songs);
  int get currentIndex => _index;
  Song? get currentSong => (_index >= 0 && _index < _songs.length) ? _songs[_index] : null;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration> get bufferedStream => _player.bufferedPositionStream;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;
  Stream<String> get errors => _errors.stream;

  Future<void> _init() async {
    try {
      final s = await session.AudioSession.instance;
      await s.configure(const session.AudioSessionConfiguration.music());
      s.becomingNoisyEventStream.listen((_) => pause()); // headphones / car Bluetooth disconnected
    } catch (_) {}

    _player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object e, StackTrace st) {
        _errors.add('حدث خطأ أثناء التشغيل');
        _broadcast();
      },
    );
    _player.playingStream.listen((_) => _broadcast());
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _onCompleted();
    });
    _player.durationStream.listen((d) {
      final item = mediaItem.value;
      if (item != null && d != null && item.duration != d) {
        mediaItem.add(item.copyWith(duration: d));
      }
    });
    _broadcast();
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
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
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
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _index < 0 ? null : _index,
      repeatMode: _repeat,
      shuffleMode: _shuffle,
    ));
  }

  MediaItem toMediaItem(Song s, {String? id}) {
    final image = CatalogApi.displayImage(s.image) ?? catalog?.imageForSong(s);
    return MediaItem(
        id: id ?? s.id,
        title: s.title,
        artist: s.singer.isEmpty ? null : s.singer,
        album: (s.album == null || s.album!.isEmpty) ? 'MijWiz' : s.album,
        // No real picture → MijWiz artwork on the lock screen and in the car.
        artUri: image == null ? CatalogApi.fallbackArtUri : Uri.tryParse(image),
        artHeaders: image == null ? null : CatalogApi.imageHeaders,
        duration: (s.durationSec == null || s.durationSec == 0) ? null : Duration(seconds: s.durationSec!),
        playable: true,
      );
  }

  void _publishQueue() => queue.add(_songs.map((s) => toMediaItem(s)).toList());

  // ---------------------------------------------------------------- queue building

  /// Replaces the queue with [list] and starts playing.
  Future<void> playSongs(List<Song> list, {int startIndex = 0, bool shuffle = false}) async {
    if (list.isEmpty) return;
    _songs = List.of(list);
    _unshuffled = null;
    _shuffle = AudioServiceShuffleMode.none;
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
    final token = ++_loadToken;
    _stopped = false;
    _index = i;
    _loading = true;
    final song = _songs[i];
    mediaItem.add(toMediaItem(song));
    _broadcast();
    try {
      if (_player.playing) await _player.pause();
      final resolved = await api.resolveSong(song);
      if (token != _loadToken) return;
      _songs[i] = resolved;
      final ui = _unshuffled?.indexOf(resolved) ?? -1;
      if (ui >= 0) _unshuffled![ui] = resolved;
      mediaItem.add(toMediaItem(resolved));
      _publishQueue();
      await _player.setAudioSource(
        AudioSource.uri(Uri.parse(resolved.audioUrl!), headers: CatalogApi.audioHeaders, tag: resolved.id),
      );
      if (token != _loadToken) return;
      _loading = false;
      _errorsInRow = 0;
      unawaited(_player.play());
      library.addRecent(resolved);
      unawaited(_prefetch(i + 1));
    } catch (e) {
      if (token != _loadToken) return;
      _loading = false;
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
    if (i < 0 || i >= _songs.length || _songs[i].audioUrl != null) return;
    try {
      final r = await api.resolveSong(_songs[i]);
      if (i < _songs.length && _songs[i].id == r.id) _songs[i] = r;
    } catch (_) {}
  }

  Future<void> _onCompleted() async {
    if (_handlingCompletion) return;
    _handlingCompletion = true;
    try {
      if (_repeat == AudioServiceRepeatMode.one) {
        await _player.seek(Duration.zero);
        unawaited(_player.play());
      } else if (_index < _songs.length - 1) {
        await _playIndex(_index + 1);
      } else if (_repeat != AudioServiceRepeatMode.none && _songs.isNotEmpty) {
        await _playIndex(0);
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
    if (_index < 0) {
      if (_songs.isNotEmpty) await _playIndex(0);
      return;
    }
    if (_player.processingState == ProcessingState.idle) {
      await _playIndex(_index);
      return;
    }
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    _stopped = true;
    await _player.stop();
    playbackState.add(playbackState.value.copyWith(processingState: AudioProcessingState.idle, playing: false));
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_index < _songs.length - 1) {
      await _playIndex(_index + 1);
    } else if (_songs.isNotEmpty && _repeat != AudioServiceRepeatMode.none) {
      await _playIndex(0);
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

  void toggleShuffle() => setShuffleMode(
      _shuffle == AudioServiceShuffleMode.none ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none);

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }

  // ---------------------------------------------------------------- Android Auto

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    switch (parentMediaId) {
      case AudioService.browsableRootId:
        return [
          MediaItem(id: 'liked', title: 'الأغاني المفضلة', playable: false),
          MediaItem(id: 'recent', title: 'استمعت مؤخراً', playable: false),
          MediaItem(id: 'playlists', title: 'قوائم التشغيل', playable: false),
          MediaItem(id: 'latest', title: 'أحدث الأغاني', playable: false),
          if (catalog?.ready ?? false) MediaItem(id: 'browse', title: 'اكتشف', playable: false),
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
    if (ctx == 'liked') return List.of(library.liked);
    if (ctx == 'recent') return List.of(library.recent);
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
    final sep = mediaId.lastIndexOf('|');
    if (sep < 0) {
      final idx = _songs.indexWhere((s) => s.id == mediaId);
      if (idx >= 0) await _playIndex(idx);
      return;
    }
    final list = await _listForContext(mediaId.substring(0, sep));
    final songId = mediaId.substring(sep + 1);
    final idx = list.indexWhere((s) => s.id == songId);
    await playSongs(list, startIndex: idx < 0 ? 0 : idx);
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
      await playSongs(songs);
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
