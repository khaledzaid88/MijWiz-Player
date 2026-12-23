import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../catalog/catalog_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../ui/screens/video_export_screen.dart';
import '../ui/widgets/artwork.dart';
import '../ui/widgets/common.dart';
import '../ui/widgets/singer_picker.dart';
import 'post_screen.dart';

/// «استوديو»: videos and picture posts for social media, from any song.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  Song? _picked;

  Song? get _song {
    if (_picked != null) return _picked;
    final cur = context.read<MijwizAudioHandler>().currentSong;
    return cur == null || cur.isRadio ? null : cur;
  }

  Future<Song?> _ensureSong() async {
    final s = _song;
    if (s != null) return s;
    return _pickSong();
  }

  Future<Song?> _pickSong() async {
    final s = await showModalBottomSheet<Song>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SongPicker(),
    );
    if (s != null && mounted) setState(() => _picked = s);
    return s;
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _top5() async {
    final lib = context.read<LibraryStore>();
    final (songs, week) = lib.topSince(DateTime.now().subtract(const Duration(days: 7)));
    if (songs.length < 3) {
      showMessage(context, 'اسمع شوي أغاني وارجع، لسا ما في كفاية');
      return;
    }
    final now = DateTime.now();
    final from = now.subtract(const Duration(days: 6));
    _open(PostScreen.top5(
      songs: songs,
      heading: week ? 'أكثر ${songs.length} سمعتهم هالأسبوع' : 'أكثر ${songs.length} بسمعهم',
      sub: week ? '${from.day}/${from.month} – ${now.day}/${now.month}' : null,
    ));
  }

  Future<void> _carousel() async {
    final catalog = context.read<CatalogStore>();
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SingerPicker(catalog: catalog, minSongs: 4),
    );
    if (picked == null || !mounted) return;
    final songs = [
      for (final id in catalog.songIdsOfSinger(picked.$1))
        if (catalog.songById(id) case final s?) s
    ]..sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0));
    _open(PostScreen.carousel(
      songs: songs.take(9).toList(),
      heading: 'أحلى أغاني ${picked.$2}',
      sub: picked.$2,
      coverUrl: catalog.singers[picked.$1]?.image,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    context.watch<LibraryStore>();
    return StreamBuilder(
      stream: context.read<MijwizAudioHandler>().mediaItem,
      builder: (context, _) {
        final song = _song == null ? null : context.read<LibraryStore>().display(_song!);
        final catalog = context.read<CatalogStore>();
        Widget action(IconData icon, String title, String sub, Color color, VoidCallback onTap) => Material(
              color: t.surface,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: color.withValues(alpha: .18), borderRadius: BorderRadius.circular(12)),
                      child: Icon(icon, color: color),
                    ),
                    const Spacer(),
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(sub, maxLines: 2, style: TextStyle(color: t.muted, fontSize: 12)),
                  ]),
                ),
              ),
            );
        return Scaffold(
          body: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
              const Text('استوديو', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
              Text('فيديوهات وصور للسوشيال ميديا من أي أغنية', style: TextStyle(color: t.muted)),
              const SizedBox(height: 16),
              // The song everything is made from.
              Material(
                color: t.surface,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: _pickSong,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Artwork(url: song == null ? null : catalog.imageForSong(song), size: 64, radius: 12, label: song?.title),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(song == null ? 'اختار أغنية' : (_picked == null ? 'الأغنية اللي شغّالة' : 'الأغنية المختارة'),
                              style: TextStyle(color: t.muted, fontSize: 12)),
                          Text(song?.title ?? 'من البحث أو أغانيك',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          if (song != null)
                            Text(song.singer, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.accent)),
                        ]),
                      ),
                      TextButton(onPressed: _pickSong, child: Text(song == null ? 'اختار' : 'غيّر')),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.05,
                children: [
                  action(Icons.movie_creation_outlined, 'فيديو', 'ريلز، تيك توك، ستوري: مقطع، شكل، نصوص وخلفية',
                      const Color(0xFFE5484D), () async {
                    final s = await _ensureSong();
                    if (s != null && mounted) _open(VideoExportScreen(song: s));
                  }),
                  action(Icons.image_outlined, 'صورة للأغنية', 'بوست أو ستوري للأغنية', const Color(0xFF3E8BFF), () async {
                    final s = await _ensureSong();
                    if (s != null && mounted) _open(PostScreen.song(song: s));
                  }),
                  action(Icons.leaderboard_outlined, 'أفضل 5', 'أكثر الأغاني اللي سمعتها هالأسبوع', const Color(0xFFF5A524),
                      _top5),
                  action(Icons.view_carousel_outlined, 'كاروسيل', 'صور ورا بعض لأحلى أغاني مطرب', const Color(0xFF34C3A0),
                      _carousel),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'كل شي بيتحفظ بالمعرض (Movies/MijWiz للفيديو، Pictures/MijWiz للصور)، ومعه نص المنشور والهاشتاغات جاهزين للنسخ.',
                style: TextStyle(color: t.muted, fontSize: 12.5, height: 1.5),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Choose the song: search, what's on, recent, liked and «أغانيي».
class _SongPicker extends StatefulWidget {
  const _SongPicker();

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final catalog = context.read<CatalogStore>();
    final lib = context.read<LibraryStore>();
    final List<(String, List<Song>)> groups = _q.trim().length < 2
        ? [
            if (lib.mySongs.isNotEmpty) ('أغانيي', lib.mySongs.take(10).toList()),
            ('استمعت مؤخراً', lib.recent.take(15).toList()),
            ('المفضلة', lib.liked.take(15).toList()),
          ]
        : [
            ('نتائج البحث', [
              ...lib.mySongs.where((s) => s.title.contains(_q.trim()) || s.singer.contains(_q.trim())),
              ...catalog.search(_q, limit: 40),
            ]),
          ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: 'دوّر على أغنية أو مطرب',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: t.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final (title, songs) in groups)
                if (songs.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(title, style: TextStyle(color: t.muted, fontWeight: FontWeight.w700)),
                  ),
                  for (final s0 in songs)
                    Builder(builder: (context) {
                      final s = lib.display(s0);
                      return ListTile(
                        leading: Artwork(url: catalog.imageForSong(s), size: 44, radius: 8, label: s.title),
                        title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(s.singer, maxLines: 1, style: TextStyle(color: t.muted, fontSize: 12)),
                        onTap: () => Navigator.pop(context, s0),
                      );
                    }),
                ],
            ]),
          ),
        ]),
      ),
    );
  }
}
