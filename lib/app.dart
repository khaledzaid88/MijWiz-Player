import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio/audio_handler.dart';
import 'car/car_mode.dart';
import 'catalog/catalog_store.dart';
import 'data/catalog_api.dart';
import 'data/download_store.dart';
import 'data/library_store.dart';
import 'data/models.dart';
import 'import/share_intake.dart';
import 'platform/desktop.dart';
import 'studio/studio_screen.dart';
import 'ui/screens/car_mode_screen.dart';
import 'ui/screens/import_screen.dart';
import 'ui/screens/song_list_screen.dart';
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
import 'ui/nav.dart';
import 'ui/widgets/mini_player.dart';
import 'ui/widgets/nav_bar.dart';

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
  // On the computer MijWiz opens on «استوديو».
  int _tab = isDesktop ? 3 : 0;

  // Each tab keeps its own pages (like Spotify), so the tab bar and the mini
  // player stay on every screen; only the full player covers them.
  final List<GlobalKey<NavigatorState>> _navKeys = List.generate(4, (_) => GlobalKey<NavigatorState>());

  Future<void> _pushInTab(Route<void> route) async {
    await _navKeys[_tab].currentState?.push(route);
  }

  /// «استوديو» needs the room and the sound: opening it pauses the song and
  /// hides the mini player until you leave it.
  void _setTab(int i) {
    if (i == _tab) return;
    final fromStudio = _tab == 3, toStudio = i == 3;
    setState(() => _tab = i);
    if (toStudio) {
      final h = context.read<MijwizAudioHandler>();
      if (h.playbackState.value.playing) h.pause();
      miniPlayerHiders.value++;
    }
    if (fromStudio) miniPlayerHiders.value--;
  }

  void _selectTab(int i) {
    if (i == _tab) {
      // Tapping the tab you're on goes back to its first page.
      _navKeys[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    _setTab(i);
  }

  /// Android back: a step back inside the tab, then to Home, then out.
  void _onBack() {
    final nav = _navKeys[_tab].currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
    } else if (_tab != 0) {
      _setTab(0);
    } else {
      SystemNavigator.pop();
    }
  }

  Widget _tabNavigator(int i, Widget root) => Navigator(
        key: _navKeys[i],
        observers: [HeroController()],
        onGenerateRoute: (settings) => MaterialPageRoute<void>(builder: (_) => root, settings: settings),
      );

  @override
  void initState() {
    super.initState();
    MijNav.push = _pushInTab;
    if (_tab == 3) WidgetsBinding.instance.addPostFrameCallback((_) => miniPlayerHiders.value++);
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
    _appActions = AppChannel.actions.listen(_onAction);
    AppChannel.start();
    // The car's Bluetooth connected: car mode.
    _carOpen = context.read<CarMode>().openRequests.listen((_) {
      if (mounted) openCarMode(context);
    });
  }

  StreamSubscription<Uri>? _links;
  StreamSubscription<String>? _shares;
  StreamSubscription<void>? _carOpen;
  Timer? _trendingTimer;

  /// Opened from a notification or an icon shortcut.
  Future<void> _onAction(String a) async {
    if (!mounted) return;
    final handler = context.read<MijwizAudioHandler>();
    switch (a) {
      case 'update':
        await _openUpdateFromNotification();
      case 'liked':
      case 'daylist':
        await handler.customAction('mw_open', {'what': a});
        if (mounted) openPlayer(context);
      case 'car':
        openCarMode(context);
      case 'search':
        _setTab(1);
        _navKeys[1].currentState?.popUntil((r) => r.isFirst);
      case 'fresh':
        final catalog = context.read<CatalogStore>();
        final library = context.read<LibraryStore>();
        final songs = [for (final id in library.freshFromFollowed) catalog.songById(id)].whereType<Song>().toList();
        if (songs.isEmpty) return;
        _setTab(0);
        _navKeys[0].currentState?.push(MaterialPageRoute<void>(
          builder: (_) => SongListScreen.fixed(title: 'جديد من مطربينك', songs: songs),
        ));
    }
  }

  void _openImport(String text) {
    if (!mounted) return;
    _pushInTab(MaterialPageRoute<void>(builder: (_) => ImportScreen(initialText: text)));
  }

  @override
  void dispose() {
    MijNav.push = null;
    _links?.cancel();
    _trendingTimer?.cancel();
    _shares?.cancel();
    _appActions?.cancel();
    _carOpen?.cancel();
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
    // The phone's permissions don't exist on a computer.
    if (isDesktop) {
      await prefs.setBool('onboarded_v1', true);
      return;
    }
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
    // The catalogue: every start (one small request when nothing changed),
    // and without waiting for an answer to the update dialog.
    unawaited(() async {
      await updater.updateCatalog(catalog, api);
      // «الرائج الآن»'s fresh counts (read twice a day): now, then every
      // 3 hours while MijWiz stays open.
      for (var i = 0; i < 60 && !catalog.ready; i++) {
        await Future<void>.delayed(const Duration(seconds: 5));
      }
      await updater.updateTrending(catalog);
      _trendingTimer ??= Timer.periodic(const Duration(hours: 3), (_) => updater.updateTrending(catalog));
    }());
    if (!updater.autoCheckDue) return;
    final info = await updater.check();
    if (info != null && mounted) await showUpdateDialog(context, updater, info);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: LayoutBuilder(builder: (context, c) {
        // Tablets, unfolded phones and landscape: the player sits beside the
        // pages instead of covering them.
        // In «استوديو» the work takes the whole window.
        final wide = c.maxWidth >= 840 && c.maxHeight >= 700 && _tab != 3;
        final pages = IndexedStack(
          index: _tab,
          children: [
            _tabNavigator(0, const HomeScreen()),
            _tabNavigator(1, const SearchScreen()),
            _tabNavigator(2, const LibraryScreen()),
            _tabNavigator(3, const StudioScreen()),
          ],
        );
        return Scaffold(
          body: wide
              ? Row(children: [
                  Expanded(child: pages),
                  VerticalDivider(width: 1, color: context.mij.muted.withValues(alpha: .2)),
                  SizedBox(width: (c.maxWidth * .38).clamp(340.0, 460.0), child: const PlayerScreen(embedded: true)),
                ])
              : pages,
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!wide) const MiniPlayer(),
              MijNavBar(index: _tab, onTap: _selectTab),
            ],
          ),
        );
      }),
    );
  }
}
