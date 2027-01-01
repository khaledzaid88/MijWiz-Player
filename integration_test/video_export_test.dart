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
    final themes = <MijTheme>[...mijThemes];
    MijTheme th(String id) => themes.firstWhere((t) => t.id == id);
    // A made-up song picture: a pink sun over a dark purple sea.
    final coverRec = ui.PictureRecorder();
    final cc = ui.Canvas(coverRec);
    cc.drawRect(const ui.Rect.fromLTWH(0, 0, 600, 600), ui.Paint()..color = const ui.Color(0xFF3B1230));
    cc.drawCircle(const ui.Offset(220, 420), 290, ui.Paint()..color = const ui.Color(0xFFE0457B));
    cc.drawCircle(const ui.Offset(440, 150), 100, ui.Paint()..color = const ui.Color(0xFFF7B2C9));
    final coverImg = await coverRec.endRecording().toImage(600, 600);
    final artColor = await VideoScene.artColorOf(coverImg);
    log.writeln('art colour: $artColor');
    VideoScene scene(VideoLook look, String theme, int dur, {bool logo = false}) => VideoScene(
          look: look,
          theme: th(theme),
          title: 'اسم الأغنية الطويل نوعاً ما',
          singer: 'اسم المطرب',
          startSec: 3,
          durationSec: dur,
          useLogo: look.usesArtColours ? logo : (look == VideoLook.vinyl || look == VideoLook.player),
          cover: look.usesArtColours || look == VideoLook.quiz ? coverImg : null,
          artColor: look.usesArtColours ? artColor : null,
          quizChoices: look == VideoLook.quiz ? const ['اسم الأغنية الطويل', 'أغنية ثانية', 'وأغنية ثالثة'] : const [],
          quizAnswer: 1,
        );

    // Still frames: every look in every shape.
    final ids = ['mahragan', 'nineties', 'tarab', 'andalus', 'calm', 'morning'];
    var k = 0;
    for (final look in VideoLook.values) {
      for (final shape in VideoShape.values) {
        final s = scene(look, ids[k++ % ids.length], 30, logo: shape == VideoShape.square);
        // Drawn at full size, saved at a third.
        final rec2 = ui.PictureRecorder();
        final c = ui.Canvas(rec2)..scale(1 / 3);
        s.paint(c, ui.Size(shape.width.toDouble(), shape.height.toDouble()), 2.5, 0.8);
        final small = await rec2.endRecording().toImage(shape.width ~/ 3, shape.height ~/ 3);
        final png = await small.toByteData(format: ui.ImageByteFormat.png);
        await File('${out.path}/still-${look.name}-${shape.ratio.replaceAll(':', 'x')}.png')
            .writeAsBytes(png!.buffer.asUint8List());
      }
    }

    // «احزر الأغنية» while guessing and once the answer is out.
    for (final (name, at) in [('guess', 2.5), ('reveal', 14.5)]) {
      for (final shape in [VideoShape.story, VideoShape.square]) {
        final s = scene(VideoLook.quiz, shape == VideoShape.story ? 'nineties' : 'morning', 15);
        final rec2 = ui.PictureRecorder();
        final c = ui.Canvas(rec2)..scale(1 / 3);
        s.paint(c, ui.Size(shape.width.toDouble(), shape.height.toDouble()), at, 0.8);
        final small = await rec2.endRecording().toImage(shape.width ~/ 3, shape.height ~/ 3);
        final png = await small.toByteData(format: ui.ImageByteFormat.png);
        await File('${out.path}/still-quiz-$name-${shape.ratio.replaceAll(':', 'x')}.png').writeAsBytes(png!.buffer.asUint8List());
      }
    }

    final hevc = await VideoExporter.hevcAvailable();
    log.writeln('hevc available: $hevc');
    final cases = [
      (VideoLook.vinyl, 'mahragan', VideoShape.story, VideoCodec.h264, true),
      (VideoLook.wave, 'calm', VideoShape.post, VideoCodec.h264, false),
      (VideoLook.title, 'tarab', VideoShape.square, hevc ? VideoCodec.h265 : VideoCodec.h264, true),
      (VideoLook.player, 'andalus', VideoShape.wide, VideoCodec.h264, true),
      (VideoLook.auto, 'mahragan', VideoShape.story, VideoCodec.h264, true),
      (VideoLook.carplay, 'tarab', VideoShape.wide, VideoCodec.h264, true),
      (VideoLook.quiz, 'nineties', VideoShape.story, VideoCodec.h264, true),
    ];
    for (final (look, theme, shape, codec, audio) in cases) {
      final sw = Stopwatch()..start();
      final name = 'video-${look.name}-${shape.ratio.replaceAll(':', 'x')}-${codec.name}${audio ? '-sound' : ''}';
      try {
        final r = await VideoExporter().run(
          scene: scene(look, theme, look == VideoLook.quiz ? 6 : 4),
          shape: shape,
          codec: codec,
          withAudio: audio,
          audioPath: song,
          fileName: name,
          onProgress: (_, __) {},
          // The car looks also try the fades (in 1 s, out 1.5 s).
          fadeInSec: look.usesArtColours ? 1 : 0,
          fadeOutSec: look.usesArtColours ? 1.5 : 0,
        );
        await File(r.path).copy('${out.path}/$name.mp4');
        log.writeln('$name: OK ${r.bytes} bytes, gallery=${r.inGallery}, ${sw.elapsedMilliseconds} ms');
      } catch (e) {
        log.writeln('$name: FAILED $e');
      }
    }
    // «تحدي أغاني»: three rounds of 6 s in one video, then the last screen.
    try {
      final sw = Stopwatch()..start();
      VideoScene round(int i) => VideoScene(
            look: VideoLook.quiz,
            theme: th('nineties'),
            title: 'أغنية $i',
            singer: 'مطرب $i',
            startSec: i * 2,
            durationSec: 6,
            cover: coverImg,
            quizChoices: const ['خيار أول', 'خيار ثاني', 'خيار ثالث'],
            quizAnswer: i % 3,
            quizLabel: 'أغنية ${arabicDigits(i + 1)} من ٣',
            quizRevealSec: 3,
          );
      final challenge = QuizChallengeScene(
        rounds: [for (var i = 0; i < 3; i++) round(i)],
        roundSec: 6,
        theme: th('nineties'),
        answers: const ['أغنية أولى — مطرب', 'أغنية ثانية — مطرب', 'أغنية ثالثة — مطرب'],
      );
      for (final (name, at) in [('round2', 7.0), ('outro', 21.5)]) {
        final rec2 = ui.PictureRecorder();
        final c = ui.Canvas(rec2)..scale(1 / 3);
        challenge.paint(c, const ui.Size(1080, 1920), at, 0.8);
        final small = await rec2.endRecording().toImage(360, 640);
        final png = await small.toByteData(format: ui.ImageByteFormat.png);
        await File('${out.path}/still-challenge-$name.png').writeAsBytes(png!.buffer.asUint8List());
      }
      final r = await VideoExporter().run(
        scene: challenge,
        shape: VideoShape.story,
        codec: VideoCodec.h264,
        withAudio: true,
        audioPath: song,
        audioParts: [
          for (var i = 0; i < 3; i++) AudioPart(song, i * 2000, 6000),
          const AudioPart(null, 0, QuizChallengeScene.outroSec * 1000),
        ],
        fileName: 'video-challenge',
        onProgress: (_, __) {},
      );
      await File(r.path).copy('${out.path}/video-challenge.mp4');
      log.writeln('video-challenge: OK ${r.bytes} bytes, ${challenge.durationSec} s, ${sw.elapsedMilliseconds} ms');
    } catch (e) {
      log.writeln('video-challenge: FAILED $e');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
    // The workflow copies the folder off the emulator once this appears.
    await File('${out.path}/done.txt').writeAsString('done');
    await Future<void>.delayed(const Duration(seconds: 90));
  }, timeout: const Timeout(Duration(minutes: 30)));
}
