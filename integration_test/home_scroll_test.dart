// The home page scrolled down and back up: the slowest frames on the way up
// (it used to freeze just above «راديو فلسطين»).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home scroll', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    Future<void> settle(int ms) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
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
      log.writeln('catalogue ready: ${catalog.ready}');
      for (final later in ['لاحقاً', 'لاحقا']) {
        if (find.text(later).evaluate().isNotEmpty) {
          await tester.tap(find.text(later).first);
          await settle(1000);
        }
      }
      await settle(3000);
      final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

      Future<List<int>> pass(Offset step, int moves) async {
        final times = <int>[];
        for (var m = 0; m < moves; m++) {
          final g = await tester.startGesture(tester.getCenter(list));
          for (var k = 0; k < 10; k++) {
            final sw = Stopwatch()..start();
            await g.moveBy(step / 10);
            await tester.pump(const Duration(milliseconds: 16));
            times.add(sw.elapsedMilliseconds);
          }
          await g.up();
          for (var k = 0; k < 10; k++) {
            final sw = Stopwatch()..start();
            await tester.pump(const Duration(milliseconds: 16));
            times.add(sw.elapsedMilliseconds);
          }
        }
        return times;
      }

      for (var round = 1; round <= 2; round++) {
        final down = await pass(const Offset(0, -400), 12);
        final up = await pass(const Offset(0, 400), 11);
        String sum(List<int> t) {
          final s = [...t]..sort();
          return 'frames ${t.length}, slowest ${s.reversed.take(5).join('/')} ms, over 100 ms: ${t.where((x) => x > 100).length}';
        }

        log.writeln('round $round down: ${sum(down)}');
        log.writeln('round $round up:   ${sum(up)}');
      }
    } catch (e, st) {
      log.writeln('TEST ERROR: $e\n$st');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
