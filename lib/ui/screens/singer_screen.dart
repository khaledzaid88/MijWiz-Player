import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../data/catalog_api.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../tag_editor.dart';
import '../widgets/browse_tiles.dart';
import 'album_screen.dart';

enum SongSort { site, popular, alphabetical, mostPlayed }

List<Song> sortSongs(List<Song> songs, SongSort sort, LibraryStore library) {
  final list = List.of(songs);
  switch (sort) {
    case SongSort.site:
      break;
    case SongSort.popular:
      list.sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0));
      break;
    case SongSort.alphabetical:
      list.sort((a, b) => a.title.compareTo(b.title));
      break;
    case SongSort.mostPlayed:
      list.sort((a, b) => library.playCount(b.id).compareTo(library.playCount(a.id)));
      break;
  }
  return list;
}

String sortLabel(SongSort s) => switch (s) {
      SongSort.site => 'الأحدث',
      SongSort.popular => 'الأكثر استماعاً',
      SongSort.alphabetical => 'أبجدي',
      SongSort.mostPlayed => 'الأكثر تشغيلاً لديك',
    };

class SortButton extends StatelessWidget {
  const SortButton({super.key, required this.value, required this.onChanged, this.options = SongSort.values});

  final SongSort value;
  final ValueChanged<SongSort> onChanged;
  final List<SongSort> options;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return PopupMenuButton<SongSort>(
      tooltip: 'ترتيب',
      initialValue: value,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final o in options) PopupMenuItem(value: o, child: Text(sortLabel(o))),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(MijIcons.sort, size: 20, color: t.muted),
            const SizedBox(width: 4),
            Text(sortLabel(value), style: TextStyle(color: t.muted, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

class SingerScreen extends StatefulWidget {
  const SingerScreen({super.key, required this.singerId, this.initialName = ''});

  final String singerId;
  final String initialName;

  @override
  State<SingerScreen> createState() => _SingerScreenState();
}

class _SingerScreenState extends State<SingerScreen> {
  late Future<SingerDetails> _future;
  SongSort _sort = SongSort.site;

  @override
  void initState() {
    super.initState();
    _future = context.read<CatalogApi>().singer(widget.singerId);
  }

  void _reload() => setState(() {
        _future = context.read<CatalogApi>().singer(widget.singerId, refresh: true);
      });

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    final library = context.watch<LibraryStore>();
    final t = context.mij;
    return PageScaffold(
      title: widget.initialName,
      body: FutureBuilder<SingerDetails>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingView();
          if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _reload);
          final d = snap.data!;
          final songs = sortSongs(d.songs, _sort, library);
          final albums = d.albums.where((a) => !library.isAlbumHidden(a.id)).toList();
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.builder(
              itemCount: songs.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Column(
                    children: [
                      const SizedBox(height: 8),
                      Artwork(
                          url: d.singer.image ?? context.read<CatalogStore>().singerImage(singerId: widget.singerId),
                          size: 150,
                          circle: true,
                          label: d.singer.name),
                      const SizedBox(height: 14),
                      Text(d.singer.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                        '${d.songs.length} أغنية${albums.isEmpty ? '' : ' • ${albums.length} ألبوم'}',
                        style: TextStyle(color: t.muted),
                      ),
                      _SingerTags(singerId: widget.singerId, name: d.singer.name),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Builder(builder: (context) {
                            final following = library.isFollowing(widget.singerId);
                            return following
                                ? FilledButton.tonalIcon(
                                    onPressed: () => library.toggleFollow(key: widget.singerId, name: d.singer.name),
                                    icon: const Icon(Icons.check, size: 18),
                                    label: const Text('متابَع'),
                                  )
                                : OutlinedButton.icon(
                                    onPressed: () {
                                      library.toggleFollow(
                                        key: widget.singerId,
                                        name: d.singer.name,
                                        singerId: widget.singerId,
                                        image: d.singer.image,
                                        knownSongIds: [
                                          ...context.read<CatalogStore>().songIdsOfSinger(widget.singerId),
                                          ...d.songs.map((s) => s.id),
                                        ],
                                      );
                                      showMessage(context, 'رح نخبرك لما ينزل إله إشي جديد');
                                    },
                                    icon: const Icon(Icons.notifications_none, size: 18),
                                    label: const Text('متابعة'),
                                  );
                          }),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: library.isPinned('singer', widget.singerId) ? 'إلغاء التثبيت' : 'تثبيت فوق',
                            icon: Icon(library.isPinned('singer', widget.singerId) ? Icons.push_pin : Icons.push_pin_outlined),
                            onPressed: () {
                              if (!library.togglePin('singer', widget.singerId, d.singer.name, image: d.singer.image)) {
                                showMessage(context, 'في ${LibraryStore.maxPins} مثبّتين. شيل واحد أول');
                              }
                            },
                          ),
                        ]),
                      ),
                      PlayShuffleRow(
                        onPlay: songs.isEmpty ? null : () => handler.playSongs(songs),
                        onShuffle: songs.isEmpty ? null : () => handler.playSongs(songs, shuffle: true),
                        trailing: SortButton(
                          value: _sort,
                          onChanged: (s) => setState(() => _sort = s),
                        ),
                      ),
                      if (albums.isNotEmpty) ...[
                        const SectionHeader('الألبومات'),
                        SizedBox(
                          height: 168,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: albums.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 12),
                            itemBuilder: (context, j) {
                              final a = albums[j];
                              return AlbumCard(
                                album: a,
                                fallbackImage: d.singer.image,
                                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => AlbumScreen(albumId: a.id, initialTitle: a.title),
                                )),
                              );
                            },
                          ),
                        ),
                      ],
                      const SectionHeader('الأغاني'),
                    ],
                  );
                }
                final song = songs[i - 1];
                return SongTile(
                  song: song,
                  showImage: false,
                  showSinger: false,
                  number: i,
                  onTap: () => handler.playSongs(songs, startIndex: i - 1),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, required this.onTap, this.fallbackImage});

  final Album album;
  final VoidCallback onTap;
  final String? fallbackImage;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return InkWell(
      onTap: onTap,
      onLongPress: () => confirmHideAlbum(context, album),
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 120,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Artwork(
                url: album.image ??
                    fallbackImage ??
                    context.watch<CatalogStore>().singerImage(singerName: album.singerName),
                size: 120,
                radius: 10,
                label: album.title),
            const SizedBox(height: 6),
            Text(album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            if (album.singerName != null || album.year != null)
              Text([if (album.singerName != null) album.singerName!, if (album.year != null) album.year!].join(' • '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// Region, style and era chips under the singer's name, with an edit button.
class _SingerTags extends StatelessWidget {
  const _SingerTags({required this.singerId, required this.name});

  final String singerId;
  final String name;

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogStore>();
    if (!catalog.ready) return const SizedBox.shrink();
    final t = context.mij;
    final cats = catalog.singerTags(singerId).map(categoryByTag).whereType<TagCategory>().toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final c in cats)
            ActionChip(
              label: Text(c.nameAr, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
              backgroundColor: c.color,
              side: BorderSide.none,
              onPressed: () => openCategory(context, c),
            ),
          ActionChip(
            avatar: Icon(MijIcons.edit, size: 16, color: t.accent),
            label: Text(cats.isEmpty ? 'صنّف الفنان' : 'تعديل', style: TextStyle(color: t.accent, fontSize: 12.5)),
            backgroundColor: t.surface,
            side: BorderSide.none,
            onPressed: () => showSingerProfileEditor(context, singerId, name),
          ),
        ],
      ),
    );
  }
}

/// Long-press on an album: hide it everywhere (it can be restored in Settings).
Future<void> confirmHideAlbum(BuildContext context, Album album) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(album.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('يمكنك إظهاره مجدداً من الإعدادات', style: TextStyle(color: ctx.mij.muted, fontSize: 12.5)),
          ),
          ListTile(
            leading: Icon(MijIcons.visibilityOff),
            title: const Text('إخفاء هذا الألبوم من كل مكان'),
            onTap: () => Navigator.of(ctx).pop(true),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  context.read<LibraryStore>().hideAlbum(album);
  showMessage(context, 'تم إخفاء "${album.title}"');
}
