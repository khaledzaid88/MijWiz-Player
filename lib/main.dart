import 'package:audio_service/audio_service.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show sqfliteFfiInit, databaseFactoryFfi;

import 'account/sync_service.dart';
import 'app.dart';
import 'audio/audio_handler.dart';
import 'car/car_mode.dart';
import 'catalog/catalog_store.dart';
import 'radio/radio_store.dart';
import 'data/download_store.dart';
import 'data/catalog_api.dart';
import 'data/library_store.dart';
import 'platform/desktop.dart';
import 'theme/themes.dart';
import 'update/app_channel.dart';
import 'update/updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isDesktop) {
    // Windows: sound through media_kit, the picture cache's database via sqlite.
    JustAudioMediaKit.ensureInitialized(windows: true, linux: false);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  final api = CatalogApi();
  await api.init();
  await _prepareFallbackArt();
  final library = LibraryStore();
  await library.load();
  final themeController = ThemeController();
  await themeController.load();
  final updater = Updater();
  await updater.init();
  final catalog = CatalogStore();
  final downloads = DownloadStore(api);
  await downloads.load();
  final radio = RadioStore();
  await radio.load();

  // On Windows there's no media notification service: the handler runs alone.
  final handler = isDesktop
      ? MijwizAudioHandler(api, library)
      : await AudioService.init<MijwizAudioHandler>(
    builder: () => MijwizAudioHandler(api, library),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.khaledzaid.mijwiz.playback',
      androidNotificationChannelName: 'MijWiz',
      androidNotificationChannelDescription: 'التحكم في التشغيل',
      androidNotificationIcon: 'drawable/ic_stat_mijwiz',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      notificationColor: Color(0xFFC6F432),
      preloadArtwork: true,
    ),
  );

  // Accounts: the same liked songs, playlists and settings on every phone
  // signed in to the same Google account.
  final sync = SyncService(onRemoteApplied: (keys) async {
    const libKeys = {
      SyncService.kLiked, SyncService.kRecent, SyncService.kPlaylists, SyncService.kCounts, SyncService.kHidden,
      'autoplay_similar', 'fade_seconds', LibraryStore.kCrossfade, ...LibraryStore.personalKeys,
    };
    if (keys.any(libKeys.contains)) await library.reload();
    if (keys.contains('theme_id')) await themeController.reload();
    if (keys.contains('radio_pins')) radio.reloadPins();
    if (keys.contains(SyncService.kOverrides)) await catalog.reloadOverrides();
  });
  library.addListener(sync.localChanged);
  themeController.addListener(sync.localChanged);
  radio.addListener(sync.localChanged);
  catalog.addListener(sync.localChanged);
  // Accounts need Google sign-in, which MijWiz has on the phone only for now.
  if (!isDesktop) unawaited(sync.init());

  handler.catalog = catalog;
  catalog.suppressed = library.isSuppressed;
  handler.downloads = downloads;
  handler.radio = radio;
  // The last song and queue come back, paused, where they were.
  unawaited(handler.restoreSession());
  // The catalogue loads in the background so the app opens instantly. Then:
  // anything new from the singers you follow?
  unawaited(catalog.load(api).then((_) => _checkFollowed(catalog, library)));
  final car = CarMode();
  if (!isDesktop) unawaited(car.start());

  runApp(MultiProvider(
    providers: [
      Provider<CatalogApi>.value(value: api),
      ChangeNotifierProvider<LibraryStore>.value(value: library),
      ChangeNotifierProvider<ThemeController>.value(value: themeController),
      Provider<MijwizAudioHandler>.value(value: handler),
      ChangeNotifierProvider<Updater>.value(value: updater),
      ChangeNotifierProvider<CatalogStore>.value(value: catalog),
      ChangeNotifierProvider<DownloadStore>.value(value: downloads),
      ChangeNotifierProvider<RadioStore>.value(value: radio),
      ChangeNotifierProvider<SyncService>.value(value: sync),
      ChangeNotifierProvider<CarMode>.value(value: car),
    ],
    child: const MijwizApp(),
  ));
}

void _checkFollowed(CatalogStore catalog, LibraryStore library) {
  if (!catalog.ready || library.follows.isEmpty) return;
  int freshOf(Map<String, dynamic> f) => (f['fresh'] as List? ?? const []).length;
  final before = {for (final e in library.follows.entries) e.key: freshOf(e.value)};
  final added = library.updateFollowed(catalog.songIdsOfSinger);
  if (added <= 0) return;
  final names = [
    for (final e in library.follows.entries)
      if (freshOf(e.value) > (before[e.key] ?? 0)) e.value['n']?.toString() ?? ''
  ].where((n) => n.isNotEmpty).toList();
  final who = names.length <= 3 ? names.join('، ') : '${names.take(3).join('، ')} وغيرهم';
  AppChannel.notify(
    id: 1,
    title: 'جديد من مطربينك',
    text: added == 1 ? 'أغنية جديدة من $who' : '$added أغاني جديدة من $who',
    todo: 'fresh',
  );
}

/// Copies the MijWiz artwork to a file so the lock screen, notification and
/// Android Auto can show it for songs without a picture.
Future<void> _prepareFallbackArt() async {
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/mijwiz_art.png');
    if (!await file.exists()) {
      final data = await rootBundle.load('assets/mijwiz_art.png');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
    CatalogApi.fallbackArtUri = Uri.file(file.path);
  } catch (_) {}
}
