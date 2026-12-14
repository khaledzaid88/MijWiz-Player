import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../audio/audio_handler.dart';
import '../../data/library_store.dart';
import '../../theme/themes.dart';
import '../screens/player_screen.dart';
import 'artwork.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        if (item == null) return const SizedBox.shrink();
        final song = handler.currentSong;
        final liked = song != null && context.watch<LibraryStore>().isLiked(song.id);
        return GestureDetector(
          onTap: () => openPlayer(context),
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -200) openPlayer(context);
          },
          child: Container(
            margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
                  child: Row(
                    children: [
                      Artwork(url: item.artUri?.toString(), size: 44, radius: 6, label: item.title),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                            Text(item.artist ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: t.muted, fontSize: 12.5)),
                          ],
                        ),
                      ),
                      if (song != null && !song.isRadio)
                        IconButton(
                          tooltip: 'إعجاب',
                          icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                              color: liked ? t.accent : t.text),
                          onPressed: () => context.read<LibraryStore>().toggleLike(song),
                        ),
                      StreamBuilder<PlaybackState>(
                        stream: handler.playbackState,
                        builder: (context, s) {
                          final state = s.data;
                          final loading = state?.processingState == AudioProcessingState.loading ||
                              state?.processingState == AudioProcessingState.buffering;
                          final playing = state?.playing ?? false;
                          if (loading && !playing) {
                            return const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
                            );
                          }
                          return IconButton(
                            tooltip: playing ? 'إيقاف مؤقت' : 'تشغيل',
                            iconSize: 32,
                            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                            onPressed: playing ? handler.pause : handler.play,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: StreamBuilder<Duration>(
                    stream: handler.positionStream,
                    builder: (context, p) {
                      final total = item.duration?.inMilliseconds ?? 0;
                      final pos = p.data?.inMilliseconds ?? 0;
                      final v = total <= 0 ? 0.0 : (pos / total).clamp(0.0, 1.0);
                      return LinearProgressIndicator(
                        value: v,
                        minHeight: 2,
                        backgroundColor: Colors.transparent,
                        color: t.accent,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
