// Times «إلهام» (and the made lists) on the real catalogue: nothing may
// take long enough to freeze the app.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/catalog/discovery.dart';
import 'package:mijwiz/data/catalog_api.dart';
import 'package:mijwiz/data/library_store.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('inspire timing', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    try {
      final api = CatalogApi();
      await api.init();
      final library = LibraryStore();
      await library.load();
      final catalog = CatalogStore();
      await tester.runAsync(() => catalog.load(api));
      log.writeln('songs: ${catalog.songs.length}');
      // The singers with the most songs are the hardest case.
      final bySinger = <String, int>{};
      for (final s in catalog.songs) {
        if (s.singerId != null) bySinger[s.singerId!] = (bySinger[s.singerId!] ?? 0) + 1;
      }
      final top = bySinger.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final seeds = [
        for (final e in top.take(8)) catalog.songById(catalog.songIdsOfSinger(e.key).first)!,
        ...catalog.songs.take(4),
      ];
      var worst = 0;
      for (final seed in seeds) {
        for (final mode in InspireMode.values) {
          final sw = Stopwatch()..start();
          final list = catalog.inspiredBy(seed,
              mode: mode, tag: mode == InspireMode.tag ? catalog.inspireCategories(seed).firstOrNull?.tag : null);
          final ms = sw.elapsedMilliseconds;
          if (ms > worst) worst = ms;
          final singers = list.map((s) => s.singerId ?? s.singer).toSet().length;
          log.writeln('${seed.singer} / ${mode.name}: ${list.length} songs, $singers singers, $ms ms');
        }
      }
      final sw = Stopwatch()..start();
      final d = Discovery(catalog, library);
      d.dailyMixes();
      d.weekly();
      d.daylist();
      log.writeln('made lists: ${sw.elapsedMilliseconds} ms');
      log.writeln('WORST inspire: $worst ms');
    } catch (e, st) {
      log.writeln('TEST ERROR: $e\n$st');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
    await File('${out.path}/done.txt').writeAsString('done');
    await Future<void>.delayed(const Duration(seconds: 60));
  }, timeout: const Timeout(Duration(minutes: 15)));
}
