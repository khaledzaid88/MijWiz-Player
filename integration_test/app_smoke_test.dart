// Opens the real app on an Android emulator, walks through the new screens of
// 2.6 and keeps screenshots and a log (see .github/workflows/app-test.yml).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/audio/audio_handler.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/catalog/discovery.dart';
import 'package:mijwiz/data/library_store.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/ui/screens/alarm_screen.dart';
import 'package:mijwiz/ui/screens/car_mode_screen.dart';
import 'package:mijwiz/ui/screens/car_settings_screen.dart';
import 'package:mijwiz/ui/screens/discover_feed_screen.dart';
import 'package:mijwiz/ui/screens/quiz_screen.dart';
import 'package:mijwiz/ui/screens/taste_screen.dart';
import 'package:mijwiz/ui/screens/text_playlist_screen.dart';
import 'package:mijwiz/ui/screens/years_screen.dart';
import 'package:mijwiz/studio/studio_screen.dart';
import 'package:mijwiz/studio/post_screen.dart';
import 'package:mijwiz/studio/video_carousel_screen.dart';
import 'package:mijwiz/ui/screens/my_songs_screen.dart';
import 'package:mijwiz/ui/screens/video_export_screen.dart';
import 'package:mijwiz/data/models.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app smoke', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    final clock = Stopwatch()..start();
    Future<void> note(String line) async {
      log.writeln('[${clock.elapsed.inSeconds}s] $line');
      // Written as it goes, so a slow or stuck step still leaves a log.
      await File('${out.path}/log.txt').writeAsString(log.toString());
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

    var shotsOk = true;
    var n = 0;
    Future<void> shot(String name) async {
      await settle(800);
      n++;
      if (!shotsOk) return;
      try {
        final bytes = await binding.takeScreenshot(name);
        await File('${out.path}/${n.toString().padLeft(2, '0')}-$name.png').writeAsBytes(bytes);
      } catch (e) {
        shotsOk = false;
        log.writeln('screenshot failed: $e');
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      // A little listening history so the made lists have a taste to follow.
      app.main();
      await settle(4000);
      try {
        await binding.convertFlutterSurfaceToImage();
      } catch (e) {
        log.writeln('convert surface: $e');
      }
      final ctx = tester.element(find.byType(Scaffold).first);
      final catalog = ctx.read<CatalogStore>();
      for (var i = 0; i < 120 && !catalog.ready; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await note('catalog ready: ${catalog.ready} songs: ${catalog.songs.length}');
      final library = ctx.read<LibraryStore>();
      if (catalog.ready && library.recent.isEmpty) {
        final some = [...catalog.songsInTag('s:tarab').take(6), ...catalog.songsInTag('r:lev').take(6)];
        for (final s in some) {
          library.addRecent(s);
        }
        for (final s in some.take(3)) {
          library.toggleLike(s);
        }
      }
      final d = Discovery(catalog, library);
      final mixes = d.dailyMixes();
      log.writeln('daily mixes: ${mixes.length} ${mixes.map((m) => '${m.title}(${m.songs.length})').join(', ')}');
      final w = d.weekly();
      log.writeln('weekly: ${w?.songs.length}');
      final dl = d.daylist();
      log.writeln('daylist: ${dl?.title} (${dl?.songs.length})');
      for (final q in ['طرب حزين تسعينات', 'دبكة للأعراس', 'عمرو دياب', 'خليجي رومانسي', 'كلام فاضي']) {
        final r = d.fromText(q);
        log.writeln('fromText "$q": tags=${r.tags} singers=${r.singers.length} songs=${r.list?.songs.length} title=${r.list?.title}');
      }
      final picks = d.smartPicks(library.recent, 6);
      log.writeln('smart picks: ${picks.map((s) => s.title).join(' | ')}');
      await note('discovery done');
      await settle(2000);
      // The test build is numbered 1.0, so the app offers the latest release.
      for (final later in ['لاحقاً', 'لاحقا']) {
        if (find.text(later).evaluate().isNotEmpty) {
          await tester.tap(find.text(later).first);
          await settle(1000);
        }
      }
      await shot('home');
      await note('home shot');
      await tester.dragFrom(const Offset(160, 500), const Offset(0, -420));
      await shot('home-2');
      await tester.dragFrom(const Offset(160, 500), const Offset(0, -420));
      await shot('home-3');
      await tester.dragFrom(const Offset(160, 500), const Offset(0, -1600));
      await shot('home-scrolled');

      Future<void> open(Widget page, String name, {Future<void> Function()? then}) async {
        await note('open $name');
        final nav = Navigator.of(tester.element(find.byType(Scaffold).first), rootNavigator: true);
        nav.push(MaterialPageRoute<void>(builder: (_) => page));
        await settle(2500);
        await shot(name);
        if (then != null) await then();
        nav.pop();
        await settle(800);
      }

      await open(const TextPlaylistScreen(), 'text-playlist', then: () async {
        await tester.tap(find.text('طرب حزين تسعينات'));
        await shot('text-playlist-result');
      });
      await open(const QuizScreen(), 'quiz', then: () async {
        final first = find.text('طرب أصيل');
        if (first.evaluate().isNotEmpty) {
          await tester.tap(first);
          await settle(6000);
          await shot('quiz-round');
        }
      });
      await open(const YearsScreen(), 'years', then: () async {
        await settle(5000);
        await shot('years-loaded');
        final y = find.text('2015');
        if (y.evaluate().isNotEmpty) {
          await tester.ensureVisible(y.first);
          await tester.tap(y.first);
          await settle(6000);
          await shot('years-2015');
        }
      });
      await open(const QuizScreen(), 'quiz-singer', then: () async {
        await tester.tap(find.text('مطرب معيّن'));
        await settle(1500);
        await tester.enterText(find.byType(TextField).last, 'عمرو دياب');
        await settle(1500);
        await shot('quiz-singer-search');
        final hit = find.descendant(of: find.byType(ListTile), matching: find.text('عمرو دياب'));
        if (hit.evaluate().isNotEmpty) {
          await tester.tap(hit.first);
          await settle(8000);
          await shot('quiz-singer-round');
          await note('quiz singer: ${find.textContaining('عمرو دياب').evaluate().length} labels');
        } else {
          await note('quiz singer: no result');
        }
      });
      await open(const QuizScreen(), 'quiz-year', then: () async {
        await tester.tap(find.text('سنة معيّنة'));
        await settle(4000);
        final y = find.text('2010');
        if (y.evaluate().isNotEmpty) {
          await tester.ensureVisible(y.first);
          await tester.tap(y.first);
          await settle(20000);
          await shot('quiz-year-round');
        } else {
          await note('quiz year: no 2010 chip');
        }
      });
      // The studio: its tab, the video editor's tabs, and the picture posts.
      await open(const StudioScreen(), 'studio');
      final some = catalog.songsFor('c:top').take(9).toList();
      if (some.isNotEmpty) {
        await open(VideoExportScreen(song: some.first), 'v-part', then: () async {
          await note('v-part opened');
          await settle(8000);
          await shot('v-part-wave');
          final listen = find.byTooltip('استمع إلى المقطع');
          if (listen.evaluate().isNotEmpty) {
            await tester.tap(listen.first);
            await settle(4000);
            await shot('v-part-playing');
            await tester.tap(find.byTooltip('إيقاف').first);
            await settle(600);
          }
          for (final tab in ['الشكل', 'النص', 'الخلفية', 'الصوت والملف']) {
            await note('video tab $tab');
            await tester.tap(find.text(tab).first);
            await settle(1200);
            await shot('v-$tab');
            if (tab == 'الشكل') {
              for (final look in ['كاسيت', 'بولارويد', 'عم بسمع هلأ', 'راديو قديم']) {
                final f = find.text(look);
                if (f.evaluate().isNotEmpty) {
                  await note('look $look');
                  await tester.tap(f.first);
                  await settle(1500);
                  await shot('look-$look');
                }
              }
            }
            if (tab == 'النص') {
              await tester.tap(find.text('إضافة نص'));
              await settle(1200);
              await tester.enterText(find.byType(TextField).last, 'مين بيتذكر هالأغنية؟');
              await tester.tap(find.text('بمربع ملوّن'));
              await settle(500);
              await note('text: press done');
              tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'تم')).onPressed!();
              await settle(1500);
              await shot('v-text-added');
            }
          }
        });
        await open(PostScreen.song(song: some[1]), 'post-song', then: () async {
          await settle(4000);
          await shot('post-song-loaded');
        });
        await open(PostScreen.top5(songs: some.take(5).toList(), heading: 'أكثر 5 سمعتهم هالأسبوع', sub: '17/12 – 23/12'),
            'post-top5', then: () async {
          await settle(5000);
          await shot('post-top5-loaded');
        });
        await open(VideoCarouselScreen(songs: some.take(5).toList()), 'carousel', then: () async {
          await note('carousel opened');
          await settle(20000);
          await shot('carousel-ready');
          await tester.tap(find.byIcon(Icons.content_cut).first);
          await settle(1500);
          await shot('carousel-part');
          final play = find.byTooltip('استمع إلى المقطع');
          if (play.evaluate().isNotEmpty) {
            await tester.tap(play.first);
            await settle(3500);
            await shot('carousel-part-playing');
            await tester.tap(find.byTooltip('إيقاف').first);
            await settle(600);
          }
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'تم')).onPressed!();
          await settle(1200);
          await tester.fling(find.byType(PageView).first, const Offset(-300, 0), 800);
          await settle(1500);
          await shot('carousel-2');
        });
      }

      // «أغانيي» with a link song, the edit sheet, and the video screen with an edited name.
      final lib0 = ctx.read<LibraryStore>();
      lib0.addMySongs([
        const Song(id: 'u:shot1', title: 'أغنية من رابط', singer: 'تجربة',
            audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3'),
      ]);
      await open(const MySongsScreen(), 'my-songs', then: () async {
        await tester.longPress(find.text('أغنية من رابط').first);
        await settle(1200);
        await shot('my-songs-menu');
        await tester.tap(find.text('تعديل الاسم والمطرب والصورة'));
        await settle(1500);
        await shot('edit-sheet');
        await tester.enterText(find.byType(TextField).first, 'اسمي الجديد');
        await tester.tap(find.text('حفظ'));
        await settle(1200);
        await shot('my-songs-edited');
      });
      await open(VideoExportScreen(song: lib0.mySongs.first), 'video-edited');
      await open(const MySongsScreen(), 'my-songs-add', then: () async {
        await tester.tap(find.text('إضافة'));
        await settle(1200);
        await shot('add-choices');
        await tester.tap(find.text('من رابط'));
        await settle(1500);
        await shot('link-sheet');
      });
      lib0.removeMySong('u:shot1');
      await open(const DiscoverFeedScreen(), 'feed');
      await open(const AlarmScreen(), 'alarm');
      await open(const CarSettingsScreen(), 'car-settings');
      await open(const TasteScreen(), 'taste');
      if (mixes.isNotEmpty) {
        final handler = ctx.read<MijwizAudioHandler>();
        unawaited(handler.playSongs(mixes.first.songs));
        await settle(5000);
        await note('playing: ${handler.currentSong?.title} ${handler.playbackState.value.processingState}');
        await shot('home-playing');
        // With a song on, the quiz and the swipe feed hide the mini player.
        await open(const QuizScreen(), 'quiz-while-playing');
        await shot('back-from-quiz');
      }
      await open(const CarModeScreen(), 'car-mode');
      await tester.binding.setSurfaceSize(const Size(1000, 640));
      await settle(2500);
      await shot('wide');
      await tester.binding.setSurfaceSize(null);
    } catch (e, st) {
      log.writeln('TEST ERROR: $e\n$st');
    }
    FlutterError.onError = oldOnError;
    log.writeln('errors: ${errors.length}');
    for (final e in errors.toSet()) {
      log.writeln(' - $e');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
    // The workflow copies the folder off the emulator once this appears.
    await File('${out.path}/done.txt').writeAsString('done');
    await Future<void>.delayed(const Duration(seconds: 90));
  }, timeout: const Timeout(Duration(minutes: 30)));
}
