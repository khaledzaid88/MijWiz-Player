// Runs the real video export on an Android emulator (see
// .github/workflows/video-test.yml) and saves the videos and still frames so
// they can be checked.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/theme/themes.dart';
import 'package:mijwiz/video/video_export.dart';
import 'package:mijwiz/video/video_scene.dart';
import 'package:path_provider/path_provider.dart';

/// 12 s of stereo 44.1 kHz test sound whose loudness rises and falls.
Future<String> _testSong(Directory dir) async {
  const rate = 44100, secs = 12;
  final n = rate * secs;
  final data = ByteData(44 + n * 4);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  data.setUint32(4, 36 + n * 4, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 2, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 4, Endian.little);
  data.setUint16(32, 4, Endian.little);
  data.setUint16(34, 16, Endian.little);
  str(36, 'data');
  data.setUint32(40, n * 4, Endian.little);
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    final env = 0.15 + 0.85 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 1.5)).abs();
    final v = (math.sin(2 * math.pi * 220 * t) * 0.6 + math.sin(2 * math.pi * 330 * t) * 0.3) * env;
    final s = (v * 30000).round().clamp(-32768, 32767);
    data.setInt16(44 + i * 4, s, Endian.little);
    data.setInt16(46 + i * 4, s, Endian.little);
  }
  final f = File('${dir.path}/test-song.wav');
  await f.writeAsBytes(data.buffer.asUint8List());
  return f.path;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('video export', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/vtest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    final song = await _testSong(await getTemporaryDirectory());
    final themes = <MijTheme>[...mijThemes, holidayTheme];
    MijTheme th(String id) => themes.firstWhere((t) => t.id == id);
    VideoScene scene(VideoLook look, String theme, int dur) => VideoScene(
          look: look,
          theme: th(theme),
          title: 'اسم الأغنية الطويل نوعاً ما',
          singer: 'اسم المطرب',
          startSec: 65,
          durationSec: dur,
        );

    // Still frames: every look in every shape.
    final ids = ['mahragan', 'holiday', 'tarab', 'andalus'];
    var k = 0;
    for (final look in VideoLook.values) {
      for (final shape in VideoShape.values) {
        final s = scene(look, ids[k++ % ids.length], 30);
        final rec = ui.PictureRecorder();
        s.paint(ui.Canvas(rec), ui.Size(shape.width.toDouble(), shape.height.toDouble()), 2.5, 0.8);
        final img = await rec.endRecording().toImage(shape.width ~/ 3, shape.height ~/ 3);
        // (drawn at full size, saved small: scale the picture down)
        img.dispose();
        final rec2 = ui.PictureRecorder();
        final c = ui.Canvas(rec2)..scale(1 / 3);
        s.paint(c, ui.Size(shape.width.toDouble(), shape.height.toDouble()), 2.5, 0.8);
        final small = await rec2.endRecording().toImage(shape.width ~/ 3, shape.height ~/ 3);
        final png = await small.toByteData(format: ui.ImageByteFormat.png);
        await File('${out.path}/still-${look.name}-${shape.ratio.replaceAll(':', 'x')}.png')
            .writeAsBytes(png!.buffer.asUint8List());
      }
    }

    final hevc = await VideoExporter.hevcAvailable();
    log.writeln('hevc available: $hevc');
    final cases = [
      (VideoLook.vinyl, 'mahragan', VideoShape.story, VideoCodec.h264, true),
      (VideoLook.wave, 'holiday', VideoShape.post, VideoCodec.h264, false),
      (VideoLook.title, 'tarab', VideoShape.square, hevc ? VideoCodec.h265 : VideoCodec.h264, true),
      (VideoLook.player, 'andalus', VideoShape.wide, VideoCodec.h264, true),
    ];
    for (final (look, theme, shape, codec, audio) in cases) {
      final sw = Stopwatch()..start();
      final name = 'video-${look.name}-${shape.ratio.replaceAll(':', 'x')}-${codec.name}${audio ? '-sound' : ''}';
      try {
        final r = await VideoExporter().run(
          scene: scene(look, theme, 4),
          shape: shape,
          codec: codec,
          withAudio: audio,
          audioPath: song,
          fileName: name,
          onProgress: (_, __) {},
        );
        await File(r.path).copy('${out.path}/$name.mp4');
        log.writeln('$name: OK ${r.bytes} bytes, gallery=${r.inGallery}, ${sw.elapsedMilliseconds} ms');
      } catch (e) {
        log.writeln('$name: FAILED $e');
      }
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
