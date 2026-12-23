import 'package:flutter/material.dart';

import '../../catalog/catalog_store.dart';
import '../../data/arabic_search.dart';
import '../../theme/themes.dart';
import 'artwork.dart';

/// Search a singer (only singers with at least [minSongs] songs); pops
/// (singerId, name).
class SingerPicker extends StatefulWidget {
  const SingerPicker({super.key, required this.catalog, this.minSongs = 12});

  final CatalogStore catalog;
  final int minSongs;

  @override
  State<SingerPicker> createState() => _SingerPickerState();
}

class _SingerPickerState extends State<SingerPicker> {
  String _q = '';
  late final List<(String, String, int)> _all = [
    for (final s in widget.catalog.singers.values)
      if (widget.catalog.songIdsOfSinger(s.id).length >= widget.minSongs) (s.id, s.name, widget.catalog.songIdsOfSinger(s.id).length)
  ]..sort((a, b) => b.$3.compareTo(a.$3));

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final list = _q.trim().isEmpty
        ? _all.take(40).toList()
        : (_all.where((e) => matchScore(_q, e.$2) > 0).toList()
          ..sort((a, b) => matchScore(_q, b.$2).compareTo(matchScore(_q, a.$2))));
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8 + MediaQuery.viewInsetsOf(context).bottom * 0),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: 'اسم المطرب',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: t.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(child: Text('ما لقينا مطرب بهالاسم إله أغاني كفاية', style: TextStyle(color: t.muted)))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final e = list[i];
                      return ListTile(
                        leading: Artwork(url: widget.catalog.singers[e.$1]?.image, size: 44, radius: 22, label: e.$2),
                        title: Text(e.$2),
                        subtitle: Text('${e.$3} أغنية', style: TextStyle(color: t.muted, fontSize: 12)),
                        onTap: () => Navigator.pop(context, (e.$1, e.$2)),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
