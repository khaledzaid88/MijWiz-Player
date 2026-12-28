import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../audio/audio_handler.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../sleep_timer_sheet.dart';
import '../inspire_sheet.dart';
import '../selection.dart';
import '../song_actions.dart';
import 'equalizer_screen.dart';
import 'poster_screen.dart';
import '../nav.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import 'singer_screen.dart';
import '../../platform/desktop.dart';

/// Opens the full player over everything (the tab bar too).
void openPlayer(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: false,
    pageBuilder: (_, __, ___) => const PlayerScreen(),
    transitionsBuilder: (_, animation, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ));
}

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key, this.embedded = false});

  /// Shown beside the pages on wide screens: nothing to close.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;
    final page = Scaffold(
      backgroundColor: t.bg,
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
                        if (embedded)
                          const SizedBox(width: 48)
                        else
                          IconButton(
                            tooltip: 'إغلاق',
                            icon: Icon(MijIcons.keyboardArrowDown, size: 32),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        Expanded(
                          child: Text('يُعزف الآن',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: t.muted, fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        IconButton(
                          tooltip: 'خيارات',
                          icon: Icon(MijIcons.moreVert),
                          onPressed: song == null || song.isRadio ? null : () => showSongActions(context, song, fromPlayer: !embedded),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  _ArtPager(handler: handler, size: artSize),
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
                                    : () {
                                        // Close the player and open the singer in the current tab.
                                        if (!embedded) Navigator.of(context).pop();
                                        MijNav.open(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  SingerScreen(singerId: song!.singerId!, initialName: song.singer),
                                            ));
                                      },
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
                            icon: Icon(liked ? MijIcons.favorite : MijIcons.favoriteBorder,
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
                        Icon(MijIcons.circle, size: 10, color: Color(0xFFE5484D)),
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
                          icon: Icon(MijIcons.queueMusic, color: t.text),
                          label: Text('الانتظار', style: TextStyle(color: t.text)),
                        ),
                        if (song != null && !song.isRadio)
                          TextButton.icon(
                            onPressed: () => showInspireSheet(context, handler, song),
                            icon: Icon(MijIcons.autoAwesome, color: t.accent),
                            label: Text('إلهام', style: TextStyle(color: t.text)),
                          ),
                        const Spacer(),
                        const SleepTimerButton(),
                        if (!isDesktop) IconButton(
                          tooltip: 'المعادل الصوتي',
                          icon: Icon(MijIcons.equalizer),
                          onPressed: () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => const EqualizerScreen())),
                        ),
                        if (song != null && !song.isRadio)
                          IconButton(
                            tooltip: 'صورة للمشاركة',
                            icon: Icon(MijIcons.iosShare),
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
    return embedded ? page : _DragToClose(child: page);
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
                tooltip: !shuffle
                    ? 'عشوائي'
                    : handler.smartShuffle
                        ? 'عشوائي ذكي: بيضيف أغاني بتشبه قائمتك'
                        : 'عشوائي (اضغط كمان للذكي)',
                icon: Badge(
                  isLabelVisible: shuffle && handler.smartShuffle,
                  backgroundColor: t.accent,
                  smallSize: 7,
                  label: const Icon(Icons.auto_awesome, size: 9, color: Colors.black),
                  child: Icon(shuffle && handler.smartShuffle ? Icons.shuffle_on_rounded : MijIcons.shuffle,
                      color: shuffle ? t.accent : t.muted),
                ),
                onPressed: () {
                  handler.toggleShuffle();
                  final msg = handler.playbackState.value.shuffleMode == AudioServiceShuffleMode.none
                      ? 'العشوائي متوقف'
                      : handler.smartShuffle
                          ? 'عشوائي ذكي: كل 3 أغاني بنضيف وحدة بتشبه ذوقك'
                          : 'عشوائي';
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
                },
              ),
              IconButton(
                tooltip: 'السابق',
                iconSize: 40,
                icon: Icon(MijIcons.skipPrevious),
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
                          : Icon(playing ? MijIcons.pause : MijIcons.playArrow,
                              size: 42, color: t.onAccent),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'التالي',
                iconSize: 40,
                icon: Icon(MijIcons.skipNext),
                onPressed: handler.skipToNext,
              ),
              IconButton(
                tooltip: 'تكرار',
                icon: Icon(
                  repeat == AudioServiceRepeatMode.one ? MijIcons.repeatOne : MijIcons.repeat,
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
      builder: (ctx, scroll) {
        var selecting = false;
        final sel = <int>{};
        return StatefulBuilder(builder: (ctx, setSheet) => StreamBuilder<List<MediaItem>>(
        stream: handler.queue,
        builder: (ctx, snap) {
          final t = ctx.mij;
          final songs = handler.songs;
          final current = handler.currentIndex;
          sel.removeWhere((i) => i >= songs.length);
          void endSelect() => setSheet(() {
                selecting = false;
                sel.clear();
              });
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    const Text('قائمة الانتظار', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text(selecting ? 'محدد ${sel.length}' : '${songs.length} أغنية', style: TextStyle(color: t.muted)),
                    IconButton(
                      tooltip: 'خلط من جديد',
                      icon: Icon(Icons.shuffle_on_outlined, color: t.accent),
                      onPressed: current < songs.length - 1
                          ? () {
                              handler.reshuffle();
                              showMessage(ctx, 'انخلطت الأغاني الجاية من جديد');
                            }
                          : null,
                    ),
                    IconButton(
                      tooltip: selecting ? 'إلغاء التحديد' : 'تحديد أكثر من أغنية',
                      icon: Icon(selecting ? Icons.close : Icons.checklist),
                      onPressed: () => selecting ? endSelect() : setSheet(() => selecting = true),
                    ),
                  ],
                ),
              ),
              if (selecting)
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: songs.length,
                    itemBuilder: (ctx, i) => CheckboxListTile(
                      value: sel.contains(i),
                      onChanged: i == current
                          ? null
                          : (v) => setSheet(() => v == true ? sel.add(i) : sel.remove(i)),
                      title: Text(songs[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: i == current ? t.accent : t.text)),
                      subtitle: Text(songs[i].singer, style: TextStyle(color: t.muted, fontSize: 12)),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ),
                ),
              if (selecting)
                SelectionBar(
                  selected: [for (final i in sel.toList()..sort()) songs[i]],
                  onDone: endSelect,
                  showPlayNext: false,
                  removeLabel: 'إزالة',
                  onRemove: () {
                    handler.removeManyFromQueue(Set.of(sel));
                    endSelect();
                  },
                ),
              if (!selecting)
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
                      subtitle: Row(children: [
                        if (handler.isSmartPick(s)) ...[
                          Icon(Icons.auto_awesome, size: 12, color: t.accent),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(s.singer,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: t.muted, fontSize: 12)),
                        ),
                      ]),
                      trailing: isCurrent
                          ? Icon(MijIcons.graphicEq, color: t.accent)
                          : IconButton(
                              icon: Icon(MijIcons.close),
                              tooltip: 'إزالة',
                              onPressed: () => handler.removeFromQueue(i),
                            ),
                      onTap: () => handler.skipToQueueItem(i),
                    );
                    final inspired = i == handler.inspiredFrom && handler.inspiredBy != null;
                    if (i != handler.autoplayFrom && !inspired) {
                      return KeyedSubtree(key: ValueKey('q-$i-${s.id}'), child: tile);
                    }
                    return Column(
                      key: ValueKey('q-$i-${s.id}'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: Row(
                            children: [
                              Icon(MijIcons.autoAwesome, size: 18, color: t.accent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                    inspired
                                        ? 'مستوحاة من «${handler.inspiredBy!.title}»'
                                        : 'مقترحة لك بعد انتهاء القائمة',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: t.accent, fontWeight: FontWeight.w700)),
                              ),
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
      ));
      },
    ),
  );
}


/// Drag the full player down to close it: it follows the finger and shrinks
/// a little; let go past a third of the screen (or flick) and it closes,
/// otherwise it springs back.
class _DragToClose extends StatefulWidget {
  const _DragToClose({required this.child});

  final Widget child;

  @override
  State<_DragToClose> createState() => _DragToCloseState();
}

class _DragToCloseState extends State<_DragToClose> with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
    ..addListener(() => setState(() => _dy = _from * (1 - Curves.easeOutBack.transform(_back.value))));
  double _dy = 0;
  double _from = 0;
  bool _closing = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _end(DragEndDetails d, double h) {
    final v = d.primaryVelocity ?? 0;
    if (_dy > h / 3 || v > 900) {
      _closing = true;
      Navigator.of(context).pop();
      return;
    }
    _from = _dy;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final p = (_dy / h).clamp(0.0, 1.0);
    return GestureDetector(
      onVerticalDragStart: (_) => _back.stop(),
      onVerticalDragUpdate: (d) {
        if (_closing) return;
        setState(() => _dy = math.max(0, _dy + d.delta.dy));
      },
      onVerticalDragEnd: (d) => _end(d, h),
      child: Transform.translate(
        offset: Offset(0, _dy),
        child: Transform.scale(
          scale: 1 - p * 0.12,
          alignment: Alignment.topCenter,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_dy > 0 ? 24 : 0),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// The cover, swipeable: left for the next song, right for the previous one
/// (the same direction as the controls). The neighbouring cover slides in
/// with the finger; on the radio it moves between stations.
class _ArtPager extends StatefulWidget {
  const _ArtPager({required this.handler, required this.size});

  final MijwizAudioHandler handler;
  final double size;

  @override
  State<_ArtPager> createState() => _ArtPagerState();
}

class _ArtPagerState extends State<_ArtPager> {
  late final PageController _pc = PageController(initialPage: math.max(0, widget.handler.currentIndex));
  StreamSubscription<MediaItem?>? _sub;
  bool _auto = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.handler.mediaItem.listen((_) => _follow());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _pc.dispose();
    super.dispose();
  }

  /// The song changed elsewhere (a button, the car, the end of a song).
  void _follow() {
    final i = widget.handler.currentIndex;
    if (i < 0 || !_pc.hasClients) return;
    final shown = _pc.page?.round();
    if (shown == i) return;
    _auto = true;
    final far = shown == null || (shown - i).abs() > 1;
    final f = far ? Future<void>.sync(() => _pc.jumpToPage(i)) : _pc.animateToPage(i, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    f.whenComplete(() => _auto = false);
  }

  /// The finger let go: play the cover that settled in the middle.
  bool _onScroll(ScrollNotification n) {
    if (n is ScrollEndNotification && !_auto && _pc.hasClients) {
      final i = _pc.page?.round() ?? 0;
      if (i != widget.handler.currentIndex && i >= 0 && i < widget.handler.songs.length) {
        widget.handler.skipToQueueItem(i);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.size,
      child: StreamBuilder<List<MediaItem>>(
        stream: widget.handler.queue,
        builder: (context, snap) {
          final q = snap.data ?? const <MediaItem>[];
          final songs = widget.handler.songs;
          return NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            // Left to right, like the playback controls: swipe left = next.
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: PageView.builder(
                controller: _pc,
                itemCount: math.max(1, q.length),
                itemBuilder: (context, i) {
                  final item = i < q.length ? q[i] : null;
                  final radio = i < songs.length && songs[i].isRadio;
                  return Center(
                    child: Artwork(
                      url: item?.artUri?.toString(),
                      size: widget.size,
                      radius: 16,
                      label: item?.title,
                      external: radio,
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
