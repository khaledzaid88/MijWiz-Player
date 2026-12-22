// Screenshots of the whole settings page, top to bottom.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijwiz/main.dart' as app;
import 'package:mijwiz/ui/screens/settings_screen.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('settings shots', (tester) async {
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

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarded_v1', true);
      app.main();
      await settle(6000);
      await binding.convertFlutterSurfaceToImage();
      for (final later in ['لاحقاً', 'لاحقا']) {
        if (find.text(later).evaluate().isNotEmpty) {
          await tester.tap(find.text(later).first);
          await settle(1000);
        }
      }
      Navigator.of(tester.element(find.byType(Scaffold).first), rootNavigator: true)
          .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
      await settle(2500);
      final scroll = find
          .byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)
          .last;
      for (var i = 1; i <= 20; i++) {
        final bytes = await binding.takeScreenshot('s$i');
        await File('${out.path}/settings-${i.toString().padLeft(2, '0')}.png').writeAsBytes(bytes);
        final pos = tester.state<ScrollableState>(scroll).position;
        log.writeln('shot $i at ${pos.pixels.round()} of ${pos.maxScrollExtent.round()}');
        if (pos.pixels >= pos.maxScrollExtent) break;
        pos.jumpTo((pos.pixels + 480).clamp(0, pos.maxScrollExtent));
        await settle(900);
      }
      // Each group's page.
      var k = 20;
      for (final name in ['المظهر', 'التشغيل والصوت', 'الذوق والخصوصية', 'التنزيلات والمساحة', 'السيارة',
          'العمل بالخلفية', 'النسخة الاحتياطية', 'التحديثات', 'حول التطبيق']) {
        final f = find.text(name);
        if (f.evaluate().isEmpty) {
          log.writeln('missing $name');
          continue;
        }
        await tester.ensureVisible(f.first);
        await settle(500);
        await tester.tap(f.first);
        await settle(1800);
        k++;
        final bytes = await binding.takeScreenshot('g$k');
        await File('${out.path}/settings-$k-$name.png').writeAsBytes(bytes);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await settle(1000);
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
