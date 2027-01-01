// The home page's two cards: «الرائج الآن» and «أحدث الأغاني».
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/theme/themes.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home cards', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      errors.add(d.exceptionAsString().split('\n').first);
      old?.call(d);
    };
    Future<void> settle(int ms) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      n++;
      final bytes = await binding.takeScreenshot('s$n');
      await File('${out.path}/${n.toString().padLeft(2, '0')}-$name.png').writeAsBytes(bytes);
    }


    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      app.main();
      await settle(6000);
      await binding.convertFlutterSurfaceToImage();
      final catalog = tester.element(find.byType(Scaffold).first).read<CatalogStore>();
      for (var i = 0; i < 300 && !catalog.ready; i++) {
        await settle(500);
      }
      for (final later in ['لاحقاً', 'لاحقا']) {
        if (find.text(later).evaluate().isNotEmpty) {
          await tester.tap(find.text(later).first);
          await settle(1000);
        }
      }
      // The fresh counts arrive a little after the catalogue.
      for (var i = 0; i < 40 && catalog.trendingGenerated.isEmpty; i++) {
        await settle(500);
      }
      log.writeln('catalogue ready: ${catalog.ready}; fresh trending: ${catalog.trendingGenerated}');
      final top = catalog.songsFor('c:trending');
      log.writeln('trending: ${top.length} songs; top 5: ${top.take(5).map((s) => '${s.title} — ${s.singer} (${s.listens})').join(' | ')}');
      final card = find.byKey(const ValueKey('card-trending'));
      for (var i = 0; i < 10 && card.evaluate().isEmpty; i++) {
        await tester.drag(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
            const Offset(0, -300));
        await settle(600);
      }
      await tester.ensureVisible(card);
      await settle(3000);
      for (final id in ['mahragan', 'morning', 'nineties']) {
        tester.element(find.byType(Scaffold).first).read<ThemeController>().select(mijThemes.firstWhere((t) => t.id == id));
        await settle(2500);
        await shot('cards-$id');
      }
      Future<void> back() async {
        final b = find.byType(BackButton);
        if (b.evaluate().isNotEmpty) {
          await tester.tap(b.first);
        } else {
          await tester.pageBack();
        }
        await settle(1500);
      }

      await tester.tap(card);
      await settle(4000);
      await shot('trending-page');
      await back();
      final latest = find.byKey(const ValueKey('card-latest'));
      log.writeln('back on home: ${latest.evaluate().isNotEmpty}');
      await tester.tap(latest);
      await settle(4000);
      await shot('latest-page');
      await back();
    } catch (e, st) {
      log.writeln('TEST ERROR: $e\n$st');
    }
    log.writeln('flutter errors: ${errors.length} ${errors.toSet().join(' | ')}');
    FlutterError.onError = old;
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
    await File('${out.path}/done.txt').writeAsString('done');
    // Time for the workflow to copy the pictures before the app goes.
    await Future<void>.delayed(const Duration(seconds: 60));
  }, timeout: const Timeout(Duration(minutes: 15)));
}
