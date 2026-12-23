import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../catalog/catalog_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../ui/widgets/artwork.dart';

/// Lets you choose one song: search the catalogue and «أغانيي», or pick from
/// recent and liked songs.
Future<Song?> pickStudioSong(BuildContext context, {String? title}) => showModalBottomSheet<Song>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SongPicker(title: title),
    );

/// Choose the song: search, what's on, recent, liked and «أغانيي».
class _SongPicker extends StatefulWidget {
  const _SongPicker({this.title});

  final String? title;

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
          if (widget.title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(widget.title!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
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
