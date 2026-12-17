import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/library_store.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';
import 'singer_screen.dart';
import 'song_list_screen.dart';

/// One category: its top singers, most listened songs and newest songs.
class TagScreen extends StatelessWidget {
  const TagScreen({super.key, required this.category});

  final TagCategory category;

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogStore>();
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;

    if (!catalog.ready) {
      return PageScaffold(
        body: EmptyView(icon: MijIcons.hourglassEmpty, message: 'جاري تجهيز الفهرس…'),
      );
    }
    final songs = catalog.songsFor(category.tag);
    final top = songs.take(50).toList();
    final newest = category.tag == 'e:new' || category.tag == 'c:trending'
        ? const <Song>[]
        : catalog.newestFor(category.tag, limit: 20);
    final singers = catalog.topSingersFor(category.tag, limit: 20);

    void play({bool shuffle = false}) {
      if (songs.isEmpty) return;
      if (shuffle) {
        // A shuffled mix of the most listened part of the category.
        final pool = songs.take(400).toList()..shuffle(Random());
        handler.playSongs(pool.take(150).toList(), inspirationTag: category.tag);
      } else {
        handler.playSongs(songs.take(200).toList(), inspirationTag: category.tag);
      }
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 170,
            backgroundColor: category.color,
            foregroundColor: Colors.white,
            actions: [
              Builder(builder: (context) {
                final library = context.watch<LibraryStore>();
                final pinned = library.isPinned('tag', category.tag);
                return IconButton(
                  tooltip: pinned ? 'إلغاء التثبيت' : 'تثبيت فوق',
                  icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
                  onPressed: () {
                    if (!library.togglePin('tag', category.tag, category.nameAr)) {
                      showMessage(context, 'في ${LibraryStore.maxPins} مثبّتين. شيل واحد أول');
                    }
                  },
                );
              }),
            ],
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14, end: 16),
              title: Text(category.nameAr,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: category.color),
                  PositionedDirectional(
                    end: -20,
                    bottom: -24,
                    child: Icon(category.icon, size: 170, color: Colors.white.withAlpha(40)),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text('${songs.length} أغنية • ${singers.length >= 20 ? 'أكثر من 20' : singers.length} فنان',
                      style: TextStyle(color: t.muted)),
                ),
                PlayShuffleRow(onPlay: () => play(), onShuffle: () => play(shuffle: true)),
                if (singers.isNotEmpty) ...[
                  const SectionHeader('أبرز الفنانين'),
                  SizedBox(
                    height: 126,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: singers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 14),
                      itemBuilder: (context, i) {
                        final s = singers[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(44),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => SingerScreen(singerId: s.id, initialName: s.name),
                          )),
                          child: SizedBox(
                            width: 84,
                            child: Column(
                              children: [
                                Artwork(url: s.image, size: 80, circle: true, label: s.name),
                                const SizedBox(height: 6),
                                Text(s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 12.5)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                SectionHeader(
                  'الأكثر استماعاً',
                  actionLabel: songs.length > top.length ? 'عرض الكل' : null,
                  onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SongListScreen.fixed(title: category.nameAr, songs: songs.take(1000).toList()),
                  )),
                ),
              ],
            ),
          ),
          SliverList.builder(
            itemCount: min(top.length, 20),
            itemBuilder: (context, i) => SongTile(song: top[i], onTap: () => handler.playSongs(top, startIndex: i, inspirationTag: category.tag)),
          ),
          if (newest.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('الأحدث')),
            SliverList.builder(
              itemCount: newest.length,
              itemBuilder: (context, i) =>
                  SongTile(song: newest[i], onTap: () => handler.playSongs(newest, startIndex: i, inspirationTag: category.tag)),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}
