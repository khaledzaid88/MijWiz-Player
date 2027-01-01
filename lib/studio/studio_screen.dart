import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../catalog/catalog_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../ui/screens/video_export_screen.dart';
import '../video/video_scene.dart';
import '../ui/widgets/artwork.dart';
import '../ui/widgets/common.dart';
import '../platform/desktop.dart';
import 'post_screen.dart';
import 'song_picker.dart';
import 'video_carousel_screen.dart';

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
    final s = await pickStudioSong(context);
    if (s != null && mounted) setState(() => _picked = s);
    return s;
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _top5() {
    final lib = context.read<LibraryStore>();
    final (songs, week) = lib.topSince(DateTime.now().subtract(const Duration(days: 7)));
    final now = DateTime.now();
    final from = now.subtract(const Duration(days: 6));
    _open(PostScreen.top5(
      songs: week ? songs : const [],
      heading: 'أكثر 5 سمعتهم هالأسبوع',
      sub: '${from.day}/${from.month} – ${now.day}/${now.month}',
    ));
  }

  void _carousel() => _open(VideoCarouselScreen(songs: [if (_song case final s?) s]));
  void _challenge() => _open(VideoCarouselScreen(quiz: true, songs: [if (_song case final s?) s]));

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
                // Two on a phone, four in a row on a computer or tablet.
                crossAxisCount: MediaQuery.sizeOf(context).width >= 900 ? 4 : 2,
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
                  action(Icons.quiz_outlined, 'احزر الأغنية', 'فيديو بصورة مخفية وتلات خيارات، والجواب بالآخر',
                      const Color(0xFF9B5DE5), () async {
                    final s = await _ensureSong();
                    if (s != null && mounted) _open(VideoExportScreen(song: s, look: VideoLook.quiz));
                  }),
                  action(Icons.emoji_events_outlined, 'تحدي أغاني', 'كذا حزورة ورا بعض بفيديو واحد، وبالآخر «كم وحدة عرفت؟»',
                      const Color(0xFFE2725B), _challenge),
                  action(Icons.leaderboard_outlined, 'أفضل 5', 'أكثر 5 سمعتهم هالأسبوع، وبتعدّلهم بإيدك', const Color(0xFFF5A524),
                      _top5),
                  action(Icons.view_carousel_outlined, 'كاروسيل', 'فيديو قصير لكل أغنية، ورا بعض بنفس الشكل', const Color(0xFF34C3A0),
                      _carousel),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                isDesktop
                    ? 'كل شي بيتحفظ بمجلد Videos\\MijWiz للفيديو وPictures\\MijWiz للصور، ومعه نص المنشور والهاشتاغات جاهزين للنسخ.'
                    : 'كل شي بيتحفظ بالمعرض (Movies/MijWiz للفيديو، Pictures/MijWiz للصور)، ومعه نص المنشور والهاشتاغات جاهزين للنسخ.',
                style: TextStyle(color: t.muted, fontSize: 12.5, height: 1.5),
              ),
            ]),
          ),
        );
      },
    );
  }
}

