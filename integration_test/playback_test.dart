// Plays real songs on the emulator: how long each takes to start, which fail
// and why, and whether readying the next song stays calm when it can't load.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/audio/audio_handler.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/data/catalog_api.dart';
import 'package:mijwiz/data/download_store.dart';
import 'package:mijwiz/data/library_store.dart';
import 'package:mijwiz/data/models.dart';
import 'package:mijwiz/discover/clip_player.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('playback', (tester) async {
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

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      app.main();
      await wait(5000);
      final ctx = tester.element(find.byType(Scaffold).first);
      final catalog = ctx.read<CatalogStore>();
      final handler = ctx.read<MijwizAudioHandler>();
      for (var i = 0; i < 120 && !catalog.ready; i++) {
        await wait(500);
      }
      final errors = <String>[];
      handler.errors.listen(errors.add);
      // The songs that failed on Khaled's phone first, then popular ones.
      const reported = [
        ('بعيش علي الذكري', 'تامر'),
        ('اة من عيناة', 'اصالة'),
        ('كل وعد', 'وائل جسار'),
        ('نفس النهايه', 'تامر'),
        ('حته من قلبي', 'الجسمي'),
      ];
      final picked = <Song>[];
      for (final (t, singer) in reported) {
        final m = catalog.songs.where((s) => s.title.trim() == t && s.singer.contains(singer)).toList();
        if (m.isNotEmpty) picked.add(m.first);
      }
      await note('reported songs found: ${picked.map((s) => '${s.title}#${s.id}').join(', ')}');
      final songs = [...picked, ...catalog.songsFor('c:top').take(14)].take(14).toList();
      await note('songs: ${songs.length}');

      Future<int?> started(String id, {int timeoutMs = 30000}) async {
        final sw = Stopwatch()..start();
        while (sw.elapsedMilliseconds < timeoutMs) {
          final st = handler.playbackState.value;
          if (handler.currentSong?.id == id && st.playing && st.processingState == AudioProcessingState.ready) {
            return sw.elapsedMilliseconds;
          }
          if (handler.currentSong?.id != id) return null; // moved on (failed)
          await wait(100);
        }
        return null;
      }

      // 1) Tap-to-play: each song started on its own.
      final times = <int>[];
      var failed = 0;
      for (final s in songs.take(10)) {
        final before = errors.length;
        unawaited(handler.playSongs([s]));
        await wait(200);
        final ms = await started(s.id);
        if (ms == null) {
          failed++;
          await note('FAIL ${s.title} errors=${errors.skip(before).join(' | ')}');
        } else {
          times.add(ms);
          await note('ok ${s.title}: $ms ms');
        }
        await wait(2500);
      }
      times.sort();
      await note('tap: ${times.length} ok, $failed failed, median ${times.isEmpty ? '-' : times[times.length ~/ 2]} ms, worst ${times.isEmpty ? '-' : times.last} ms');

      // 2) Natural endings: the next song should follow on its own.
      unawaited(handler.playSongs(songs.skip(10).take(4).toList()));
      await wait(300);
      for (var k = 0; k < 3; k++) {
        final cur = handler.currentSong;
        if (cur == null) break;
        await started(cur.id);
        final d = handler.duration;
        if (d == null) {
          await note('no duration for ${cur.title}');
          break;
        }
        await wait(3000);
        await handler.seek(d - const Duration(seconds: 25));
        final sw = Stopwatch()..start();
        while (handler.currentSong?.id == cur.id && sw.elapsedMilliseconds < 45000) {
          await wait(200);
        }
        final nxt = handler.currentSong;
        final ms = nxt == null ? null : await started(nxt.id);
        await note('after "${cur.title}" → "${nxt?.title}" started in ${ms ?? 'FAIL'} ms (ready calls ${handler.debugReadyCalls})');
      }

      // 3) A next song that can't load: readying must not retry over and over.
      final bad = Song(id: '99999999', title: 'أغنية غير موجودة', singer: 'test');
      final good = songs.first;
      final callsBefore = handler.debugReadyCalls;
      unawaited(handler.playSongs([good, bad]));
      await started(good.id);
      await wait(3000);
      final d = handler.duration;
      if (d != null) await handler.seek(d - const Duration(seconds: 35));
      await wait(15000);
      await note('bad next song: ready attempts in 15 s = ${handler.debugReadyCalls - callsBefore}');
      // 4) A song from «استمعت مؤخراً» whose kept link no longer works.
      final real = songs[3];
      final stale = Song(
        id: real.id,
        title: real.title,
        singer: real.singer,
        singerId: real.singerId,
        audioUrl: 'https://www.albumaty.com/old/${real.id}.mp3',
      );
      final before4 = errors.length;
      unawaited(handler.playSongs([stale]));
      await wait(300);
      final ms4 = await started(real.id, timeoutMs: 40000);
      await note('old kept link: ${ms4 == null ? 'FAIL' : 'played in $ms4 ms'} errors=${errors.skip(before4).join(' | ')}');
      await handler.stop();

      // 5) «احزر الأغنية» / «اكتشف بالسحب» clips with an old kept link.
      final clip = ClipPlayer(ctx.read<CatalogApi>(), ctx.read<DownloadStore>());
      final sw5 = Stopwatch()..start();
      final ok5 = await clip.play(stale, length: const Duration(seconds: 8));
      await wait(1500);
      await note('clip with old link: ${ok5 ? 'played' : 'FAIL'} in ${sw5.elapsedMilliseconds} ms, playing=${clip.player.playing}');
      await clip.dispose();
      final s6 = Song(id: songs[6].id, title: songs[6].title, singer: songs[6].singer, audioUrl: 'https://www.albumaty.com/old/x.mp3');
      final clip2 = ClipPlayer(ctx.read<CatalogApi>(), ctx.read<DownloadStore>());
      final ok6 = await clip2.play(s6, length: const Duration(seconds: 8));
      await note('second clip with old link: ${ok6 ? 'played' : 'FAIL'}');
      await clip2.dispose();
      final w = await ctx.read<CatalogApi>().resolveWorking(Song(id: songs[7].id, title: songs[7].title, singer: songs[7].singer, audioUrl: 'https://www.albumaty.com/old/y.mp3'));
      await note('resolveWorking: ${w.audioUrl?.contains('/old/') == true ? 'still old' : 'new link'}');
      // 6) «أغانيي»: a song from a link (no site headers), and edited names.
      final lib = ctx.read<LibraryStore>();
      final mine = Song(
        id: 'u:test1',
        title: 'رابط تجربة',
        singer: 'اختبار',
        audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
      );
      lib.addMySongs([mine]);
      final before6 = errors.length;
      unawaited(handler.playSongs([lib.mySongs.first]));
      await wait(300);
      final ms6 = await started('u:test1', timeoutMs: 40000);
      await note('my link song: ${ms6 == null ? 'FAIL' : 'played in $ms6 ms'} errors=${errors.skip(before6).join(' | ')}');
      lib.editSong('u:test1', title: 'اسم جديد', singer: 'مطرب جديد');
      unawaited(handler.playSongs([lib.mySongs.first]));
      await wait(3000);
      await note('edited shows as: ${handler.mediaItem.value?.title} / ${handler.mediaItem.value?.artist}');
      final cat = songs[2];
      lib.editSong(cat.id, title: 'عنوان معدّل');
      await note('catalogue song edited: ${lib.display(cat).title} (was ${cat.title})');
      lib.resetEdits(cat.id);
      lib.removeMySong('u:test1');
      await handler.stop();
      await note('errors: ${errors.join(' | ')}');
      await note('debug:\n${handler.debugLog.join('\n')}');
    } catch (e, st) {
      await note('TEST ERROR: $e\n$st');
    }
    // ignore: avoid_print
    print(log);
    await File('${out.path}/done.txt').writeAsString('done');
    await Future<void>.delayed(const Duration(seconds: 60));
  }, timeout: const Timeout(Duration(minutes: 25)));
}
// checked before 2.7.1
