// 3.2: screenshots of the three new themes (home, a singer's songs with the
// small like heart, the theme picker), then «الذهاب للألبوم» from a song's
// options.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/theme/themes.dart';
import 'package:mijwiz/ui/screens/album_screen.dart';
import 'package:mijwiz/ui/screens/settings_screen.dart';
import 'package:mijwiz/ui/screens/singer_screen.dart';
import 'package:mijwiz/ui/widgets/song_tile.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('themes shots', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    Future<void> settle([int ms = 1500]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      n++;
      final bytes = await binding.takeScreenshot('s$n');
      await File('${out.path}/${n.toString().padLeft(2, '0')}-$name.png').writeAsBytes(bytes);
      log.writeln('shot $n $name');
    }

    NavigatorState nav() => Navigator.of(tester.element(find.byType(Scaffold).first), rootNavigator: true);

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      // Someone on the old holiday theme goes back to their earlier one.
      await prefs.setString('theme_id', 'holiday');
      await prefs.setString('theme_before_holiday', 'tarab');
      app.main();
      await settle(8000);
      await binding.convertFlutterSurfaceToImage();
      for (final later in ['لاحقاً', 'لاحقا']) {
        if (find.text(later).evaluate().isNotEmpty) {
          await tester.tap(find.text(later).first);
          await settle(1000);
        }
      }
      final themes = tester.element(find.byType(Scaffold).first).read<ThemeController>();
      log.writeln('after holiday: ${themes.theme.id} (want tarab)');
      log.writeln('themes: ${availableThemes.map((t) => t.id).join(', ')}');

      for (final id in ['calm', 'morning', 'nineties']) {
        themes.select(mijThemes.firstWhere((t) => t.id == id));
        await settle(2500);
        await shot('$id-home');
        nav().push(MaterialPageRoute<void>(
            builder: (_) => const SingerScreen(singerId: '158', initialName: 'مصطفى قمر')));
        await settle(9000);
        await shot('$id-singer');
        nav().push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
        await settle(2000);
        final look = find.text('المظهر');
        if (look.evaluate().isNotEmpty) {
          await tester.tap(look.first);
          await settle(2000);
          await shot('$id-picker');
          nav().pop();
          await settle(800);
        }
        nav().pop();
        await settle(800);
        nav().pop();
        await settle(1200);
      }

      // The heart and «الذهاب للألبوم», in the light theme.
      // (the home page's newest songs)
      themes.select(mijThemes.firstWhere((t) => t.id == 'morning'));
      await settle(2500);
      await shot('snackbar-morning');
      final tiles = find.byType(SongTile);
      for (var i = 0; i < 15 && tiles.evaluate().isEmpty; i++) {
        await tester.drag(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
            const Offset(0, -350));
        await settle(700);
      }
      if (tiles.evaluate().isNotEmpty) {
        await tester.ensureVisible(tiles.first);
        await settle(700);
      }
      log.writeln('song rows: ${tiles.evaluate().length}');
      if (tiles.evaluate().isNotEmpty) {
        final heart = find.descendant(of: tiles.first, matching: find.byTooltip('إعجاب'));
        if (heart.evaluate().isNotEmpty) {
          await tester.tap(heart.first);
          await settle(800);
          log.writeln('liked: ${find.descendant(of: tiles.first, matching: find.byTooltip('إلغاء الإعجاب')).evaluate().isNotEmpty}');
          await shot('heart-liked');
        } else {
          log.writeln('no heart on the first row');
        }
        // The «تم تحديث» note would cover the bottom of the options.
        ScaffoldMessenger.of(tester.element(tiles.first)).removeCurrentSnackBar();
        await settle(600);
        await tester.tap(find.descendant(of: tiles.first, matching: find.byTooltip('خيارات')).first);
        await settle(1500);
        await shot('song-options');
        final toAlbum = find.textContaining('الذهاب ل');
        final albumOption = toAlbum.evaluate().where((e) => !(e.widget as Text).data!.contains('حسام')).toList();
        log.writeln('go-to options: ${toAlbum.evaluate().map((e) => (e.widget as Text).data).join(' | ')}');
        if (albumOption.isNotEmpty) {
          final opt = find.byWidget(albumOption.first.widget);
          await tester.ensureVisible(opt);
          await settle(400);
          await tester.drag(opt, const Offset(0, -200));
          await settle(800);
          await shot('song-options-album');
          await tester.tap(opt);
          await settle(9000);
          await shot('album-page');
          log.writeln('album page opened: ${find.byType(AlbumScreen).evaluate().isNotEmpty}');
        }
      }
    } catch (e, st) {
      log.writeln('TEST ERROR: $e\n$st');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
    await File('${out.path}/done.txt').writeAsString('done');
    await Future<void>.delayed(const Duration(seconds: 90));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
