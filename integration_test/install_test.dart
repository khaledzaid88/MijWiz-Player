// The update installer: the downloaded file reaches Android's installer
// (3.1.2 failed here with MissingPluginException from open_filex).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/update/app_channel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('install update', (tester) async {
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
      await settle(8000);
      await binding.convertFlutterSurfaceToImage();
      // Same place the updater downloads to.
      final dir = await getTemporaryDirectory();
      final apk = File('${dir.path}/MijWiz-update.apk');
      await apk.writeAsBytes(List.filled(1024, 0));
      log.writeln('dry run: ${await AppChannel.installApk(apk.path, dryRun: true)}');
      await File('${out.path}/log.txt').writeAsString(log.toString());
      // Another app (settings or the installer) opens on top, so no
      // screenshots after this; the workflow keeps the last screen.
      final r = await AppChannel.installApk(apk.path).timeout(const Duration(seconds: 20));
      log.writeln('install: $r');
      await File('${out.path}/log.txt').writeAsString(log.toString());
      await Future<void>.delayed(const Duration(seconds: 5));
    } catch (e, st) {
      log.writeln('TEST ERROR: $e\n$st');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
    await File('${out.path}/done.txt').writeAsString('done');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
