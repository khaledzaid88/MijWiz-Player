// Songs from the site's older section (/a/…): they play (links with spaces
// too), a singer in both sections shows as one, and its albums open.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/audio/audio_handler.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/data/catalog_api.dart';
import 'package:mijwiz/data/models.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/ui/screens/album_screen.dart';
import 'package:mijwiz/ui/screens/singer_screen.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('archive', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    final clock = Stopwatch()..start();
    Future<void> note(String l) async {
      log.writeln('[${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)}s] $l');
      await File('${out.path}/log.txt').writeAsString(log.toString());
    }

    Future<void> wait(int ms) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    var n = 0;
    var surface = false;
    Future<void> shot(String name) async {
      await wait(800);
      try {
        if (!surface) {
          await binding.convertFlutterSurfaceToImage();
          surface = true;
          await wait(300);
        }
        final bytes = await binding.takeScreenshot(name);
        n++;
        await File('${out.path}/${n.toString().padLeft(2, '0')}-$name.png').writeAsBytes(bytes);
      } catch (e) {
        await note('screenshot $name failed: $e');
      }
    }

    final errors = <String>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      app.main();
      await wait(5000);
      final ctx = tester.element(find.byType(Scaffold).first);
      final catalog = ctx.read<CatalogStore>();
      final handler = ctx.read<MijwizAudioHandler>();
      final api = ctx.read<CatalogApi>();
      for (var i = 0; i < 120 && !catalog.ready; i++) {
        await wait(500);
      }
      await note('catalogue ready after ${clock.elapsedMilliseconds} ms (app started at ~0)');
      handler.errors.listen(errors.add);
      final archiveSongs = catalog.songs.where((s) => CatalogApi.isArchiveId(s.id)).length;
      await note('catalogue: ${catalog.songs.length} songs, ${archiveSongs} from the older section; '
          'singers in several sections ${CatalogApi.singerOthers.length}');
      // Mustafa Amar: main 158, older section 683 (set here if the catalogue doesn't have it yet).
      if (CatalogApi.singerOthers['158'] == null) {
        CatalogApi.setSingerGroups({...CatalogApi.singerOthers, '158': ['1000683']});
      }

      // Playing: links with spaces, a plain one, and a newer-style one.
      const ids = [
        (3012, 'من اول يوم'), // spaces in the link
        (2968, 'علموك'),
        (3067, 'لسه حبايب'),
        (232984, 'عارف'),
      ];
      for (final (id, title) in ids) {
        final song = Song(id: '${CatalogApi.archiveOffset + id}', title: title, singer: 'مصطفى قمر', singerId: '158');
        final sw = Stopwatch()..start();
        unawaited(handler.playSongs([song]));
        int? ok;
        while (sw.elapsedMilliseconds < 30000) {
          await wait(250);
          final st = handler.playbackState.value;
          if (handler.currentSong?.id == song.id && st.playing && handler.position > const Duration(milliseconds: 600)) {
            ok = sw.elapsedMilliseconds;
            break;
          }
        }
        await note('«$title» (/a/song/$id): ${ok == null ? 'did NOT play' : 'playing after $ok ms'} '
            '— link ${handler.currentSong?.audioUrl}');
        await handler.pause();
      }
      final state = handler.playbackState.value;
      await note('state ${state.processingState}');

      // His page: both sections as one.
      final d = await api.singer('158', refresh: true);
      final years = d.albums.map((a) => a.year).join(', ');
      await note('Mustafa Amar page: ${d.songs.length} songs, ${d.albums.length} albums ($years)');
      final fromOld = d.songs.where((s) => CatalogApi.isArchiveId(s.id)).length;
      await note('  from the older section: $fromOld songs');
      unawaited(Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => const SingerScreen(singerId: '158'))));
      await wait(6000);
      await shot('singer-158');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await wait(1500);
      await shot('singer-158-scrolled');
      Navigator.of(ctx).pop();
      await wait(800);

      // An album from the older section.
      final al = await api.album('${CatalogApi.archiveOffset + 175}', refresh: true);
      await note('album وصاف: «${al.album.title}» ${al.album.year} — ${al.songs.length} songs, singer ${al.singerName}/${al.singerId}; '
          'first ${al.songs.firstOrNull?.id}');
      unawaited(Navigator.of(ctx)
          .push(MaterialPageRoute<void>(builder: (_) => AlbumScreen(albumId: '${CatalogApi.archiveOffset + 175}'))));
      await wait(5000);
      await shot('album-175');
      Navigator.of(ctx).pop();
      await wait(800);

      // The /n/ section: a song (its file is on dl.nghmaty.com) and a singer page.
      {
        final song = Song(id: '${CatalogApi.sectionOffsets['n']! + 20169}', title: 'اتعمد الصدفة', singer: 'رامي خليل');
        final sw = Stopwatch()..start();
        unawaited(handler.playSongs([song]));
        int? ok;
        while (sw.elapsedMilliseconds < 30000) {
          await wait(250);
          if (handler.currentSong?.id == song.id &&
              handler.playbackState.value.playing &&
              handler.position > const Duration(milliseconds: 600)) {
            ok = sw.elapsedMilliseconds;
            break;
          }
        }
        await note('/n/ «اتعمد الصدفة»: ${ok == null ? 'did NOT play' : 'playing after $ok ms'} — ${handler.currentSong?.audioUrl}');
        await handler.pause();
        try {
          final d = await api.singer('${CatalogApi.sectionOffsets['n']! + 6105}');
          await note('/n/ singer رامي خليل: ${d.singer.name}, ${d.songs.length} songs, ${d.albums.length} albums; '
              'first ${d.songs.take(3).map((s) => '${s.title}#${s.id}').join(', ')}');
        } catch (e) {
          await note('/n/ singer page failed: $e');
        }
      }

      // Album pages show the album's singer (not the site menu's "حزينه").
      try {
        final year = await api.albumsOfYear(2026);
        for (final a in year.take(5)) {
          final d = await api.album(a.id, refresh: true);
          await note('album 2026 «${d.album.title}» → singer «${d.singerName}» (${d.singerId})');
        }
        final old = await api.album('${CatalogApi.archiveOffset + 175}');
        await note('album 1992 «${old.album.title}» → singer «${old.singerName}» (${old.singerId})');
      } catch (e) {
        await note('album singer check failed: $e');
      }

      // Search: an older-section song by title, and how long it takes.
      final sw = Stopwatch()..start();
      final hits = catalog.search('بنت الجيران مصطفى');
      await note('search "بنت الجيران مصطفى": ${sw.elapsedMilliseconds} ms → '
          '${hits.take(5).map((s) => '${s.title}/${s.singer}#${s.id}').join(' | ')}');
      for (final q in ['وصاف', 'لسه حبايب', 'علموك مصطفى قمر', 'نجاة الصغيرة', 'كاظم الساهر']) {
        final sw3 = Stopwatch()..start();
        final h = catalog.search(q);
        await note('search "$q": ${sw3.elapsedMilliseconds} ms → '
            '${h.take(4).map((s) => '${s.title}/${s.singer}${CatalogApi.isArchiveId(s.id) ? ' [old]' : ''}').join(' | ')}');
      }
      final eras = {for (final e in ['e:golden', 'e:80s', 'e:90s', 'e:00s']) e: catalog.countFor(e)};
      await note('eras: $eras; new songs (newest first): '
          '${catalog.newestFor('r:eg', limit: 3).map((s) => '${s.title}#${s.id}').join(', ')}');
      await note('trending: ${catalog.songsFor('c:trending').take(5).map((s) => '${s.title}#${s.id}').join(', ')}');
      final sw2 = Stopwatch()..start();
      final hits2 = catalog.search('حبيبي');
      await note('search "حبيبي": ${sw2.elapsedMilliseconds} ms, ${hits2.length} results');
    } catch (e, st) {
      await note('FAILED: $e\n$st');
    } finally {
      await note('errors: ${errors.length}\n${errors.toSet().map((e) => ' - $e').join('\n')}');
      await File('${out.path}/done.txt').writeAsString('done');
      await wait(90000);
    }
  });
}
