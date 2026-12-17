import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../../data/library_store.dart';
import '../../theme/themes.dart';
import '../screens/album_screen.dart';
import '../screens/singer_screen.dart';
import '../screens/song_list_screen.dart';
import '../screens/tag_screen.dart';
import 'artwork.dart';

/// Opens what a pin points to.
void openPin(BuildContext context, Map<String, dynamic> p) {
  final id = '${p['id']}';
  final title = '${p['t'] ?? ''}';
  Widget? page;
  switch (p['k']) {
    case 'playlist':
      page = SongListScreen.playlist(playlistId: id);
    case 'liked':
      page = const SongListScreen.liked();
    case 'downloads':
      page = const SongListScreen.downloads();
    case 'singer':
      page = SingerScreen(singerId: id, initialName: title);
    case 'album':
      page = AlbumScreen(albumId: id, initialTitle: title);
    case 'tag':
      final c = categoryByTag(id);
      if (c != null) page = TagScreen(category: c);
  }
  if (page != null) Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page!));
}

/// Up to six pinned lists, singers, albums or categories, two per row.
/// Long-press a pin to unpin it.
class PinnedGrid extends StatelessWidget {
  const PinnedGrid({super.key, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 8)});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryStore>();
    final t = context.mij;
    if (lib.pins.isEmpty) return const SizedBox.shrink();
    final catalog = context.read<CatalogStore>();
    return Padding(
      padding: padding,
      child: GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: 56),
        children: [
          for (final p in lib.pins)
            Material(
              color: t.surface,
              borderRadius: BorderRadius.circular(math4(t.cardRadius)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openPin(context, p),
                onLongPress: () => lib.togglePin('${p['k']}', '${p['id']}', '${p['t']}'),
                child: Row(children: [
                  SizedBox(width: 56, height: 56, child: _PinArt(pin: p, catalog: catalog)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${p['t'] ?? ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                  const SizedBox(width: 6),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

double math4(double r) => r > 12 ? 12 : r;

class _PinArt extends StatelessWidget {
  const _PinArt({required this.pin, required this.catalog});

  final Map<String, dynamic> pin;
  final CatalogStore catalog;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    Widget icon(IconData i) => Container(color: t.accent, child: Icon(i, color: t.onAccent, size: 26));
    switch (pin['k']) {
      case 'liked':
        return icon(MijIcons.favorite);
      case 'downloads':
        return icon(MijIcons.downloadForOffline);
      case 'playlist':
        return icon(MijIcons.queueMusic);
      case 'tag':
        final c = categoryByTag('${pin['id']}');
        return Container(color: c?.color ?? t.accent, child: Icon(c?.icon ?? MijIcons.musicNote, color: Colors.white));
      case 'singer':
        return Artwork(url: catalog.singerImage(singerId: '${pin['id']}', singerName: '${pin['t']}'), size: 56, radius: 0);
      default:
        return Artwork(url: pin['img'] as String?, size: 56, radius: 0, label: '${pin['t']}');
    }
  }
}
