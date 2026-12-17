import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../folders.dart';
import '../song_actions.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';
import 'singer_screen.dart';

enum ListSource { liked, recent, playlist, fixed, downloads }

/// Liked songs, recently played, a playlist, or any fixed list of songs.
class SongListScreen extends StatefulWidget {
  const SongListScreen.liked({super.key})
      : source = ListSource.liked,
        title = 'الأغاني المفضلة',
        songs = null,
        playlistId = null;

  const SongListScreen.recent({super.key})
      : source = ListSource.recent,
        title = 'استمعت مؤخراً',
        songs = null,
        playlistId = null;

  const SongListScreen.downloads({super.key})
      : source = ListSource.downloads,
        title = 'التنزيلات',
        songs = null,
        playlistId = null;

  const SongListScreen.playlist({super.key, required String this.playlistId})
      : source = ListSource.playlist,
        title = '',
        songs = null;

  const SongListScreen.fixed({super.key, required this.title, required List<Song> this.songs})
      : source = ListSource.fixed,
        playlistId = null;

  final ListSource source;
  final String title;
  final List<Song>? songs;
  final String? playlistId;

  @override
  State<SongListScreen> createState() => _SongListScreenState();
}

class _SongListScreenState extends State<SongListScreen> {
  SongSort _sort = SongSort.site;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;

    List<Song> base;
    var title = widget.title;
    Playlist? playlist;
    switch (widget.source) {
      case ListSource.liked:
        base = library.liked;
        break;
      case ListSource.recent:
        base = library.recent;
        break;
      case ListSource.playlist:
        playlist = library.playlistById(widget.playlistId!);
        base = playlist?.songs ?? const [];
        title = playlist?.name ?? '';
        break;
      case ListSource.fixed:
        base = widget.songs!;
        break;
      case ListSource.downloads:
        base = context.watch<DownloadStore>().songs;
        break;
    }
    final pl = playlist;
    final songs = sortSongs(base, _sort, library);
    final canReorder = pl != null && _sort == SongSort.site;

    final dl = context.watch<DownloadStore>();
    final missing = base.where((s) => !dl.isDownloaded(s.id)).toList();
    final actions = <Widget>[
      if (widget.source != ListSource.downloads && base.isNotEmpty)
        IconButton(
          tooltip: missing.isEmpty ? 'كل الأغاني منزّلة' : 'تنزيل الكل',
          icon: Icon(missing.isEmpty ? MijIcons.downloadDone : MijIcons.downloadForOffline,
              color: missing.isEmpty ? t.accent : null),
          onPressed: missing.isEmpty
              ? null
              : () {
                  final n = dl.enqueue(missing);
                  if (n > 0) showMessage(context, 'جاري تنزيل $n أغنية…');
                },
        ),
      if (widget.source == ListSource.downloads && base.isNotEmpty)
        IconButton(
          tooltip: 'حذف كل التنزيلات',
          icon: Icon(MijIcons.deleteOutline),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('حذف كل التنزيلات؟'),
                content: Text('سيتم تحرير ${formatBytes(dl.totalBytes)} من مساحة الهاتف.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
                ],
              ),
            );
            if (ok == true) dl.removeAll();
          },
        ),
      if (pl != null)
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'rename') {
              final name = await askForName(context, title: 'إعادة تسمية', initial: pl.name);
              if (name != null) library.renamePlaylist(pl.id, name);
            } else if (v == 'exclude') {
              final now = !library.isExcluded(pl.id);
              library.setExcluded(pl.id, now);
              showMessage(context, now ? 'هالقائمة ما رح تأثر على اقتراحاتك' : 'رجعت تأثر على اقتراحاتك');
            } else if (v == 'pin') {
              if (!library.togglePin('playlist', pl.id, pl.name)) {
                showMessage(context, 'في ${LibraryStore.maxPins} مثبّتين. شيل واحد أول');
              }
            } else if (v == 'folder') {
              await pickFolderFor(context, pl.id);
            } else if (v == 'delete') {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('حذف القائمة؟'),
                  content: Text('سيتم حذف "${pl.name}" نهائياً.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
                  ],
                ),
              );
              if (ok == true) {
                library.deletePlaylist(pl.id);
                if (context.mounted) Navigator.of(context).pop();
              }
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
            PopupMenuItem(
                value: 'exclude',
                child: Text(library.isExcluded(pl.id) ? 'رجّعها لذوقي' : 'استثناء من ذوقي')),
            PopupMenuItem(
                value: 'pin', child: Text(library.isPinned('playlist', pl.id) ? 'إلغاء التثبيت' : 'تثبيت فوق')),
            const PopupMenuItem(value: 'folder', child: Text('نقل إلى مجلد')),
            const PopupMenuItem(value: 'delete', child: Text('حذف القائمة')),
          ],
        ),
      if (widget.source == ListSource.recent && base.isNotEmpty)
        IconButton(
          tooltip: 'مسح السجل',
          icon: Icon(MijIcons.deleteSweep),
          onPressed: library.clearRecent,
        ),
    ];

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Text(
              widget.source == ListSource.downloads
                  ? '${base.length} أغنية • ${formatBytes(dl.totalBytes)}${dl.busy ? ' • جاري تنزيل ${dl.pending}' : ''}'
                  : '${base.length} أغنية',
              style: TextStyle(color: t.muted)),
        ),
        PlayShuffleRow(
          onPlay: songs.isEmpty ? null : () => handler.playSongs(songs, fromPlaylist: pl?.id),
          onShuffle: songs.isEmpty ? null : () => handler.playSongs(songs, shuffle: true, fromPlaylist: pl?.id),
          trailing: SortButton(
            value: _sort,
            onChanged: (s) => setState(() => _sort = s),
            options: widget.source == ListSource.fixed
                ? SongSort.values
                : const [SongSort.site, SongSort.alphabetical, SongSort.mostPlayed, SongSort.popular],
          ),
        ),
      ],
    );

    Widget body;
    if (songs.isEmpty) {
      body = ListView(children: [
        header,
        EmptyView(
          icon: widget.source == ListSource.liked ? MijIcons.favoriteBorder : MijIcons.musicNote,
          message: widget.source == ListSource.liked
              ? 'اضغط على القلب بجانب أي أغنية لتظهر هنا'
              : widget.source == ListSource.downloads
                  ? 'نزّل أغنية أو قائمة كاملة لتسمعها دون إنترنت'
                  : 'لا توجد أغانٍ بعد',
        ),
      ]);
    } else if (canReorder) {
      body = ReorderableListView.builder(
        header: header,
        itemCount: songs.length,
        onReorder: (a, b) => library.reorderPlaylist(pl.id, a, b),
        itemBuilder: (context, i) => SongTile(
          key: ValueKey('pl-${songs[i].id}'),
          song: songs[i],
          playlistId: pl.id,
          onTap: () => handler.playSongs(songs, startIndex: i, fromPlaylist: pl.id),
        ),
      );
    } else {
      body = ListView.builder(
        itemCount: songs.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) return header;
          return SongTile(
            song: songs[i - 1],
            playlistId: pl?.id,
            onTap: () => handler.playSongs(songs, startIndex: i - 1, fromPlaylist: pl?.id),
          );
        },
      );
    }
    return PageScaffold(title: title, actions: actions, body: body);
  }
}
