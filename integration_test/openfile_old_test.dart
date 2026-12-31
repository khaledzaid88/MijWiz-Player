// 3.1.2's installer path on a freshly started app.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('old open_filex', (tester) async {
    final ext = await getExternalStorageDirectory();
    final out = Directory('${ext!.path}/apptest');
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final log = StringBuffer();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      app.main();
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final dir = await getTemporaryDirectory();
      final apk = File('${dir.path}/MijWiz-update.apk');
      await apk.writeAsBytes(List.filled(1024, 0));
      final r = await OpenFilex.open(apk.path, type: 'application/vnd.android.package-archive')
          .timeout(const Duration(seconds: 20));
      log.writeln('fresh start: ${r.type} ${r.message}');
    } catch (e) {
      log.writeln('fresh start ERROR: $e');
    }
    await File('${out.path}/log.txt').writeAsString(log.toString());
    // ignore: avoid_print
    print(log);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
