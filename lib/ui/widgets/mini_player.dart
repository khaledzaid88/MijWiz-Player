import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../screens/player_screen.dart';
import 'artwork.dart';

/// The small player above the tab bar: a capsule with a round cover that
/// turns while music plays, previous / play / next / like, and a thin line
/// for the song's progress. Tap or swipe up for the full player.
/// Screens with their own sound («اكتشف بالسحب», «احزر الأغنية») hide the
/// mini player while they're open: each adds one while open.
final ValueNotifier<int> miniPlayerHiders = ValueNotifier(0);

/// Hides the mini player while the widget using it is on screen.
mixin HidesMiniPlayer<T extends StatefulWidget> on State<T> {
  // Changed after the frame: the mini player can't rebuild while this screen
  // is being built or taken down.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => miniPlayerHiders.value++);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => miniPlayerHiders.value--);
    super.dispose();
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    return ValueListenableBuilder<int>(
      valueListenable: miniPlayerHiders,
      builder: (context, hiders, _) => StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, snap) {
        final item = hiders > 0 ? null : snap.data;
        // Slides up when the first song starts.
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 380),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, a) => SizeTransition(
            sizeFactor: a,
            axisAlignment: -1,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(a),
              child: FadeTransition(opacity: a, child: child),
            ),
          ),
          child: item == null
              ? const SizedBox(key: ValueKey('none'), width: double.infinity)
              : _MiniBody(key: const ValueKey('mini'), item: item, handler: handler),
        );
      },
      ),
    );
  }
}

class _MiniBody extends StatelessWidget {
  const _MiniBody({super.key, required this.item, required this.handler});

  final MediaItem item;
  final MijwizAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final song = handler.currentSong;
    final radio = song?.isRadio ?? false;
    final liked = song != null && context.watch<LibraryStore>().isLiked(song.id);
    return GestureDetector(
      onTap: () => openPlayer(context),
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -200) openPlayer(context);
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 2),
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(32)),
        clipBehavior: Clip.antiAlias,
        child: StreamBuilder<PlaybackState>(
          stream: handler.playbackState,
          builder: (context, s) {
            final state = s.data;
            final playing = state?.playing ?? false;
            final loading = state?.processingState == AudioProcessingState.loading ||
                state?.processingState == AudioProcessingState.buffering;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 60,
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      _SpinningCover(url: item.artUri?.toString(), label: item.title, spinning: playing, external: radio),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                            Text(item.artist ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: t.muted, fontSize: 12)),
                          ],
                        ),
                      ),
                      // Controls run left to right, like the full player's.
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _SmallButton(
                              tooltip: radio ? 'المحطة السابقة' : 'السابقة',
                              icon: MijIcons.skipPrevious,
                              onPressed: handler.skipToPrevious,
                            ),
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: Material(
                                color: t.accent,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: playing ? handler.pause : handler.play,
                                  child: Center(
                                    child: loading && !playing
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(strokeWidth: 2.2, color: t.onAccent),
                                          )
                                        : Icon(playing ? MijIcons.pause : MijIcons.playArrow,
                                            color: t.onAccent, size: 24, semanticLabel: playing ? 'إيقاف مؤقت' : 'تشغيل'),
                                  ),
                                ),
                              ),
                            ),
                            _SmallButton(
                              tooltip: radio ? 'المحطة التالية' : 'التالية',
                              icon: MijIcons.skipNext,
                              onPressed: handler.skipToNext,
                            ),
                            if (song != null && !radio)
                              _LikeButton(liked: liked, onPressed: () => context.read<LibraryStore>().toggleLike(song))
                            else
                              const SizedBox(width: 6),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 0, 26, 6),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: radio
                        ? const SizedBox(height: 2)
                        : StreamBuilder<Duration>(
                            stream: handler.positionStream,
                            builder: (context, p) {
                              final total = item.duration?.inMilliseconds ?? 0;
                              final pos = p.data?.inMilliseconds ?? 0;
                              final v = total <= 0 ? 0.0 : (pos / total).clamp(0.0, 1.0);
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(1),
                                child: LinearProgressIndicator(
                                  value: v,
                                  minHeight: 2,
                                  backgroundColor: t.muted.withValues(alpha: 0.25),
                                  color: t.accent,
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.tooltip, required this.icon, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: 26),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
        onPressed: onPressed,
      );
}

/// The heart gives a small pop when tapped.
class _LikeButton extends StatelessWidget {
  const _LikeButton({required this.liked, required this.onPressed});

  final bool liked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return IconButton(
      tooltip: liked ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
      onPressed: onPressed,
      icon: TweenAnimationBuilder<double>(
        key: ValueKey(liked),
        tween: Tween(begin: 1.35, end: 1.0),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        builder: (_, s, child) => Transform.scale(scale: s, child: child),
        child: Icon(liked ? MijIcons.favorite : MijIcons.favoriteBorder,
            size: 23, color: liked ? t.accent : t.text),
      ),
    );
  }
}

/// A round cover that turns slowly while music plays, like a record.
class _SpinningCover extends StatefulWidget {
  const _SpinningCover({required this.url, required this.label, required this.spinning, required this.external});

  final String? url;
  final String label;
  final bool spinning;
  final bool external;

  @override
  State<_SpinningCover> createState() => _SpinningCoverState();
}

class _SpinningCoverState extends State<_SpinningCover> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _SpinningCover old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.spinning && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return RotationTransition(
      turns: _c,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t.accent, width: 2)),
        child: ClipOval(
          child: Artwork(url: widget.url, size: 42, circle: true, label: widget.label, external: widget.external),
        ),
      ),
    );
  }
}
