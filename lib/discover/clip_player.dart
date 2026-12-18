import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../data/catalog_api.dart';
import '../data/download_store.dart';
import '../data/models.dart';

/// Plays a short part of a song (for the discovery feed and the quiz), apart
/// from the main player.
class ClipPlayer {
  ClipPlayer(this.api, this.downloads);

  final CatalogApi api;
  final DownloadStore downloads;
  final AudioPlayer player = AudioPlayer();
  int _token = 0;
  Timer? _fade;

  /// Starts [song] at [at] (a share of its length) for [length]; with [loop]
  /// the part repeats. Returns false when the song can't be loaded.
  Future<bool> play(Song song, {double at = 0.35, Duration length = const Duration(seconds: 20), bool loop = true}) async {
    final token = ++_token;
    _fade?.cancel();
    try {
      await player.stop();
      final local = downloads.pathOf(song.id);
      Duration? total;
      if (local != null) {
        total = await player.setFilePath(local);
      } else {
        Future<Duration?> load(Song r) => player.setAudioSource(
            AudioSource.uri(Uri.parse(r.audioUrl!), headers: CatalogApi.audioHeaders, tag: r.id));
        try {
          final r = await api.resolveSong(song);
          if (token != _token) return false;
          total = await load(r);
        } on PlayerInterruptedException {
          return false;
        } catch (_) {
          // An old link: read the song page again and try once more.
          if (token != _token) return false;
          final r = await api.resolveSong(song, fresh: true);
          if (token != _token) return false;
          total = await load(r);
        }
      }
      if (token != _token) return false;
      final d = total ?? Duration(seconds: song.durationSec ?? 200);
      var start = d * at;
      if (start + length > d) start = d - length;
      if (start < Duration.zero) start = Duration.zero;
      await player.setClip(start: start, end: start + length < d ? start + length : d);
      await player.setLoopMode(loop ? LoopMode.one : LoopMode.off);
      await player.setVolume(0);
      unawaited(player.play());
      var v = 0.0;
      _fade = Timer.periodic(const Duration(milliseconds: 80), (t) {
        v += 0.08;
        player.setVolume(v.clamp(0.0, 1.0));
        if (v >= 1) t.cancel();
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    _token++;
    _fade?.cancel();
    await player.stop();
  }

  Future<void> dispose() async {
    _token++;
    _fade?.cancel();
    await player.dispose();
  }
}
