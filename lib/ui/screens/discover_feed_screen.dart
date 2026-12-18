import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/discovery.dart';
import '../../data/catalog_api.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../discover/clip_player.dart';
import '../../theme/themes.dart';
import '../song_actions.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';

/// «اكتشف بالسحب»: 20-second parts of songs you haven't heard, close to your
/// taste; swipe up for the next. Like it, add it, or play it whole.
class DiscoverFeedScreen extends StatefulWidget {
  const DiscoverFeedScreen({super.key});

  @override
  State<DiscoverFeedScreen> createState() => _DiscoverFeedScreenState();
}

class _DiscoverFeedScreenState extends State<DiscoverFeedScreen> with HidesMiniPlayer {
  late final ClipPlayer _clip;
  List<Song> _songs = const [];
  int _page = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _clip = ClipPlayer(context.read<CatalogApi>(), context.read<DownloadStore>());
    final handler = context.read<MijwizAudioHandler>();
    if (handler.playbackState.value.playing) handler.pause();
    _songs = _build();
    if (_songs.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _playPage(0));
  }

  List<Song> _build() {
    final catalog = context.read<CatalogStore>();
    final library = context.read<LibraryStore>();
    if (!catalog.ready) return const [];
    final d = Discovery(catalog, library);
    final weekly = d.weekly()?.songs ?? const <Song>[];
    final mixes = d.dailyMixes().expand((m) => m.songs).toList();
    final known = {...library.liked.map((s) => s.id), ...library.playCounts.keys};
    final seen = <String>{};
    final out = <Song>[
      for (final s in [...weekly, ...mixes..shuffle(Random())])
        if (!known.contains(s.id) && seen.add(s.id)) s
    ];
    return out.take(60).toList();
  }

  Future<void> _playPage(int i) async {
    if (!mounted) return;
    setState(() {
      _page = i;
      _failed = false;
    });
    final ok = await _clip.play(_songs[i]);
    if (!ok && mounted && _page == i) setState(() => _failed = true);
  }

  @override
  void dispose() {
    _clip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final library = context.watch<LibraryStore>();
    final catalog = context.read<CatalogStore>();
    final handler = context.read<MijwizAudioHandler>();
    if (_songs.isEmpty) {
      return const PageScaffold(
        title: 'اكتشف بالسحب',
        body: EmptyView(icon: Icons.swipe_vertical, message: 'لسا ما في أغاني كفاية. اسمع شوي وارجع'),
      );
    }
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(title: const Text('اكتشف بالسحب'), backgroundColor: Colors.transparent),
      extendBodyBehindAppBar: true,
      body: PageView.builder(
        scrollDirection: Axis.vertical,
        itemCount: _songs.length,
        onPageChanged: _playPage,
        itemBuilder: (context, i) {
          final s = _songs[i];
          final liked = library.isLiked(s.id);
          return Stack(fit: StackFit.expand, children: [
            Opacity(opacity: .35, child: Artwork(url: catalog.imageForSong(s), size: 900, radius: 0)),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [t.bg.withValues(alpha: .2), t.bg.withValues(alpha: .95)],
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 40, 24, 12),
                child: Column(children: [
                  const Spacer(),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Artwork(
                        url: catalog.imageForSong(s),
                        size: (MediaQuery.sizeOf(context).height * 0.32).clamp(150.0, 280.0),
                        radius: 18,
                        label: s.title),
                  ),
                  const SizedBox(height: 16),
                  Text(s.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(s.singer, textAlign: TextAlign.center, style: TextStyle(color: t.accent, fontSize: 16)),
                  if (_failed && _page == i)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('ما قدرنا نشغلها. اسحب للي بعدها', style: TextStyle(color: t.muted)),
                    ),
                  const Spacer(),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _Action(
                      icon: liked ? MijIcons.favorite : MijIcons.favoriteBorder,
                      label: liked ? 'بالمفضلة' : 'عجبتني',
                      color: liked ? t.accent : null,
                      onTap: () => library.toggleLike(s),
                    ),
                    _Action(icon: MijIcons.playlistAdd, label: 'لقائمة', onTap: () => showAddToPlaylist(context, s)),
                    _Action(
                      icon: Icons.play_circle_outline,
                      label: 'كاملة',
                      onTap: () async {
                        await _clip.stop();
                        await handler.playSongMix(s);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    ),
                    _Action(
                      icon: Icons.thumb_down_alt_outlined,
                      label: 'مش إلي',
                      onTap: () {
                        library.hideSong(s, forHowLong: const Duration(days: 30));
                        showMessage(context, 'ما رح نقترحها لشهر');
                      },
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Icon(Icons.keyboard_arrow_up, color: t.muted),
                  Text('اسحب للأعلى', style: TextStyle(color: t.muted, fontSize: 12)),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(30),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 30, color: color),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}
