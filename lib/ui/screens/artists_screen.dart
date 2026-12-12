import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../data/arabic_search.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import 'singer_screen.dart';

/// All artists in MijWiz's own order: yours first, then ones close to your
/// taste and well-loved ones.
class ArtistsScreen extends StatefulWidget {
  const ArtistsScreen({super.key});

  @override
  State<ArtistsScreen> createState() => _ArtistsScreenState();
}

class _ArtistsScreenState extends State<ArtistsScreen> {
  String _filter = '';
  List<Singer>? _ranked;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final catalog = context.watch<CatalogStore>();
    final library = context.read<LibraryStore>();
    _ranked ??= catalog.ready
        ? catalog.rankedSingers(
            playCounts: library.playCounts,
            liked: library.liked,
            recent: library.recent,
            count: 300,
            maxMine: 30,
          )
        : null;
    final ranked = _ranked ?? const <Singer>[];
    List<Singer> shown = ranked;
    if (_filter.trim().isNotEmpty) {
      // Search every real artist, not only the ranked ones.
      final scored = <MapEntry<Singer, int>>[];
      for (final s in catalog.singers.values) {
        if (!catalog.isRealSinger(s.id)) continue;
        final score = matchScore(_filter, s.name);
        if (score > 0) scored.add(MapEntry(s, score));
      }
      scored.sort((a, b) => b.value.compareTo(a.value));
      shown = scored.take(120).map((e) => e.key).toList();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('فنانون')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _filter = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'ابحث عن فنان',
                filled: true,
                fillColor: t.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: !catalog.ready
                ? const Center(child: CircularProgressIndicator())
                : shown.isEmpty
                    ? Center(child: Text('لا نتائج', style: TextStyle(color: t.muted)))
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 120,
                          mainAxisExtent: 136,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final s = shown[i];
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SingerScreen(singerId: s.id, initialName: s.name),
                            )),
                            child: Column(
                              children: [
                                const SizedBox(height: 4),
                                Artwork(
                                  url: s.image ?? catalog.singerImage(singerId: s.id, singerName: s.name),
                                  size: 92,
                                  circle: true,
                                  label: s.name,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  s.name.split(' - ').first,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
