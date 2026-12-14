import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../audio/audio_handler.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../sleep_timer_sheet.dart';
import '../song_actions.dart';
import 'equalizer_screen.dart';
import 'poster_screen.dart';
import '../widgets/artwork.dart';
import 'singer_screen.dart';

void openPlayer(BuildContext context) {
  Navigator.of(context).push(PageRouteBuilder<void>(
    pageBuilder: (_, __, ___) => const PlayerScreen(),
    transitionsBuilder: (_, animation, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ));
}

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          builder: (context, snap) {
            final item = snap.data;
            final song = handler.currentSong;
            if (item == null) {
              return Center(child: Text('لا يوجد شيء قيد التشغيل', style: TextStyle(color: t.muted)));
            }
            final liked = song != null && context.watch<LibraryStore>().isLiked(song.id);
            return LayoutBuilder(builder: (context, c) {
              final artSize = (c.maxWidth - 48).clamp(160.0, c.maxHeight * 0.45);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'إغلاق',
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Text('يُعزف الآن',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: t.muted, fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        IconButton(
                          tooltip: 'خيارات',
                          icon: const Icon(Icons.more_vert_rounded),
                          onPressed: song == null || song.isRadio ? null : () => showSongActions(context, song),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Artwork(url: item.artUri?.toString(), size: artSize, radius: 16, label: item.title),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              GestureDetector(
                                onTap: song?.singerId == null
                                    ? null
                                    : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                          builder: (_) =>
                                              SingerScreen(singerId: song!.singerId!, initialName: song.singer),
                                        )),
                                child: Text(item.artist ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: t.muted, fontSize: 16)),
                              ),
                            ],
                          ),
                        ),
                        if (song != null && !song.isRadio)
                          IconButton(
                            tooltip: 'إعجاب',
                            iconSize: 30,
                            icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                color: liked ? t.accent : t.text),
                            onPressed: () => context.read<LibraryStore>().toggleLike(song),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (song != null && song.isRadio)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.circle, size: 10, color: Color(0xFFE5484D)),
                        const SizedBox(width: 8),
                        Text('بث مباشر', style: TextStyle(color: t.muted, fontWeight: FontWeight.w600)),
                      ]),
                    )
                  else
                    _SeekBar(handler: handler, duration: item.duration),
                  const SizedBox(height: 4),
                  _Controls(handler: handler),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => _showQueue(context, handler),
                          icon: Icon(Icons.queue_music_rounded, color: t.text),
                          label: Text('الانتظار', style: TextStyle(color: t.text)),
                        ),
                        const Spacer(),
                        const SleepTimerButton(),
                        IconButton(
                          tooltip: 'المعادل الصوتي',
                          icon: const Icon(Icons.equalizer_rounded),
                          onPressed: () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => const EqualizerScreen())),
                        ),
                        if (song != null && !song.isRadio)
                          IconButton(
                            tooltip: 'صورة للمشاركة',
                            icon: const Icon(Icons.ios_share_rounded),
                            onPressed: () => Navigator.of(context)
                                .push(MaterialPageRoute<void>(builder: (_) => PosterScreen(song: song))),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              );
            });
          },
        ),
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.handler, required this.duration});

  final MijwizAudioHandler handler;
  final Duration? duration;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    // Progress always runs left to right, even in the Arabic interface.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: StreamBuilder<Duration>(
        stream: widget.handler.positionStream,
        builder: (context, snap) {
          final total = widget.duration ?? widget.handler.duration ?? Duration.zero;
          final pos = snap.data ?? Duration.zero;
          final max = total.inMilliseconds.toDouble();
          final value = (_dragValue ?? pos.inMilliseconds.toDouble()).clamp(0.0, max <= 0 ? 1.0 : max);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                Slider(
                  min: 0,
                  max: max <= 0 ? 1.0 : max,
                  value: max <= 0 ? 0 : value,
                  onChanged: max <= 0 ? null : (v) => setState(() => _dragValue = v),
                  onChangeEnd: (v) {
                    widget.handler.seek(Duration(milliseconds: v.round()));
                    setState(() => _dragValue = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatDurationObj(Duration(milliseconds: value.round())),
                          style: TextStyle(color: t.muted, fontSize: 12)),
                      Text(formatDurationObj(total), style: TextStyle(color: t.muted, fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.handler});

  final MijwizAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: StreamBuilder<PlaybackState>(
        stream: handler.playbackState,
        builder: (context, snap) {
          final s = snap.data ?? PlaybackState();
          final playing = s.playing;
          final loading = s.processingState == AudioProcessingState.loading ||
              s.processingState == AudioProcessingState.buffering;
          final shuffle = s.shuffleMode != AudioServiceShuffleMode.none;
          final repeat = s.repeatMode;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'عشوائي',
                icon: Icon(Icons.shuffle_rounded, color: shuffle ? t.accent : t.muted),
                onPressed: handler.toggleShuffle,
              ),
              IconButton(
                tooltip: 'السابق',
                iconSize: 40,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: handler.skipToPrevious,
              ),
              SizedBox(
                width: 72,
                height: 72,
                child: Material(
                  color: t.accent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: playing ? handler.pause : handler.play,
                    child: Center(
                      child: loading && !playing
                          ? SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(strokeWidth: 3, color: t.onAccent),
                            )
                          : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              size: 42, color: t.onAccent),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'التالي',
                iconSize: 40,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: handler.skipToNext,
              ),
              IconButton(
                tooltip: 'تكرار',
                icon: Icon(
                  repeat == AudioServiceRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                  color: repeat == AudioServiceRepeatMode.none ? t.muted : t.accent,
                ),
                onPressed: handler.cycleRepeat,
              ),
            ],
          );
        },
      ),
    );
  }
}

void _showQueue(BuildContext context, MijwizAudioHandler handler) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => StreamBuilder<List<MediaItem>>(
        stream: handler.queue,
        builder: (ctx, snap) {
          final t = ctx.mij;
          final songs = handler.songs;
          final current = handler.currentIndex;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    const Text('قائمة الانتظار', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text('${songs.length} أغنية', style: TextStyle(color: t.muted)),
                  ],
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  scrollController: scroll,
                  itemCount: songs.length,
                  onReorder: handler.moveInQueue,
                  itemBuilder: (ctx, i) {
                    final s = songs[i];
                    final isCurrent = i == current;
                    final tile = ListTile(
                      leading: Artwork(url: ctx.read<CatalogStore>().imageForSong(s), size: 42, label: s.title),
                      title: Text(s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: isCurrent ? t.accent : t.text,
                              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500)),
                      subtitle: Text(s.singer, style: TextStyle(color: t.muted, fontSize: 12)),
                      trailing: isCurrent
                          ? Icon(Icons.graphic_eq_rounded, color: t.accent)
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              tooltip: 'إزالة',
                              onPressed: () => handler.removeFromQueue(i),
                            ),
                      onTap: () => handler.skipToQueueItem(i),
                    );
                    if (i != handler.autoplayFrom) return KeyedSubtree(key: ValueKey('q-$i-${s.id}'), child: tile);
                    return Column(
                      key: ValueKey('q-$i-${s.id}'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: Row(
                            children: [
                              Icon(Icons.auto_awesome_rounded, size: 18, color: t.accent),
                              const SizedBox(width: 8),
                              Text('مقترحة لك بعد انتهاء القائمة',
                                  style: TextStyle(color: t.accent, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        tile,
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
