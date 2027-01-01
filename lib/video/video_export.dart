import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../data/catalog_api.dart';
import '../data/models.dart';
import '../platform/desktop.dart';
import 'ffmpeg_video.dart';
import 'video_scene.dart';

/// The shapes a video can take, with the pixel size each platform wants.
enum VideoShape { story, post, square, wide }

extension VideoShapeInfo on VideoShape {
  String get ratio => switch (this) {
        VideoShape.story => '9:16',
        VideoShape.post => '4:5',
        VideoShape.square => '1:1',
        VideoShape.wide => '16:9',
      };
  String get use => switch (this) {
        VideoShape.story => 'ريلز · تيك توك · ستوري',
        VideoShape.post => 'بوست · كاروسيل',
        VideoShape.square => 'مربع',
        VideoShape.wide => 'عرضي · فيسبوك · يوتيوب',
      };
  int get width => switch (this) {
        VideoShape.story => 1080,
        VideoShape.post => 1080,
        VideoShape.square => 1080,
        VideoShape.wide => 1920,
      };
  int get height => switch (this) {
        VideoShape.story => 1920,
        VideoShape.post => 1350,
        VideoShape.square => 1080,
        VideoShape.wide => 1080,
      };
  double get aspect => width / height;
}

/// Video codec inside the MP4. H.264 is what every platform recommends;
/// H.265 makes smaller files and is accepted by Instagram, TikTok and Facebook.
enum VideoCodec { h264, h265 }

class VideoExportResult {
  VideoExportResult(this.path, this.inGallery, this.bytes);
  final String path;
  final bool inGallery;
  final int bytes;
}

class VideoExportCancelled implements Exception {}

/// One part of a video's sound: [durMs] of a song from [startMs], or silence
/// when [path] is null. Parts follow each other.
class AudioPart {
  const AudioPart(this.path, this.startMs, this.durMs, {this.fadeInMs = 300, this.fadeOutMs = 600});
  final String? path;
  final int startMs;
  final int durMs;
  final int fadeInMs;
  final int fadeOutMs;

  Map<String, Object?> toMap() =>
      {'path': path, 'startMs': startMs, 'durMs': durMs, 'fadeInMs': fadeInMs, 'fadeOutMs': fadeOutMs};
}

/// Renders the frames, hands them to the phone's encoder and saves the MP4.
class VideoExporter {
  static const _ch = MethodChannel('mijwiz/video');
  static const fps = 30;

  /// The whole song's loudness in [buckets] parts (0–1), for picking the part.
  static Future<List<double>?> waveform(String path, {int buckets = 160}) async {
    if (isDesktop) return FfmpegVideo.waveform(path, buckets);
    try {
      final r = await _ch.invokeMethod<Object>('waveform', {'path': path, 'buckets': buckets});
      if (r is Float64List) return r.toList();
      if (r is List) return [for (final e in r) (e as num).toDouble()];
    } catch (_) {}
    return null;
  }

  /// A frame of a background video at [ms], decoded.
  static Future<ui.Image?> videoFrame(String path, int ms, {int maxW = 720}) async {
    if (isDesktop) return FfmpegVideo.frame(path, ms, maxW);
    try {
      final bytes = await _ch.invokeMethod<Uint8List>('videoFrame', {'path': path, 'ms': ms, 'maxW': maxW});
      if (bytes == null) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      final f = await codec.getNextFrame();
      codec.dispose();
      return f.image;
    } catch (_) {
      return null;
    }
  }

  /// A background video's length in milliseconds (0 if unknown).
  static Future<int> videoLength(String path) async {
    if (isDesktop) return FfmpegVideo.lengthMs(path);
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('videoInfo', {'path': path});
      return (m?['durationMs'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<bool> hevcAvailable() async {
    if (isDesktop) return Desktop.hasFfmpeg;
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('caps');
      return r?['hevc'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Bit rate that keeps the file under ~70 MB (TikTok's limit for uploads
  /// from Android is 72 MB) and at most 10 Mb/s.
  static int bitrateFor(int seconds, VideoCodec codec, bool withAudio) {
    final budget = (70 * 8 * 1000 * 1000) ~/ seconds.clamp(1, 100000) - (withAudio ? 200000 : 0);
    final top = codec == VideoCodec.h265 ? 6000000 : 10000000;
    return budget.clamp(2000000, top);
  }

  bool _cancel = false;
  void cancel() => _cancel = true;

  /// The song's MP3 on the phone: a downloaded copy, or fetched now.
  static Future<String?> songFile(Song song, CatalogApi api, String? downloaded) async {
    if (downloaded != null && await File(downloaded).exists()) return downloaded;
    // «أغانيي» from the phone: read in place.
    if (song.audioUrl?.startsWith('content://') == true) return song.audioUrl;
    // «أغانيي» from the computer.
    if (song.audioUrl?.startsWith('file:') == true) return FfmpegVideo.localPath(song.audioUrl!);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/export-${song.id}.mp3');
    if (await f.exists() && await f.length() > 64 * 1024) return f.path;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final r = await api.resolveWorking(song);
      final url = r.audioUrl;
      if (url == null) return null;
      final req = await client.getUrl(Uri.parse(url));
      if (!song.id.startsWith('u:')) CatalogApi.audioHeaders.forEach(req.headers.set);
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final part = File('${f.path}.part');
      await res.pipe(part.openWrite());
      await part.rename(f.path);
      return f.path;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<VideoExportResult> run({
    required VideoScene scene,
    required VideoShape shape,
    required VideoCodec codec,
    required bool withAudio,
    required String? audioPath,
    required String fileName,
    required void Function(double progress, String stage) onProgress,
    double fadeInSec = 0,
    double fadeOutSec = 0,
    String? backgroundVideo,
    List<AudioPart>? audioParts,
  }) async {
    if (isDesktop) {
      return _runDesktop(
        audioParts: audioParts,
        scene: scene,
        shape: shape,
        codec: codec,
        withAudio: withAudio,
        audioPath: audioPath,
        fileName: fileName,
        onProgress: onProgress,
        fadeInSec: fadeInSec,
        fadeOutSec: fadeOutSec,
        backgroundVideo: backgroundVideo,
      );
    }
    final seconds = scene.durationSec;
    final frames = seconds * fps;
    List<double>? levels;
    if (audioParts != null) {
      // Several songs one after the other (a challenge).
      onProgress(0, 'تجهيز الصوت…');
      try {
        final r = await _ch.invokeMethod<Object>('prepareAudioParts', {
          'parts': [for (final p in audioParts) p.toMap()],
          'fps': fps,
          'encode': withAudio,
        });
        if (r is Float64List) levels = r;
        if (r is List) levels = r.map((e) => (e as num).toDouble()).toList();
        if (levels != null && levels.every((v) => v < 0.01)) levels = null;
      } catch (_) {
        if (withAudio) rethrow;
      }
    } else if (audioPath != null) {
      onProgress(0, 'تجهيز الصوت…');
      try {
        final r = await _ch.invokeMethod<Object>('prepareAudio', {
          'path': audioPath,
          'startMs': scene.startSec * 1000,
          'durMs': seconds * 1000,
          'fps': fps,
          'encode': withAudio,
          'fadeInMs': (fadeInSec * 1000).round(),
          'fadeOutMs': (fadeOutSec * 1000).round(),
        });
        if (r is Float64List) levels = r;
        if (r is List) levels = r.map((e) => (e as num).toDouble()).toList();
        // Silence (or nothing decoded): keep the bars moving anyway.
        if (levels != null && levels.every((v) => v < 0.01)) levels = null;
      } catch (_) {
        if (withAudio) rethrow;
      }
    }
    if (_cancel) throw VideoExportCancelled();
    final size = await _ch.invokeMapMethod<String, dynamic>('begin', {
      'width': shape.width,
      'height': shape.height,
      'fps': fps,
      'bitrate': bitrateFor(seconds, codec, withAudio),
      'hevc': codec == VideoCodec.h265,
    });
    final w = (size?['width'] as int?) ?? shape.width;
    final h = (size?['height'] as int?) ?? shape.height;
    final frameSize = ui.Size(w.toDouble(), h.toDouble());
    // A background video: a new frame every other video frame (15 a second),
    // looping if it's shorter than the clip.
    final bgLen = backgroundVideo == null ? 0 : await videoLength(backgroundVideo);
    ui.Image? bg;
    var bgAt = -1;
    try {
      for (var i = 0; i < frames; i++) {
        if (_cancel) throw VideoExportCancelled();
        final t = i / fps;
        var frameScene = scene;
        if (backgroundVideo != null) {
          final step = i ~/ 2;
          if (step != bgAt) {
            bgAt = step;
            var ms = (t * 1000).round();
            if (bgLen > 0) ms %= bgLen;
            final next = await videoFrame(backgroundVideo, ms, maxW: w);
            if (next != null) {
              bg?.dispose();
              bg = next;
            }
          }
          frameScene = scene.withBackdrop(bg);
        }
        final level = levels != null && levels.isNotEmpty
            ? levels[i.clamp(0, levels.length - 1)]
            : VideoScene.syntheticLevel(t);
        final rec = ui.PictureRecorder();
        frameScene.paint(ui.Canvas(rec), frameSize, t, level);
        final pic = rec.endRecording();
        final img = await pic.toImage(w, h);
        pic.dispose();
        final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        img.dispose();
        await _ch.invokeMethod<void>('frame', {'rgba': data!.buffer.asUint8List(), 'index': i});
        if (i % 5 == 0) onProgress(i / frames, 'إنشاء الفيديو…');
      }
      onProgress(1, 'حفظ الفيديو…');
      final r = await _ch.invokeMapMethod<String, dynamic>('finish', {'name': fileName});
      return VideoExportResult(r!['path'] as String, r['gallery'] != null, (r['bytes'] as num).toInt());
    } catch (e) {
      try {
        await _ch.invokeMethod<void>('cancel');
      } catch (_) {}
      rethrow;
    } finally {
      bg?.dispose();
    }
  }

  /// Windows: the same frames, encoded by ffmpeg into Videos\MijWiz.
  Future<VideoExportResult> _runDesktop({
    required VideoScene scene,
    required VideoShape shape,
    required VideoCodec codec,
    required bool withAudio,
    required String? audioPath,
    required String fileName,
    required void Function(double progress, String stage) onProgress,
    double fadeInSec = 0,
    double fadeOutSec = 0,
    String? backgroundVideo,
    List<AudioPart>? audioParts,
  }) async {
    if (!Desktop.hasFfmpeg) throw Exception('ffmpeg.exe مش موجود جنب MijWiz.exe');
    final seconds = scene.durationSec;
    final frames = seconds * fps;
    final w = shape.width, h = shape.height;
    List<double>? levels;
    String? clip;
    if (audioParts != null) {
      onProgress(0, 'تجهيز الصوت…');
      levels = [];
      for (final p in audioParts) {
        final n = math.max(1, p.durMs * fps ~/ 1000);
        final l = p.path == null ? null : await FfmpegVideo.clipLevels(p.path!, p.startMs, p.durMs, fps);
        levels.addAll(l == null ? List<double>.filled(n, 0) : [...l.take(n), ...List<double>.filled(math.max(0, n - l.length), 0)]);
      }
      if (levels.every((v) => v < 0.01)) levels = null;
      if (withAudio) {
        clip = await FfmpegVideo.joinAudio(audioParts);
        if (clip == null) throw Exception('ما قدرنا نجهّز صوت الأغاني');
      }
    } else if (audioPath != null) {
      onProgress(0, 'تجهيز الصوت…');
      levels = await FfmpegVideo.clipLevels(audioPath, scene.startSec * 1000, seconds * 1000, fps);
      if (levels != null && levels.every((v) => v < 0.01)) levels = null;
      if (withAudio) {
        clip = await FfmpegVideo.clipAudio(audioPath, scene.startSec * 1000, seconds * 1000,
            (fadeInSec * 1000).round(), (fadeOutSec * 1000).round());
        if (clip == null) throw Exception('ما قدرنا نجهّز صوت الأغنية');
      }
    }
    if (_cancel) throw VideoExportCancelled();
    final enc = await FfmpegEncoder.start(
      width: w,
      height: h,
      fps: fps,
      bitrate: bitrateFor(seconds, codec, withAudio),
      hevc: codec == VideoCodec.h265,
      audio: clip,
    );
    // A background video: one frame every other video frame (15 a second).
    final bgFrames = backgroundVideo == null ? null : await FfmpegFrames.open(backgroundVideo, w, h, fps ~/ 2);
    final frameSize = ui.Size(w.toDouble(), h.toDouble());
    ui.Image? bg;
    try {
      for (var i = 0; i < frames; i++) {
        if (_cancel) throw VideoExportCancelled();
        final t = i / fps;
        var frameScene = scene;
        if (bgFrames != null) {
          if (i % 2 == 0) {
            final next = await bgFrames.next();
            if (next != null) {
              bg?.dispose();
              bg = next;
            }
          }
          frameScene = scene.withBackdrop(bg);
        }
        final level = levels != null && levels.isNotEmpty
            ? levels[i.clamp(0, levels.length - 1)]
            : VideoScene.syntheticLevel(t);
        final rec = ui.PictureRecorder();
        frameScene.paint(ui.Canvas(rec), frameSize, t, level);
        final pic = rec.endRecording();
        final img = await pic.toImage(w, h);
        pic.dispose();
        final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        img.dispose();
        await enc.add(data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        if (i % 5 == 0) onProgress(i / frames, 'إنشاء الفيديو…');
      }
      onProgress(1, 'حفظ الفيديو…');
      final f = await enc.finish(fileName);
      return VideoExportResult(f.path, true, await f.length());
    } catch (e) {
      enc.kill();
      rethrow;
    } finally {
      bgFrames?.close();
      bg?.dispose();
      if (clip != null) {
        try {
          File(clip).deleteSync();
        } catch (_) {}
      }
    }
  }
}
