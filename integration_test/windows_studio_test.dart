// MijWiz on Windows: opens the real app, plays a song, walks the studio's
// video editor and exports real videos through ffmpeg. Screenshots, stills of
// the videos and a log go to MIJWIZ_TEST_OUT (see .github/workflows/windows.yml).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:mijwiz/audio/audio_handler.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/data/catalog_api.dart';
import 'package:mijwiz/data/library_store.dart';
import 'package:mijwiz/data/models.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/platform/desktop.dart';
import 'package:mijwiz/theme/themes.dart';
import 'package:mijwiz/ui/screens/my_songs_screen.dart';
import 'package:mijwiz/ui/screens/video_export_screen.dart';
import 'package:mijwiz/video/video_export.dart';
import 'package:mijwiz/video/video_scene.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(timeout: const Timeout(Duration(minutes: 20)), 'windows studio', (tester) async {
    final out = Directory(Platform.environment['MIJWIZ_TEST_OUT'] ?? '${Directory.systemTemp.path}\\mijwiz-wintest');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    final log = StringBuffer();
    final clock = Stopwatch()..start();
    Future<void> note(String line) async {
      log.writeln('[${clock.elapsed.inSeconds}s] $line');
      await File('${out.path}\\log.txt').writeAsString(log.toString());
    }

    final errors = <String>[];
    final oldOnError = FlutterError.onError;
    FlutterError.onError = (d) {
      errors.add(d.exceptionAsString().split('\n').first);
      log.writeln('FLUTTER ERROR: ${d.exceptionAsString()}\n${d.stack.toString().split('\n').take(8).join('\n')}');
    };

    Future<void> settle([int ms = 1500]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      await settle(800);
      n++;
      try {
        final rv = tester.binding.renderViews.first;
        final layer = rv.debugLayer! as OffsetLayer;
        final img = await layer.toImage(rv.paintBounds);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('${out.path}\\${n.toString().padLeft(2, '0')}-$name.png').writeAsBytes(png!.buffer.asUint8List());
      } catch (e) {
        log.writeln('screenshot $name failed: $e');
      }
    }

    Future<void> probe(String path, String tag) async {
      final r = await Process.run(Desktop.ffprobe,
          ['-v', 'quiet', '-print_format', 'json', '-show_format', '-show_streams', path], stdoutEncoding: utf8);
      try {
        final j = jsonDecode(r.stdout as String) as Map;
        for (final s in (j['streams'] as List)) {
          final m = s as Map;
          await note('$tag stream: ${m['codec_type']} ${m['codec_name']} ${m['profile'] ?? ''} '
              '${m['width'] ?? ''}x${m['height'] ?? ''} ${m['r_frame_rate'] ?? ''} '
              '${m['sample_rate'] ?? ''} ch=${m['channels'] ?? ''} dur=${m['duration']}');
        }
        await note('$tag format: ${(j['format'] as Map)['duration']} s, ${(j['format'] as Map)['size']} bytes');
      } catch (e) {
        await note('$tag probe failed: $e ${r.stderr}');
      }
      // Three stills to look at.
      for (final t in [0.5, 2.0, 4.0]) {
        await Process.run(Desktop.ffmpeg, [
          '-v', 'error', '-y', '-ss', '$t', '-i', path, '-frames:v', '1', '-vf', 'scale=540:-2', //
          '${out.path}\\still-$tag-${t.toStringAsFixed(1)}.png',
        ]);
      }
      // Loudness of the sound (none = -91 dB).
      final v = await Process.run(Desktop.ffmpeg, ['-i', path, '-af', 'volumedetect', '-vn', '-f', 'null', '-']);
      final mean = RegExp(r'mean_volume: (-?[\d.]+) dB').firstMatch('${v.stderr}')?.group(1);
      await note('$tag mean volume: $mean dB');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      await note('ffmpeg: ${Desktop.ffmpeg} (${Desktop.hasFfmpeg})');
      app.main();
      await settle(5000);
      final ctx = tester.element(find.byType(Scaffold).first);
      final catalog = ctx.read<CatalogStore>();
      for (var i = 0; i < 160 && !catalog.ready; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await note('catalog ready: ${catalog.ready} songs: ${catalog.songs.length}');
      for (final later in ['لاحقاً', 'لاحقا']) {
        if (find.text(later).evaluate().isNotEmpty) {
          await tester.tap(find.text(later).first);
          await settle(1000);
        }
      }
      await shot('opens-on-studio');

      // Playing a song through media_kit.
      final handler = ctx.read<MijwizAudioHandler>();
      final songs = catalog.songsFor('c:top').take(6).toList();
      final api0 = ctx.read<CatalogApi>();
      // First the sound engine alone, with the song's own link.
      try {
        final r = await api0.resolveSong(songs[3]).timeout(const Duration(seconds: 20));
        await note('raw: link ${r.audioUrl?.substring(0, 40)}…');
        final p = AudioPlayer();
        final sw = Stopwatch()..start();
        final d = await p
            .setAudioSource(AudioSource.uri(Uri.parse(r.audioUrl!), headers: CatalogApi.audioHeaders))
            .timeout(const Duration(seconds: 25));
        await note('raw: loaded in ${sw.elapsedMilliseconds} ms, duration $d');
        unawaited(p.play());
        await settle(4000);
        await note('raw: position ${p.position} state ${p.processingState} playing ${p.playing}');
        await p.dispose();
      } catch (e) {
        await note('raw: failed $e');
      }
      handler.errors.listen((e) => note('handler error: $e'));
      handler.playbackState.listen((st) => log.writeln('  state ${st.processingState} playing=${st.playing}'));
      try {
        await handler.playSongs([songs[2]]).timeout(const Duration(seconds: 30));
        await note('playSongs returned');
      } catch (e) {
        await note('playSongs: $e');
      }
      var started = -1;
      for (var i = 0; i < 60; i++) {
        await settle(500);
        if (handler.position > const Duration(seconds: 1)) {
          started = i * 500;
          break;
        }
      }
      await note('play «${songs[2].title}»: position ${handler.position} after ~$started ms '
          '(playing=${handler.playbackState.value.playing})');
      await handler.pause();

      // Home tab, then back to the studio.
      final homeIcon = find.byTooltip('الرئيسية');
      if (homeIcon.evaluate().isNotEmpty) {
        await tester.tap(homeIcon.first);
        await settle(2500);
        await shot('home');
      }

      // The video editor.
      final song = songs.first;
      unawaited(Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => VideoExportScreen(song: song))));
      await settle(2500);
      await note('editor opened');
      await settle(12000);
      await shot('editor-part');
      final listen = find.byTooltip('استمع إلى المقطع');
      if (listen.evaluate().isNotEmpty) {
        await tester.tap(listen.first);
        await settle(4000);
        await shot('editor-part-playing');
        final stop = find.byTooltip('إيقاف');
        if (stop.evaluate().isNotEmpty) await tester.tap(stop.first);
        await settle(600);
      } else {
        await note('no listen button');
      }
      for (final tab in ['الشكل', 'النص', 'الخلفية', 'الصوت والملف']) {
        final f = find.text(tab);
        if (f.evaluate().isEmpty) continue;
        await tester.tap(f.first);
        await settle(1200);
        if (tab == 'الشكل') {
          final c = find.text('كاسيت');
          if (c.evaluate().isNotEmpty) {
            await tester.tap(c.first);
            await settle(1200);
          }
        }
        if (tab == 'النص') {
          final add = find.text('إضافة نص');
          if (add.evaluate().isNotEmpty) {
            await tester.tap(add.first);
            await settle(1200);
            await tester.enterText(find.byType(TextField).last, 'مين بيتذكر هالأغنية؟');
            await settle(500);
            tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'تم')).onPressed!();
            await settle(1200);
          }
        }
        await shot('editor-$tab');
      }

      // Real exports through ffmpeg: with the song's sound, then over a background video.
      final api = ctx.read<CatalogApi>();
      final file = await VideoExporter.songFile(song, api, null);
      await note('song file: $file');
      final theme = ctx.read<ThemeController>().theme;
      Future<void> export(String tag, VideoScene scene, VideoShape shape, {String? bg}) async {
        final sw = Stopwatch()..start();
        try {
          final r = await VideoExporter().run(
            scene: scene,
            shape: shape,
            codec: VideoCodec.h264,
            withAudio: file != null,
            audioPath: file,
            fileName: 'MijWiz-wintest-$tag',
            fadeInSec: 1,
            fadeOutSec: 1.5,
            backgroundVideo: bg,
            onProgress: (_, __) {},
          );
          await note('$tag exported in ${sw.elapsed.inMilliseconds} ms → ${r.path} (${r.bytes} bytes)');
          await probe(r.path, tag);
        } catch (e, st) {
          await note('$tag export failed after ${sw.elapsed.inMilliseconds} ms: $e\n$st');
        }
      }

      await export(
        'vinyl-story',
        VideoScene(
          look: VideoLook.vinyl,
          theme: theme,
          title: song.title,
          singer: song.singer,
          startSec: 40,
          durationSec: 5,
          texts: const [VideoText(text: 'مين بيتذكر هالأغنية؟', from: 0, to: 5)],
        ),
        VideoShape.story,
      );
      final bg = Platform.environment['MIJWIZ_TEST_BG'];
      if (bg != null && File(bg).existsSync()) {
        await export(
          'nowplaying-bgvideo',
          VideoScene(
            look: VideoLook.nowPlaying,
            theme: theme,
            title: song.title,
            singer: song.singer,
            startSec: 60,
            durationSec: 5,
          ),
          VideoShape.post,
          bg: bg,
        );
      }
      final w = await VideoExporter.waveform(file ?? '', buckets: 120);
      await note('waveform: ${w?.length} buckets, max ${w?.reduce((a, b) => a > b ? a : b)}');
      await shot('after-exports');

      // «أغانيي» from the computer: tags and cover read, played, edited, made into a video.
      final testSong = Platform.environment['MIJWIZ_TEST_SONG'];
      if (testSong != null && File(testSong).existsSync()) {
        final tags = await Desktop.tagsOf(testSong);
        await note('my song tags: $tags');
        final lib = ctx.read<LibraryStore>();
        final mine = Song(
          id: 'u:wintest',
          title: (tags['title'] as String?) ?? 'أغنية',
          singer: (tags['artist'] as String?) ?? '',
          image: tags['art'] as String?,
          durationSec: ((tags['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000,
          audioUrl: Uri.file(testSong).toString(),
        );
        lib.addMySongs([mine], local: true);
        await note('my songs: ${lib.mySongs.map((x) => x.title).join(' | ')}');
        await handler.playSongs([mine]).timeout(const Duration(seconds: 20), onTimeout: () {});
        await settle(3000);
        await note('my song playing: ${handler.position} playing=${handler.playbackState.value.playing}');
        await handler.pause();
        unawaited(Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => const MySongsScreen())));
        await settle(2500);
        await shot('my-songs');
        // Edit name, singer and picture (a still of the first video as the new picture).
        final pic = '${out.path}\\still-vinyl-story-2.0.png';
        lib.editSong(mine.id, title: 'اسم معدّل', singer: 'مطرب معدّل', image: File(pic).existsSync() ? pic : null);
        await settle(1500);
        await shot('my-songs-edited');
        final shown = lib.display(mine);
        await note('edited shows as: ${shown.title} / ${shown.singer} / ${shown.image}');
        Navigator.of(ctx).pop();
        await settle(800);
        unawaited(Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => VideoExportScreen(song: mine))));
        await settle(6000);
        await shot('my-song-editor');
        Navigator.of(ctx).pop();
        await settle(800);
        final f = await VideoExporter.songFile(mine, api, null);
        await note('my song file for video: $f');
        try {
          final r = await VideoExporter().run(
            scene: VideoScene(
              look: VideoLook.vinyl,
              theme: theme,
              title: shown.title,
              singer: shown.singer,
              startSec: 3,
              durationSec: 5,
            ),
            shape: VideoShape.square,
            codec: VideoCodec.h264,
            withAudio: true,
            audioPath: f,
            fileName: 'MijWiz-wintest-mysong',
            onProgress: (_, __) {},
          );
          await probe(r.path, 'mysong');
        } catch (e) {
          await note('my song video failed: $e');
        }
      } else {
        await note('no test song');
      }
    } catch (e, st) {
      await note('FAILED: $e\n$st');
    } finally {
      FlutterError.onError = oldOnError;
      await note('errors: ${errors.length}\n${errors.toSet().map((e) => ' - $e').join('\n')}');
      await File('${out.path}\\done.txt').writeAsString('done');
    }
  });
}
