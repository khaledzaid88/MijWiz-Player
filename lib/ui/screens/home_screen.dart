import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../../data/catalog_api.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/mij_icons.dart';
import '../../theme/themes.dart';
import '../../update/updater.dart';
import '../widgets/artwork.dart';
import '../widgets/browse_tiles.dart';
import '../widgets/common.dart';
import '../widgets/made_lists.dart';
import '../widgets/mij_logo.dart';
import '../widgets/pinned_grid.dart';
import 'album_screen.dart';
import 'artists_screen.dart';
import 'radio_screen.dart';
import 'search_screen.dart';
import 'category_screen.dart';
import 'settings_screen.dart';
import 'singer_screen.dart';
import 'song_list_screen.dart';

class _HomeData {
  _HomeData(this.latest, this.singers, this.albums);
  final List<Song> latest;
  final List<Singer> singers;
  final List<Album> albums;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<_HomeData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_HomeData> _load({bool refresh = false}) async {
    final api = context.read<CatalogApi>();
    final latest = await api.latestSongs(refresh: refresh);
    const singers = <Singer>[];
    List<Album> albums = const [];
    try {
      albums = await api.latestAlbums(refresh: refresh);
    } catch (_) {}
    return _HomeData(latest, singers, albums);
  }

  String _greeting() {
    final now = DateTime.now();
    final h = now.hour;
    if (h < 5) return 'سهرة سعيدة';
    if (h < 12) return 'صباح الخير';
    if (h < 18) return 'مساء الخير';
    return 'سهرة سعيدة';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final library = context.watch<LibraryStore>();
    final handler = context.read<MijwizAudioHandler>();
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          unawaited(context.read<Updater>().updateTrending(context.read<CatalogStore>()));
          final f = _load(refresh: true);
          setState(() { _future = f; });
          await f.catchError((_) => _HomeData(const [], const [], const []));
        },
        child: FutureBuilder<_HomeData>(
          future: _future,
          builder: (context, snap) {
            final children = <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                child: Row(
                  children: [
                    const MijIcon(size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(_greeting(), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      tooltip: 'الإعدادات',
                      icon: Icon(MijIcons.settings),
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
                    ),
                  ],
                ),
              ),
              // Search right from the home screen.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Material(
                  color: context.mij.surface,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(body: SearchScreen(standalone: true)),
                    )),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      child: Row(children: [
                        Icon(MijIcons.search, color: context.mij.muted),
                        const SizedBox(width: 10),
                        Text('ابحث عن أغنية أو فنان', style: TextStyle(color: context.mij.muted, fontSize: 15.5)),
                      ]),
                    ),
                  ),
                ),
              ),
              const PinnedGrid(padding: EdgeInsets.fromLTRB(16, 10, 16, 0)),
            ];
            Widget? recentRow;
            if (library.recent.isNotEmpty) {
              final recent = library.recent.take(12).toList();
              recentRow = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SectionHeader('استمعت مؤخراً',
                    actionLabel: 'الكل',
                    onAction: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.recent()))),
                SizedBox(
                  height: 190,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: recent.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, i) => _SongCard(
                      song: recent[i],
                      onTap: () => handler.playSongs(recent, startIndex: i),
                    ),
                  ),
                ),
              ]);
            }
            // «لك» first: daylist, recent, mixes, weekly, new from followed.
            children.add(ForYouSection(recent: recentRow));
            children.add(const RadioRow());

            final catalog = context.watch<CatalogStore>();
            // «الرائج الآن» and «أحدث الأغاني» as two cards that open the lists.
            final trending = catalog.ready ? catalog.songsFor('c:trending') : const <Song>[];
            final latestSongs = snap.hasData ? snap.data!.latest : const <Song>[];
            children.add(Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
              child: Row(children: [
                Expanded(
                  child: _ListCard(
                    key: const ValueKey('card-trending'),
                    title: 'الرائج الآن',
                    icon: MijIcons.trendingUp,
                    color: t.palette.isNotEmpty ? t.palette[0] : t.accent,
                    subtitle: !catalog.ready
                        ? 'جاري التجهيز…'
                        : (catalog.trendingGenerated.isEmpty
                            ? 'الأكثر استماعاً من الجديد'
                            : 'محدّث ${_ago(catalog.trendingGenerated)}'),
                    songs: trending,
                    onOpen: catalog.ready ? () => openCategory(context, categoryByTag('c:trending')!) : null,
                    onPlay: trending.isEmpty ? null : () => handler.playSongs(trending.take(50).toList()),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ListCard(
                    key: const ValueKey('card-latest'),
                    title: 'أحدث الأغاني',
                    icon: MijIcons.newReleases,
                    color: t.palette.length > 1 ? t.palette[1] : t.accent,
                    subtitle: snap.connectionState != ConnectionState.done
                        ? 'جاري التحميل…'
                        : (snap.hasError ? 'اسحب لتحت للتحديث' : 'آخر ما نزل من أغاني'),
                    songs: latestSongs,
                    onOpen: latestSongs.isEmpty
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SongListScreen.fixed(title: 'أحدث الأغاني', songs: latestSongs),
                            )),
                    onPlay: latestSongs.isEmpty ? null : () => handler.playSongs(latestSongs),
                  ),
                ),
              ]),
            ));

            if (snap.connectionState != ConnectionState.done) {
              children.add(const Padding(padding: EdgeInsets.only(top: 48), child: LoadingView()));
            } else if (snap.hasError) {
              children.add(ErrorView(
                message: '${snap.error}',
                onRetry: () => setState(() { _future = _load(refresh: true); }),
              ));
            } else {
              final d = snap.data!;
              // MijWiz's own order: your artists first, then ones close to your taste.
              final singers = catalog.rankedSingers(
                  playCounts: library.playCounts, liked: library.liked, recent: library.recent);
              if (singers.isNotEmpty) {
                children.addAll([
                  SectionHeader('فنانون',
                      actionLabel: 'الكل',
                      onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const ArtistsScreen(),
                          ))),
                  SizedBox(
                    height: 132,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: singers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 14),
                      itemBuilder: (context, i) {
                        final s = singers[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(48),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => SingerScreen(singerId: s.id, initialName: s.name),
                          )),
                          child: SizedBox(
                            width: 92,
                            child: Column(
                              children: [
                                Artwork(
                                    url: s.image ?? catalog.singerImage(singerId: s.id, singerName: s.name),
                                    size: 88,
                                    circle: true,
                                    label: s.name),
                                const SizedBox(height: 6),
                                Text(s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ]);
              }
              final visibleAlbums = d.albums.where((a) => !library.isAlbumHidden(a.id)).toList();
              if (visibleAlbums.isNotEmpty) {
                final albums = visibleAlbums.take(20).toList();
                children.addAll([
                  const SectionHeader('ألبومات جديدة'),
                  SizedBox(
                    height: 168,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: albums.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (context, i) => AlbumCard(
                        album: albums[i],
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AlbumScreen(albumId: albums[i].id, initialTitle: albums[i].title),
                        )),
                      ),
                    ),
                  ),
                ]);
              }
            }

            if (catalog.ready) {
              children.addAll([
                const SectionHeader('تصفّح'),
                const BrowseTabs(),
                const SizedBox(height: 24),
              ]);
            } else {
              children.addAll([
                const SectionHeader('تصفح حسب النوع'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CategoryGrid(accent: t.accent),
                ),
                const SizedBox(height: 24),
              ]);
            }

            return ListView(children: children);
          },
        ),
      ),
    );
  }
}

class _SongCard extends StatelessWidget {
  const _SongCard({required this.song, required this.onTap});

  final Song song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 132,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Artwork(url: context.watch<CatalogStore>().imageForSong(song), size: 132, radius: 10, label: song.title),
            const SizedBox(height: 6),
            Text(song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text(song.singer,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid({super.key, required this.accent});

  final Color accent;

  static List<IconData> get _icons => [
    MijIcons.musicNote,
    MijIcons.radio,
    MijIcons.festival,
    MijIcons.landscape,
    MijIcons.micExternalOn,
    MijIcons.public,
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    const cats = CatalogApi.categories;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cats.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.6,
      ),
      itemBuilder: (context, i) => Material(
        color: t.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => CategoryScreen(category: cats[i]),
          )),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(_icons[i % _icons.length], color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(cats[i].name,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "قبل ساعتين" for an ISO time in UTC.
String _ago(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '';
  final m = DateTime.now().toUtc().difference(t.toUtc()).inMinutes;
  if (m < 60) return 'قبل شوي';
  final h = m ~/ 60;
  if (h == 1) return 'قبل ساعة';
  if (h == 2) return 'قبل ساعتين';
  if (h < 11) return 'قبل $h ساعات';
  if (h < 24) return 'قبل $h ساعة';
  final d = h ~/ 24;
  return d == 1 ? 'مبارح' : 'قبل $d أيام';
}

/// A card that opens a whole list: title, a line on how fresh it is, the
/// first covers and a play button.
class _ListCard extends StatelessWidget {
  const _ListCard({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.subtitle,
    required this.songs,
    this.onOpen,
    this.onPlay,
  });

  final String title;
  final IconData icon;
  final Color color;
  final String subtitle;
  final List<Song> songs;
  final VoidCallback? onOpen;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final catalog = context.watch<CatalogStore>();
    final covers = songs.take(3).toList();
    final dark = Color.lerp(color, Colors.black, .35)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(t.cardRadius),
        onTap: onOpen,
        child: Ink(
          height: 164,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(t.cardRadius),
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [color, dark],
            ),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12.5)),
            if (songs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('${songs.length} أغنية',
                    style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12.5)),
              ),
            const Spacer(),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              // The covers take what the play button leaves (narrow phones).
              Expanded(
                child: SizedBox(
                height: 44,
                child: Stack(clipBehavior: Clip.hardEdge, children: [
                  for (var i = covers.length - 1; i >= 0; i--)
                    PositionedDirectional(
                      start: i * 16.0,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: dark, width: 2),
                        ),
                        child: Artwork(
                          url: catalog.ready ? catalog.imageForSong(covers[i]) : covers[i].image,
                          size: 40,
                          radius: 8,
                          label: covers[i].title,
                        ),
                      ),
                    ),
                ]),
              ),
              ),
              const SizedBox(width: 6),
              if (onPlay != null)
                Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onPlay,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(MijIcons.playArrow, color: dark, size: 24),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}
