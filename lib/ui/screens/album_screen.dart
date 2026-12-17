import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../audio/audio_handler.dart';
import '../../data/catalog_api.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';
import 'singer_screen.dart';

class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key, required this.albumId, this.initialTitle = ''});

  final String albumId;
  final String initialTitle;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late Future<AlbumDetails> _future;
  SongSort _sort = SongSort.site;

  @override
  void initState() {
    super.initState();
    _future = context.read<CatalogApi>().album(widget.albumId);
  }

  void _reload() => setState(() {
        _future = context.read<CatalogApi>().album(widget.albumId, refresh: true);
      });

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    final library = context.watch<LibraryStore>();
    final t = context.mij;
    return PageScaffold(
      actions: [
        IconButton(
          tooltip: library.isPinned('album', widget.albumId) ? 'إلغاء التثبيت' : 'تثبيت فوق',
          icon: Icon(library.isPinned('album', widget.albumId) ? Icons.push_pin : Icons.push_pin_outlined),
          onPressed: () {
            if (!library.togglePin('album', widget.albumId, widget.initialTitle.isEmpty ? 'ألبوم' : widget.initialTitle)) {
              showMessage(context, 'في ${LibraryStore.maxPins} مثبّتين. شيل واحد أول');
            }
          },
        ),
      ],
      body: FutureBuilder<AlbumDetails>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingView();
          if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _reload);
          final d = snap.data!;
          final songs = sortSongs(d.songs, _sort, library);
          final total = d.songs.fold<int>(0, (sum, s) => sum + (s.durationSec ?? 0));
          return ListView.builder(
            itemCount: songs.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(
                  children: [
                    const SizedBox(height: 8),
                    Artwork(
                        url: d.image ??
                            context.read<CatalogStore>().singerImage(singerId: d.singerId, singerName: d.singerName),
                        size: 190,
                        radius: 14,
                        label: d.album.title),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(d.album.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: d.singerId == null
                          ? null
                          : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => SingerScreen(singerId: d.singerId!, initialName: d.singerName ?? ''),
                              )),
                      child: Text(d.singerName ?? '', style: TextStyle(color: t.accent, fontSize: 15)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (d.album.year != null) d.album.year!,
                        '${d.songs.length} أغنية',
                        if (total > 0) '${(total / 60).round()} دقيقة',
                      ].join(' • '),
                      style: TextStyle(color: t.muted, fontSize: 13),
                    ),
                    PlayShuffleRow(
                      onPlay: songs.isEmpty ? null : () => handler.playSongs(songs),
                      onShuffle: songs.isEmpty ? null : () => handler.playSongs(songs, shuffle: true),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Builder(builder: (context) {
                            final dl = context.watch<DownloadStore>();
                            final missing = songs.where((s) => !dl.isDownloaded(s.id)).toList();
                            return IconButton(
                              tooltip: missing.isEmpty ? 'الألبوم منزّل' : 'تنزيل الألبوم',
                              icon: Icon(
                                missing.isEmpty ? MijIcons.downloadDone : MijIcons.downloadForOffline,
                                color: missing.isEmpty ? t.accent : null,
                              ),
                              onPressed: missing.isEmpty || songs.isEmpty
                                  ? null
                                  : () {
                                      final n = dl.enqueue(missing);
                                      if (n > 0) showMessage(context, 'جاري تنزيل $n أغنية…');
                                    },
                            );
                          }),
                          SortButton(value: _sort, onChanged: (s) => setState(() => _sort = s)),
                        ],
                      ),
                    ),
                  ],
                );
              }
              return SongTile(
                song: songs[i - 1],
                showImage: false,
                showSinger: false,
                number: i,
                onTap: () => handler.playSongs(songs, startIndex: i - 1),
              );
            },
          );
        },
      ),
    );
  }
}
