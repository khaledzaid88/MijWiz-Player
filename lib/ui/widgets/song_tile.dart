import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../audio/audio_handler.dart';
import '../../data/library_store.dart';
import '../../data/download_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../song_actions.dart';
import 'artwork.dart';

class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.showImage = true,
    this.showSinger = true,
    this.number,
    this.onLongPress,
    this.playlistId,
  });

  final Song song;
  final VoidCallback onTap;
  final bool showImage;
  final bool showSinger;
  final int? number;
  final VoidCallback? onLongPress;
  final String? playlistId;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final handler = context.read<MijwizAudioHandler>();
    // As Khaled named it (his own title, singer and picture).
    final song = context.watch<LibraryStore>().display(this.song);
    final details = <String>[
      if (showSinger && song.singer.isNotEmpty) song.singer,
      if (song.durationSec != null) formatDuration(song.durationSec),
      if (song.listens != null) '${formatCount(song.listens)} استماع',
    ];
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, snap) {
        final isCurrent = snap.data?.id == song.id;
        Widget leading;
        if (showImage) {
          leading = Artwork(url: context.watch<CatalogStore>().imageForSong(song), size: 48, label: song.title);
        } else {
          leading = SizedBox(
            width: 32,
            child: Center(
              child: isCurrent
                  ? Icon(MijIcons.graphicEq, color: t.accent)
                  : Text('${number ?? ''}', style: TextStyle(color: t.muted)),
            ),
          );
        }
        return ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
          leading: leading,
          title: Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isCurrent ? t.accent : t.text,
              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          subtitle: Builder(builder: (context) {
            final dl = context.watch<DownloadStore>();
            final saved = dl.isDownloaded(song.id);
            final queued = !saved && dl.isQueued(song.id);
            if (details.isEmpty && !saved && !queued) return const SizedBox.shrink();
            return Row(
              children: [
                if (saved) ...[
                  Icon(MijIcons.downloadDone, size: 14, color: t.accent),
                  const SizedBox(width: 4),
                ],
                if (queued) ...[
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.6, value: dl.progress[song.id]),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    details.join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.muted, fontSize: 12.5),
                  ),
                ),
              ],
            );
          }),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // A small heart: like straight from the list.
              Builder(builder: (context) {
                final liked = context.select<LibraryStore, bool>((l) => l.isLiked(song.id));
                return IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  tooltip: liked ? 'إلغاء الإعجاب' : 'إعجاب',
                  icon: Icon(liked ? MijIcons.favorite : MijIcons.favoriteBorder, color: liked ? t.accent : t.muted),
                  onPressed: () => context.read<LibraryStore>().toggleLike(this.song),
                );
              }),
              IconButton(
                icon: Icon(MijIcons.moreVert),
                tooltip: 'خيارات',
                onPressed: () => showSongActions(context, song, playlistId: playlistId),
              ),
            ],
          ),
          onTap: onTap,
          onLongPress: onLongPress ?? () => showSongActions(context, song, playlistId: playlistId),
        );
      },
    );
  }
}
