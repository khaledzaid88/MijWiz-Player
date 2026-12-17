import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/discovery.dart';
import '../../catalog/taxonomy.dart';
import '../../data/library_store.dart';
import '../../theme/themes.dart';
import '../screens/discover_feed_screen.dart';
import '../screens/quiz_screen.dart';
import '../screens/song_list_screen.dart';
import '../screens/text_playlist_screen.dart';
import 'artwork.dart';
import 'common.dart';
import 'song_tile.dart';

void openMadeList(BuildContext context, MadeList l) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => SongListScreen.fixed(title: l.title, songs: l.songs),
  ));
}

/// A square card for a made list, in its category's colour.
class MadeListCard extends StatelessWidget {
  const MadeListCard({super.key, required this.list, this.size = 150});

  final MadeList list;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final c = list.tag == null ? null : categoryByTag(list.tag!);
    final color = c?.color ?? t.accent;
    final handler = context.read<MijwizAudioHandler>();
    return SizedBox(
      width: size,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Material(
          color: color,
          borderRadius: BorderRadius.circular(t.cardRadius.clamp(0, 16).toDouble()),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openMadeList(context, list),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(children: [
                PositionedDirectional(
                  end: -14,
                  bottom: -14,
                  child: Icon(c?.icon ?? Icons.auto_awesome, size: size * .62, color: Colors.white.withValues(alpha: .22)),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(list.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17, height: 1.2)),
                ),
                PositionedDirectional(
                  start: 8,
                  bottom: 8,
                  child: Material(
                    color: Colors.black.withValues(alpha: .35),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'تشغيل',
                      icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                      onPressed: () => handler.playSongs(list.songs),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(list.subtitle,
            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 12)),
      ]),
    );
  }
}

/// «لك»: quick tools, the daylist, daily mixes, the week's discoveries and
/// new songs from singers you follow. Recomputed at most once a minute.
class ForYouSection extends StatefulWidget {
  const ForYouSection({super.key});

  @override
  State<ForYouSection> createState() => _ForYouSectionState();
}

class _ForYouSectionState extends State<ForYouSection> {
  String _key = '';
  List<MadeList> _mixes = const [];
  MadeList? _weekly;
  MadeList? _daylist;

  void _compute(CatalogStore catalog, LibraryStore library) {
    final now = DateTime.now();
    final key = '${catalog.generated}|${catalog.ready}|${now.day}|${LibraryStore.slotOf(now)}|'
        '${library.liked.length}|${library.hiddenSongs.length}|${library.hiddenSingers.length}|${now.minute ~/ 10}';
    if (key == _key) return;
    _key = key;
    final d = Discovery(catalog, library);
    _mixes = d.dailyMixes(now: now);
    _weekly = d.weekly(now: now);
    _daylist = d.daylist(now: now);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogStore>();
    final library = context.watch<LibraryStore>();
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;
    if (!catalog.ready) return const SizedBox.shrink();
    _compute(catalog, library);
    final fresh = Discovery(catalog, library).freshFromFollowed();

    Widget tool(IconData icon, String label, Widget page) => Expanded(
          child: Material(
            color: t.surface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(children: [
                  Icon(icon, color: t.accent),
                  const SizedBox(height: 4),
                  Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(children: [
          tool(Icons.edit_note, 'قائمة من وصف', const TextPlaylistScreen()),
          const SizedBox(width: 8),
          tool(Icons.swipe_vertical, 'اكتشف بالسحب', const DiscoverFeedScreen()),
          const SizedBox(width: 8),
          tool(Icons.quiz_outlined, 'احزر الأغنية', const QuizScreen()),
        ]),
      ),
      if (_daylist != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Material(
            color: categoryByTag(_daylist!.tag ?? '')?.color ?? t.accent,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openMadeList(context, _daylist!),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const Icon(Icons.schedule, color: Colors.white, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_daylist!.title,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                      Text(_daylist!.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12.5)),
                    ]),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black87),
                    tooltip: 'تشغيل',
                    icon: const Icon(Icons.play_arrow_rounded),
                    onPressed: () => handler.playSongs(_daylist!.songs),
                  ),
                ]),
              ),
            ),
          ),
        ),
      if (fresh.isNotEmpty) ...[
        SectionHeader('جديد من مطربينك', actionLabel: 'تم', onAction: library.markFreshSeen),
        for (var i = 0; i < fresh.length && i < 6; i++)
          SongTile(song: fresh[i], onTap: () => handler.playSongs(fresh, startIndex: i)),
      ],
      if (_mixes.isNotEmpty) ...[
        const SectionHeader('ميكساتك اليومية'),
        SizedBox(
          height: 206,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _mixes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => MadeListCard(list: _mixes[i]),
          ),
        ),
      ],
      if (_weekly != null) ...[
        const SectionHeader('اكتشافات الأسبوع'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: t.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => openMadeList(context, _weekly!),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  SizedBox(
                    width: 72,
                    height: 72,
                    child: Stack(children: [
                      for (var i = 0; i < 3 && i < _weekly!.songs.length; i++)
                        PositionedDirectional(
                          start: i * 10.0,
                          top: i * 4.0,
                          child: Artwork(url: catalog.imageForSong(_weekly!.songs[i]), size: 52, radius: 8),
                        ),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_weekly!.songs.length} أغنية ما سمعتها قبل',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('بتتجدد كل جمعة', style: TextStyle(color: t.muted, fontSize: 12.5)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'تشغيل',
                    icon: Icon(Icons.play_circle_fill, color: t.accent, size: 40),
                    onPressed: () => handler.playSongs(_weekly!.songs),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}
