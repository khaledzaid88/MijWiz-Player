import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio/audio_handler.dart';
import 'catalog/catalog_store.dart';
import 'data/catalog_api.dart';
import 'data/download_store.dart';
import 'data/models.dart';
import 'import/share_intake.dart';
import 'ui/screens/import_screen.dart';
import 'ui/screens/player_screen.dart';
import 'theme/themes.dart';
import 'update/app_channel.dart';
import 'update/update_ui.dart';
import 'update/updater.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/library_screen.dart';
import 'ui/screens/search_screen.dart';
import 'ui/widgets/common.dart';
import 'ui/widgets/mij_logo.dart';
import 'ui/widgets/mini_player.dart';

class MijwizApp extends StatelessWidget {
  const MijwizApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeController>().theme;
    return MaterialApp(
      title: 'MijWiz',
      debugShowCheckedModeBanner: false,
      theme: buildThemeData(theme),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const AppShell(),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _firstRun();
      _announceUpdate();
      if (mounted) await _autoUpdateCheck();
    });
    context.read<MijwizAudioHandler>().errors.listen((msg) {
      if (mounted) showMessage(context, msg);
    });
    context.read<DownloadStore>().messages.listen((msg) {
      if (mounted) showMessage(context, msg);
    });
    // mijwiz://song/<id>?t=<title>&a=<singer> → play that song.
    _links = AppLinks().uriLinkStream.listen(_openLink, onError: (_) {});
    // "Share → MijWiz" from another app → import that playlist.
    _shares = ShareIntake.stream.listen(_openImport);
    ShareIntake.start();
    // Opened from an "update available" notification.
    _appActions = AppChannel.actions.listen((a) {
      if (a == 'update') _openUpdateFromNotification();
    });
    AppChannel.start();
  }

  StreamSubscription<Uri>? _links;
  StreamSubscription<String>? _shares;

  void _openImport(String text) {
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ImportScreen(initialText: text)));
  }

  @override
  void dispose() {
    _links?.cancel();
    _shares?.cancel();
    _appActions?.cancel();
    super.dispose();
  }

  Future<void> _openLink(Uri uri) async {
    if (uri.scheme != 'mijwiz' || uri.host != 'song') return;
    final id = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : uri.queryParameters['id'];
    if (id == null || int.tryParse(id) == null) return;
    final catalog = context.read<CatalogStore>();
    final handler = context.read<MijwizAudioHandler>();
    final song = catalog.songById(id) ??
        Song(id: id, title: uri.queryParameters['t'] ?? 'أغنية', singer: uri.queryParameters['a'] ?? '');
    await handler.playSongs([song]); // similar songs follow when it ends
    if (mounted) openPlayer(context);
  }

  Future<void> _firstRun() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('onboarded_v1') == true || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MijLockup(iconSize: 56),
            const SizedBox(height: 20),
            Text(
              'أهلاً بك! حتى تستمر الموسيقى عند قفل الشاشة وفي السيارة، سنطلب إذنين: '
              'إظهار إشعار التشغيل، والعمل دون قيود البطارية.',
              textAlign: TextAlign.center,
              style: TextStyle(color: ctx.mij.muted, height: 1.6),
            ),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('متابعة')),
        ],
      ),
    );
    try {
      await Permission.notification.request();
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
    await prefs.setBool('onboarded_v1', true);
  }

  StreamSubscription<String>? _appActions;

  Future<void> _openUpdateFromNotification() async {
    final updater = context.read<Updater>();
    final info = await updater.check();
    if (!mounted) return;
    if (info != null) {
      await showUpdateDialog(context, updater, info);
    } else if (updater.error != null) {
      showMessage(context, updater.error!);
    } else {
      showMessage(context, 'لديك أحدث إصدار');
    }
  }

  /// "MijWiz has been updated" once, right after an update.
  void _announceUpdate() {
    final updater = context.read<Updater>();
    if (updater.updatedFrom == null || !mounted) return;
    updater.updatedFrom = null;
    final v = updater.currentShortVersion;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(v != null ? 'تم تحديث MijWiz إلى الإصدار $v' : 'تم تحديث MijWiz'),
      action: SnackBarAction(label: 'ما الجديد؟', onPressed: () => Updater.openWhatsNew(v)),
    ));
  }

  Future<void> _autoUpdateCheck() async {
    final updater = context.read<Updater>();
    final catalog = context.read<CatalogStore>();
    final api = context.read<CatalogApi>();
    if (!updater.autoCheckDue) return;
    final info = await updater.check();
    if (info != null && mounted) await showUpdateDialog(context, updater, info);
    await updater.updateCatalog(catalog, api);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [HomeScreen(), SearchScreen(), LibraryScreen()],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
              NavigationDestination(
                  icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore_rounded), label: 'اكتشف'),
              NavigationDestination(
                  icon: Icon(Icons.library_music_outlined),
                  selectedIcon: Icon(Icons.library_music_rounded),
                  label: 'مكتبتك'),
            ],
          ),
        ],
      ),
    );
  }
}
