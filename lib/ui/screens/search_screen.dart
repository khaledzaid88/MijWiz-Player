import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../data/arabic_search.dart';
import '../../data/catalog_api.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/browse_tiles.dart';
import '../widgets/common.dart';
import '../widgets/made_lists.dart';
import 'years_screen.dart';
import '../widgets/song_tile.dart';
import 'home_screen.dart';
import 'singer_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.standalone = false});

  /// Opened from the home screen's search bar: back arrow, keyboard up.
  final bool standalone;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _loadingSingers = false;
  List<Singer> _singers = const [];
  List<Song> _songs = const [];
  int _searchId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _run(v.trim()));
  }

  Future<void> _run(String q) async {
    final id = ++_searchId;
    setState(() => _query = q);
    if (q.isEmpty) {
      setState(() {
        _singers = const [];
        _songs = const [];
      });
      return;
    }
    final api = context.read<CatalogApi>();
    final library = context.read<LibraryStore>();
    // Songs: everything seen so far plus the listener's own library.
    final byId = <String, Song>{};
    for (final s in api.searchSongsLocal(q)) {
      byId[s.id] = s;
    }
    for (final s in [...library.liked, ...library.recent]) {
      if (matchScore(q, '${s.singer} ${s.title}') > 0) byId.putIfAbsent(s.id, () => s);
    }
    setState(() {
      _songs = byId.values.toList();
      _loadingSingers = true;
    });
    try {
      final singers = await api.searchSingers(q);
      if (id != _searchId || !mounted) return;
      setState(() => _singers = singers);
    } catch (_) {
    } finally {
      if (id == _searchId && mounted) setState(() => _loadingSingers = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final handler = context.read<MijwizAudioHandler>();
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(widget.standalone ? 4 : 16, 16, 16, 8),
            child: Row(children: [
             if (widget.standalone)
              IconButton(
                tooltip: 'رجوع',
                icon: const BackButtonIcon(),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
             Expanded(
             child: TextField(
              controller: _controller,
              autofocus: widget.standalone,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) => _run(v.trim()),
              decoration: InputDecoration(
                hintText: 'ابحث عن فنان أو أغنية… (حتى بالعربيزي)',
                prefixIcon: Icon(MijIcons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: Icon(MijIcons.close),
                        onPressed: () {
                          _controller.clear();
                          _run('');
                        },
                      ),
              ),
             ),
             ),
            ]),
          ),
          Expanded(
            child: _query.isEmpty
                ? ListView(
                    children: [
                      const DiscoverTools(),
                      const YearsRow(),
                      if (context.watch<CatalogStore>().ready)
                        const BrowseSections()
                      else ...[
                        const SectionHeader('تصفح حسب النوع'),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: CategoryGrid(accent: t.accent),
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'نصيحة: يفهم البحث الإملاء المختلف والعربيزي، مثل "3amr diab" أو "elissa".',
                          style: TextStyle(color: t.muted, fontSize: 13),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    children: [
                      if (_singers.isNotEmpty) ...[
                        const SectionHeader('فنانون'),
                        for (final s in _singers.take(8))
                          ListTile(
                            leading: Artwork(
                                url: s.image ?? context.read<CatalogStore>().singerImage(singerId: s.id, singerName: s.name),
                                size: 48,
                                circle: true,
                                label: s.name),
                            title: Text(s.name),
                            subtitle: Text('فنان', style: TextStyle(color: t.muted, fontSize: 12)),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SingerScreen(singerId: s.id, initialName: s.name),
                            )),
                          ),
                      ],
                      if (_loadingSingers && _singers.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: LoadingView(message: 'جاري تجهيز فهرس الفنانين…'),
                        ),
                      if (_songs.isNotEmpty) ...[
                        const SectionHeader('أغانٍ'),
                        for (var i = 0; i < _songs.length; i++)
                          SongTile(song: _songs[i], onTap: () => handler.playSongMix(_songs[i])),
                      ],
                      if (!_loadingSingers && _singers.isEmpty && _songs.isEmpty)
                        EmptyView(
                          icon: MijIcons.searchOff,
                          message: 'لا توجد نتائج. جرّب اسم الفنان، فكل صفحة فنان تفتحها تضيف أغانيه إلى البحث.',
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
