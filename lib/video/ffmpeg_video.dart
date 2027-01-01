import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import '../platform/desktop.dart';
import 'video_export.dart';

/// The studio's video work on Windows, done by ffmpeg (shipped next to
/// MijWiz.exe): the same jobs the phone does with its own decoder and encoder.
class FfmpegVideo {
  FfmpegVideo._();

  /// A path ffmpeg can open ("file:///C:/…" from «أغانيي» → "C:\…").
  static String localPath(String p) => p.startsWith('file:') ? Uri.parse(p).toFilePath(windows: true) : p;

  /// Raw 16-bit mono PCM of (part of) a file.
  static Future<Int16List?> _pcm(String path, {int rate = 8000, int? startMs, int? durMs}) async {
    final args = [
      '-v', 'error', //
      if (startMs != null) ...['-ss', (startMs / 1000).toStringAsFixed(3)],
      if (durMs != null) ...['-t', (durMs / 1000).toStringAsFixed(3)],
      '-i', localPath(path),
      '-vn', '-ac', '1', '-ar', '$rate', '-f', 's16le', '-',
    ];
    try {
      final p = await Process.start(Desktop.ffmpeg, args);
      unawaited(p.stderr.drain<void>());
      final b = BytesBuilder(copy: false);
      await for (final c in p.stdout) {
        b.add(c);
      }
      await p.exitCode;
      final bytes = b.takeBytes();
      if (bytes.length < 2) return null;
      return bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.length ~/ 2);
    } catch (_) {
      return null;
    }
  }

  /// The whole song's loudness in [buckets] parts (0–1): peak per part.
  static Future<List<double>?> waveform(String path, int buckets) async {
    final pcm = await _pcm(path, rate: 4000);
    if (pcm == null || pcm.isEmpty) return null;
    final peaks = List<double>.filled(buckets, 0);
    for (var i = 0; i < pcm.length; i++) {
      final b = (i * buckets ~/ pcm.length).clamp(0, buckets - 1);
      final v = pcm[i].abs() / 32768.0;
      if (v > peaks[b]) peaks[b] = v;
    }
    final top = peaks.reduce(math.max);
    if (top <= 0) return null;
    return [for (final p in peaks) p / top];
  }

  /// Loudness per video frame of a part of the song, scaled like the phone's
  /// (95th percentile ≈ 1, quick rise, slow fall).
  static Future<List<double>?> clipLevels(String path, int startMs, int durMs, int fps) async {
    const rate = 16000;
    final pcm = await _pcm(path, rate: rate, startMs: startMs, durMs: durMs);
    if (pcm == null) return null;
    final count = math.max(1, durMs * fps ~/ 1000);
    final levels = List<double>.filled(count, 0);
    for (var k = 0; k < count; k++) {
      final a = k * rate ~/ fps, b = math.min(pcm.length, (k + 1) * rate ~/ fps);
      var sum = 0.0, m = 0;
      for (var i = a; i < b; i += 4) {
        final v = pcm[i] / 32768.0;
        sum += v * v;
        m++;
      }
      levels[k] = m == 0 ? 0 : math.sqrt(sum / m);
    }
    final sorted = [...levels]..sort();
    final top = math.max(1e-4, sorted[math.min(sorted.length - 1, (sorted.length * .95).floor())]);
    var smooth = 0.0;
    for (var k = 0; k < count; k++) {
      final v = (levels[k] / top).clamp(0.0, 1.0);
      smooth = v > smooth ? v : smooth * .82 + v * .18;
      levels[k] = smooth;
    }
    return levels;
  }

  /// The part of the song as AAC (48 kHz stereo, 192 kb/s) with its fades.
  static Future<String?> clipAudio(String path, int startMs, int durMs, int fadeInMs, int fadeOutMs) async {
    final out = '${(await getTemporaryDirectory()).path}\\mijwiz-clip-${DateTime.now().microsecondsSinceEpoch}.m4a';
    final d = durMs / 1000;
    final fades = [
      if (fadeInMs > 0) 'afade=t=in:st=0:d=${(fadeInMs / 1000).toStringAsFixed(2)}:curve=qua',
      if (fadeOutMs > 0)
        'afade=t=out:st=${(d - fadeOutMs / 1000).clamp(0, d).toStringAsFixed(2)}:d=${(fadeOutMs / 1000).toStringAsFixed(2)}:curve=qua',
    ];
    final r = await Process.run(Desktop.ffmpeg, [
      '-v', 'error', '-y', //
      '-ss', (startMs / 1000).toStringAsFixed(3), '-t', d.toStringAsFixed(3),
      '-i', localPath(path),
      '-vn', if (fades.isNotEmpty) ...['-af', fades.join(',')],
      '-ar', '48000', '-ac', '2', '-c:a', 'aac', '-b:a', '192k', out,
    ]);
    return r.exitCode == 0 && File(out).existsSync() ? out : null;
  }

  /// Several parts (songs or silence) one after the other, as one AAC file.
  static Future<String?> joinAudio(List<AudioPart> parts) async {
    final tmp = (await getTemporaryDirectory()).path;
    final pieces = <String>[];
    try {
      for (final p in parts) {
        String? piece;
        if (p.path == null) {
          piece = '$tmp\\mijwiz-silence-${DateTime.now().microsecondsSinceEpoch}.m4a';
          final r = await Process.run(Desktop.ffmpeg, [
            '-v', 'error', '-y', '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo', //
            '-t', (p.durMs / 1000).toStringAsFixed(3), '-c:a', 'aac', '-b:a', '192k', piece,
          ]);
          if (r.exitCode != 0) return null;
        } else {
          piece = await clipAudio(p.path!, p.startMs, p.durMs, p.fadeInMs, p.fadeOutMs);
        }
        if (piece == null) return null;
        pieces.add(piece);
      }
      final out = '$tmp\\mijwiz-joined-${DateTime.now().microsecondsSinceEpoch}.m4a';
      // Each piece padded or cut to its exact length, so the sound stays with the pictures.
      final filters = [
        for (var i = 0; i < parts.length; i++)
          '[$i:a]apad,atrim=0:${(parts[i].durMs / 1000).toStringAsFixed(3)},asetpts=PTS-STARTPTS[a$i]'
      ];
      final r = await Process.run(Desktop.ffmpeg, [
        '-v', 'error', '-y', //
        for (final p in pieces) ...['-i', p],
        '-filter_complex',
        '${filters.join(';')};${[for (var i = 0; i < parts.length; i++) '[a$i]'].join()}concat=n=${parts.length}:v=0:a=1[out]',
        '-map', '[out]', '-ar', '48000', '-ac', '2', '-c:a', 'aac', '-b:a', '192k', out,
      ]);
      return r.exitCode == 0 && File(out).existsSync() ? out : null;
    } finally {
      for (final p in pieces) {
        try {
          File(p).deleteSync();
        } catch (_) {}
      }
    }
  }

  /// A video's length in milliseconds (0 if unknown).
  static Future<int> lengthMs(String path) async {
    try {
      final r = await Process.run(Desktop.ffprobe, [
        '-v', 'quiet', '-show_entries', 'format=duration', '-of', 'default=nw=1:nk=1', localPath(path), //
      ]);
      return ((double.tryParse('${r.stdout}'.trim()) ?? 0) * 1000).round();
    } catch (_) {
      return 0;
    }
  }

  /// One frame of a video at [ms] (for the editor's preview).
  static Future<ui.Image?> frame(String path, int ms, int maxW) async {
    try {
      final p = await Process.start(Desktop.ffmpeg, [
        '-v', 'error', '-ss', (ms / 1000).toStringAsFixed(3), '-i', localPath(path), //
        '-frames:v', '1', '-vf', "scale='min($maxW,iw)':-2", '-f', 'image2pipe', '-vcodec', 'mjpeg', '-',
      ]);
      unawaited(p.stderr.drain<void>());
      final b = BytesBuilder(copy: false);
      await for (final c in p.stdout) {
        b.add(c);
      }
      await p.exitCode;
      final bytes = b.takeBytes();
      if (bytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      final f = await codec.getNextFrame();
      codec.dispose();
      return f.image;
    } catch (_) {
      return null;
    }
  }
}

/// Reads a background video as a stream of frames already sized to the video
/// (cover + crop), looping, at [fps] — one ffmpeg run for the whole export.
class FfmpegFrames {
  FfmpegFrames._(this._p, this.w, this.h) : _it = StreamIterator(_p.stdout);

  final Process _p;
  final int w, h;
  final StreamIterator<List<int>> _it;
  final _buf = BytesBuilder(copy: true);

  static Future<FfmpegFrames?> open(String path, int w, int h, int fps) async {
    try {
      final p = await Process.start(Desktop.ffmpeg, [
        '-v', 'error', '-stream_loop', '-1', '-i', FfmpegVideo.localPath(path), //
        '-an', '-vf', 'fps=$fps,scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h',
        '-pix_fmt', 'rgba', '-f', 'rawvideo', '-',
      ]);
      unawaited(p.stderr.drain<void>());
      return FfmpegFrames._(p, w, h);
    } catch (_) {
      return null;
    }
  }

  Future<ui.Image?> next() async {
    final need = w * h * 4;
    while (_buf.length < need) {
      if (!await _it.moveNext()) return null;
      _buf.add(_it.current);
    }
    final all = _buf.takeBytes();
    final frame = Uint8List.sublistView(all, 0, need);
    if (all.length > need) _buf.add(Uint8List.sublistView(all, need));
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(frame, w, h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }

  void close() {
    _p.kill();
    _it.cancel();
  }
}

/// Feeds raw frames to ffmpeg (H.264, yuv420p) and muxes the song's part in.
class FfmpegEncoder {
  FfmpegEncoder._(this._p, this._out, this._log);

  final Process _p;
  final String _out;
  final StringBuffer _log;

  static Future<FfmpegEncoder> start({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
    required bool hevc,
    String? audio,
  }) async {
    final out = '${(await getTemporaryDirectory()).path}\\mijwiz-video-${DateTime.now().microsecondsSinceEpoch}.mp4';
    final p = await Process.start(Desktop.ffmpeg, [
      '-v', 'error', '-y', //
      '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '${width}x$height', '-r', '$fps', '-i', '-',
      if (audio != null) ...['-i', audio],
      if (hevc) ...['-c:v', 'libx265', '-tag:v', 'hvc1'] else ...['-c:v', 'libx264', '-profile:v', 'high'],
      '-preset', 'fast', '-pix_fmt', 'yuv420p',
      '-b:v', '$bitrate', '-maxrate', '${bitrate * 3 ~/ 2}', '-bufsize', '${bitrate * 2}',
      if (audio != null) ...['-c:a', 'copy', '-shortest'],
      '-movflags', '+faststart', out,
    ]);
    final log = StringBuffer();
    p.stderr.transform(utf8.decoder).listen(log.write);
    return FfmpegEncoder._(p, out, log);
  }

  Future<void> add(Uint8List rgba) async {
    _p.stdin.add(rgba);
    await _p.stdin.flush();
  }

  /// Ends the video and moves it to Videos\MijWiz\[name].mp4.
  Future<File> finish(String name) async {
    await _p.stdin.close();
    final code = await _p.exitCode;
    final f = File(_out);
    if (code != 0 || !f.existsSync()) throw Exception('ffmpeg $code: $_log');
    var dest = File('${Desktop.videosDir.path}\\$name.mp4');
    for (var i = 2; dest.existsSync(); i++) {
      dest = File('${Desktop.videosDir.path}\\$name ($i).mp4');
    }
    try {
      return await f.rename(dest.path);
    } catch (_) {
      final c = await f.copy(dest.path);
      await f.delete();
      return c;
    }
  }

  void kill() {
    _p.kill();
    try {
      File(_out).deleteSync();
    } catch (_) {}
  }
}
