import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/discovery.dart';
import '../../catalog/taxonomy.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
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

/// «لك»: the daylist, what you played lately, daily mixes, the week's
/// discoveries and new songs from singers you follow.
///
/// The lists are kept from last time, so they show at once while the
/// catalogue is still loading, then refresh when it's ready.
class ForYouSection extends StatefulWidget {
  const ForYouSection({super.key, this.recent});

  /// «استمعت مؤخراً», shown right after the daylist.
  final Widget? recent;

  @override
  State<ForYouSection> createState() => _ForYouSectionState();
}

class _ForYouSectionState extends State<ForYouSection> with AutomaticKeepAliveClientMixin {
  static const _kCache = 'made_lists_cache_v1';

  // Kept while the home page scrolls: rebuilding this section meant working
  // out the mixes again over the whole catalogue, which froze the scroll
  // just above «راديو فلسطين».
  @override
  bool get wantKeepAlive => true;

  // The last lists worked out, for the same catalogue, day and library:
  // shared by every copy of this section (after a tab switch, say).
  static String _memoKey = '';
  static List<MadeList> _memoMixes = const [];
  static MadeList? _memoWeekly;
  static MadeList? _memoDaylist;

  String _key = '';
  List<MadeList> _mixes = const [];
  MadeList? _weekly;
  MadeList? _daylist;

  @override
  void initState() {
    super.initState();
    _loadCache();
  }

  static Map<String, dynamic> _listJson(MadeList l) => {
        'id': l.id,
        't': l.title,
        's': l.subtitle,
        'g': l.tag,
        'songs': [for (final s in l.songs) s.toJson()],
      };

  static MadeList _listFrom(Map<String, dynamic> j) => MadeList(
        id: j['id'] as String? ?? '',
        title: j['t'] as String? ?? '',
        subtitle: j['s'] as String? ?? '',
        tag: j['g'] as String?,
        songs: [
          for (final e in (j['songs'] as List? ?? const [])) Song.fromJson(Map<String, dynamic>.from(e as Map))
        ],
      );

  Future<void> _loadCache() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kCache);
      if (raw == null || !mounted || _key.isNotEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      // Only today's lists; the daylist only for the same part of the day.
      final now = DateTime.now();
      if (j['day'] != '${now.year}-${now.month}-${now.day}') return;
      setState(() {
        _mixes = [for (final m in (j['mixes'] as List? ?? const [])) _listFrom(Map<String, dynamic>.from(m as Map))];
        _weekly = j['weekly'] == null ? null : _listFrom(Map<String, dynamic>.from(j['weekly'] as Map));
        _daylist = j['slot'] == LibraryStore.slotOf(now) && j['daylist'] != null
            ? _listFrom(Map<String, dynamic>.from(j['daylist'] as Map))
            : null;
      });
    } catch (_) {}
  }

  Future<void> _saveCache(DateTime now) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          _kCache,
          jsonEncode({
            'day': '${now.year}-${now.month}-${now.day}',
            'slot': LibraryStore.slotOf(now),
            'mixes': [for (final m in _mixes) _listJson(m)],
            'weekly': _weekly == null ? null : _listJson(_weekly!),
            'daylist': _daylist == null ? null : _listJson(_daylist!),
          }));
    } catch (_) {}
  }

  void _compute(CatalogStore catalog, LibraryStore library) {
    final now = DateTime.now();
    final key = '${catalog.generated}|${now.day}|${LibraryStore.slotOf(now)}|'
        '${library.liked.length}|${library.hiddenSongs.length}|${library.hiddenSingers.length}|${now.minute ~/ 10}';
    if (key == _key) return;
    _key = key;
    if (key == _memoKey) {
      _mixes = _memoMixes;
      _weekly = _memoWeekly;
      _daylist = _memoDaylist;
      return;
    }
    final d = Discovery(catalog, library);
    _mixes = d.dailyMixes(now: now);
    _weekly = d.weekly(now: now);
    _daylist = d.daylist(now: now);
    _memoKey = key;
    _memoMixes = _mixes;
    _memoWeekly = _weekly;
    _memoDaylist = _daylist;
    unawaited(_saveCache(now));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final catalog = context.watch<CatalogStore>();
    final library = context.watch<LibraryStore>();
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;
    if (catalog.ready) _compute(catalog, library);
    final fresh = catalog.ready ? Discovery(catalog, library).freshFromFollowed() : const <Song>[];
    final daylist = _daylist;
    final weekly = _weekly;
    String? imageOf(Song s) => catalog.ready ? catalog.imageForSong(s) : s.image;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (daylist != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Material(
            color: categoryByTag(daylist.tag ?? '')?.color ?? t.accent,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openMadeList(context, daylist),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const Icon(Icons.schedule, color: Colors.white, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(daylist.title,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                      Text(daylist.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12.5)),
                    ]),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black87),
                    tooltip: 'تشغيل',
                    icon: const Icon(Icons.play_arrow_rounded),
                    onPressed: () => handler.playSongs(daylist.songs),
                  ),
                ]),
              ),
            ),
          ),
        ),
      if (widget.recent != null) widget.recent!,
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
      if (weekly != null) ...[
        const SectionHeader('اكتشافات الأسبوع'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: t.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => openMadeList(context, weekly),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  SizedBox(
                    width: 72,
                    height: 72,
                    child: Stack(children: [
                      for (var i = 0; i < 3 && i < weekly.songs.length; i++)
                        PositionedDirectional(
                          start: i * 10.0,
                          top: i * 4.0,
                          child: Artwork(url: imageOf(weekly.songs[i]), size: 52, radius: 8),
                        ),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${weekly.songs.length} أغنية ما سمعتها قبل',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('بتتجدد كل جمعة', style: TextStyle(color: t.muted, fontSize: 12.5)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'تشغيل',
                    icon: Icon(Icons.play_circle_fill, color: t.accent, size: 40),
                    onPressed: () => handler.playSongs(weekly.songs),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ],
      if (fresh.isNotEmpty) ...[
        SectionHeader('جديد من مطربينك', actionLabel: 'تم', onAction: library.markFreshSeen),
        for (var i = 0; i < fresh.length && i < 6; i++)
          SongTile(song: fresh[i], onTap: () => handler.playSongs(fresh, startIndex: i)),
      ],
    ]);
  }
}

/// «قائمة من وصف», «اكتشف بالسحب» and «احزر الأغنية», at the top of search.
class DiscoverTools extends StatelessWidget {
  const DiscoverTools({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(children: [
        tool(Icons.edit_note, 'قائمة من وصف', const TextPlaylistScreen()),
        const SizedBox(width: 8),
        tool(Icons.swipe_vertical, 'اكتشف بالسحب', const DiscoverFeedScreen()),
        const SizedBox(width: 8),
        tool(Icons.quiz_outlined, 'احزر الأغنية', const QuizScreen()),
      ]),
    );
  }
}
