// After an update, the catalogue that came with the update is used even when
// an older downloaded one is on the phone (it was ignored in 3.1).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/catalog/catalog_store.dart';
import 'package:mijwiz/data/catalog_api.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('upgrade keeps the newer catalogue', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    Future<void> note(String l) async {
      log.writeln(l);
      await File('${out.path}/log.txt').writeAsString(log.toString());
    }

    Future<void> wait(int ms) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    try {
      // An "old" downloaded catalogue, as on a phone that had 3.0 / 3.1.
      final support = await getApplicationSupportDirectory();
      final old = {
        'generated': '2026-12-25',
        'singers': [
          [158, 'مصطفي قمر', ['1'], null]
        ],
        'albums': [],
        'songs': [
          [1, 'أغنية قديمة', 158, 0, 10]
        ],
        'menuAlbums': [],
      };
      await File('${support.path}/catalog.json.gz').writeAsBytes(gzip.encode(utf8.encode(jsonEncode(old))));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      await prefs.setString('catalog_stamp', '2026-12-25T08:17:59Z');
      await prefs.remove('catalog_ota_app_build');
      await note('old downloaded catalogue in place (1 song)');

      app.main();
      await wait(5000);
      final ctx = tester.element(find.byType(Scaffold).first);
      final catalog = ctx.read<CatalogStore>();
      for (var i = 0; i < 160 && !catalog.ready; i++) {
        await wait(500);
      }
      await wait(3000);
      await note('catalogue after start: ${catalog.songs.length} songs, '
          '${catalog.songs.where((s) => CatalogApi.isArchiveId(s.id)).length} from the older section, '
          'twin of 158: ${CatalogApi.singerOthers['158']}');
      final d = await ctx.read<CatalogApi>().singer('158');
      await note('Mustafa Amar page: ${d.songs.length} songs, ${d.albums.length} albums');
      await note(catalog.songs.length > 1000 && CatalogApi.singerOthers['158'] != null ? 'RESULT: OK' : 'RESULT: STILL OLD');
    } catch (e, st) {
      await note('FAILED: $e\n$st');
    } finally {
      await File('${out.path}/done.txt').writeAsString('done');
      await wait(90000);
    }
  });
}
