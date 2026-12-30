import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../car/car_mode.dart';
import '../../catalog/catalog_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../../update/app_channel.dart';
import '../widgets/artwork.dart';

/// Opens car mode (once).
void openCarMode(BuildContext context) {
  final car = context.read<CarMode>();
  if (car.showing) return;
  // Marked open now, not when the screen is first drawn: the car's Bluetooth
  // connects music and calls at once, and each asked for car mode, so it
  // opened twice (and «خروج» needed two presses).
  car.showing = true;
  Navigator.of(context, rootNavigator: true)
      .push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const CarModeScreen(),
      ))
      .whenComplete(() => car.showing = false);
}

/// For cars without Android Auto: the phone becomes a big, simple player.
/// Large buttons, swipe for next/previous, screen stays on, one tap to leave.
class CarModeScreen extends StatefulWidget {
  const CarModeScreen({super.key});

  @override
  State<CarModeScreen> createState() => _CarModeScreenState();
}

class _CarModeScreenState extends State<CarModeScreen> {
  late final CarMode _car;

  @override
  void initState() {
    super.initState();
    _car = context.read<CarMode>();
    _car.showing = true;
    AppChannel.keepScreenOn(true);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    _car.showing = false;
    AppChannel.keepScreenOn(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final handler = context.read<MijwizAudioHandler>();
    final catalog = context.read<CatalogStore>();
    final library = context.watch<LibraryStore>();
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          builder: (context, snap) {
            final item = snap.data;
            final song = handler.currentSong;
            final liked = song != null && !song.isRadio && library.isLiked(song.id);
            return StreamBuilder<PlaybackState>(
              stream: handler.playbackState,
              builder: (context, ps) {
                final s = ps.data ?? PlaybackState();
                final playing = s.playing;
                final shuffle = s.shuffleMode != AudioServiceShuffleMode.none;
                return LayoutBuilder(builder: (context, c) {
                  final wide = c.maxWidth > c.maxHeight;
                  // Smaller phones: everything a little smaller, still big.
                  final k = ((wide ? c.maxWidth / 2 : c.maxWidth) / 380).clamp(0.72, 1.15);
                  final art = song == null
                      ? Icon(Icons.music_note, size: 120, color: t.muted)
                      : Artwork(
                          url: song.isRadio ? item?.artUri?.toString() : catalog.imageForSong(song),
                          external: song.isRadio,
                          size: wide ? c.maxHeight * .55 : (c.maxWidth * .62).clamp(0.0, c.maxHeight * .3),
                          radius: 20,
                          label: song.title,
                        );
                  final info = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(item?.title ?? 'اختار شي تسمعه',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white, fontSize: 30 * k, fontWeight: FontWeight.w800, height: 1.25)),
                      const SizedBox(height: 6),
                      Text(item?.artist ?? '',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: t.accent, fontSize: 22 * k, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 14),
                      _Progress(handler: handler),
                    ],
                  );
                  final controls = Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _Big(icon: Icons.skip_previous_rounded, label: 'السابقة', size: 88 * k, onTap: handler.skipToPrevious),
                      _Big(
                        icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        label: playing ? 'إيقاف' : 'تشغيل',
                        size: 112 * k,
                        filled: true,
                        onTap: () {
                          if (song == null) {
                            handler.customAction('mw_widget_toggle');
                          } else {
                            playing ? handler.pause() : handler.play();
                          }
                        },
                      ),
                      _Big(icon: Icons.skip_next_rounded, label: 'التالية', size: 88 * k, onTap: handler.skipToNext),
                    ],
                  );
                  final extras = Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _Small(
                        icon: liked ? Icons.favorite : Icons.favorite_border,
                        label: liked ? 'بالمفضلة' : 'إعجاب',
                        on: liked,
                        onTap: song == null || song.isRadio ? null : () => library.toggleLike(song),
                      ),
                      _Small(
                        icon: handler.smartShuffle ? Icons.shuffle_on_rounded : Icons.shuffle_rounded,
                        label: !shuffle ? 'عشوائي' : (handler.smartShuffle ? 'ذكي' : 'عشوائي'),
                        on: shuffle,
                        onTap: handler.toggleShuffle,
                      ),
                      _Small(
                        icon: Icons.auto_awesome,
                        label: 'إلهام',
                        onTap: song == null || song.isRadio ? null : () => handler.customAction('mw_inspire'),
                      ),
                    ],
                  );
                  final top = Row(children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white12,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 26),
                      label: const Text('خروج'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    Icon(Icons.directions_car_rounded, color: t.accent, size: 28),
                    const SizedBox(width: 8),
                    const Text('وضع السيارة', style: TextStyle(color: Colors.white70, fontSize: 16)),
                  ]);
                  final body = wide
                      ? Row(children: [
                          Expanded(child: Center(child: art)),
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              info,
                              const SizedBox(height: 18),
                              controls,
                              const SizedBox(height: 10),
                              extras,
                            ]),
                          ),
                        ])
                      : Column(children: [
                          const Spacer(),
                          art,
                          const Spacer(),
                          info,
                          const Spacer(),
                          controls,
                          const SizedBox(height: 18),
                          extras,
                          const SizedBox(height: 12),
                        ]);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragEnd: (d) {
                      final v = d.primaryVelocity ?? 0;
                      // Right-to-left reading: a swipe to the right goes forward.
                      if (v > 300) handler.skipToNext();
                      if (v < -300) handler.skipToPrevious();
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Column(children: [top, Expanded(child: body)]),
                    ),
                  );
                });
              },
            );
          },
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.handler});

  final MijwizAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return StreamBuilder<Duration>(
      stream: handler.positionStream,
      builder: (context, snap) {
        final d = handler.duration;
        final p = snap.data ?? handler.position;
        final v = d == null || d.inMilliseconds == 0 ? 0.0 : (p.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: v,
            minHeight: 6,
            backgroundColor: Colors.white12,
            valueColor: AlwaysStoppedAnimation(t.accent),
          ),
        );
      },
    );
  }
}

class _Big extends StatelessWidget {
  const _Big({required this.icon, required this.label, required this.onTap, this.size = 88, this.filled = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: filled ? t.accent : Colors.white12,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            HapticFeedback.mediumImpact();
            onTap();
          },
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: size * .62, color: filled ? Colors.black : Colors.white),
          ),
        ),
      ),
    );
  }
}

class _Small extends StatelessWidget {
  const _Small({required this.icon, required this.label, required this.onTap, this.on = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final color = onTap == null ? Colors.white24 : (on ? t.accent : Colors.white);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 34, color: color),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(color: color, fontSize: 14)),
        ]),
      ),
    );
  }
}
