import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/catalog_api.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/common.dart';
import 'album_screen.dart';
import 'singer_screen.dart';

/// «السنوات»: the albums released each year, newest first, like the site.
class YearsScreen extends StatefulWidget {
  const YearsScreen({super.key, this.year});

  /// The year to open on (this year when null).
  final int? year;

  @override
  State<YearsScreen> createState() => _YearsScreenState();
}

class _YearsScreenState extends State<YearsScreen> {
  List<int> _years = const [];
  late int _year = widget.year ?? DateTime.now().year;
  Future<List<Album>>? _albums;

  @override
  void initState() {
    super.initState();
    final api = context.read<CatalogApi>();
    _albums = api.albumsOfYear(_year);
    api.albumYears().then((y) {
      if (!mounted) return;
      setState(() => _years = y);
      // Early in January this year may have no list yet: open the latest one.
      if (!y.contains(_year) && y.isNotEmpty && widget.year == null) _pick(y.first);
    });
  }

  void _pick(int year) {
    setState(() {
      _year = year;
      _albums = context.read<CatalogApi>().albumsOfYear(year);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return PageScaffold(
      title: 'ألبومات $_year',
      body: Column(children: [
        SizedBox(
          height: 48,
          child: _years.isEmpty
              ? const SizedBox.shrink()
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  itemCount: _years.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ChoiceChip(
                    label: Text('${_years[i]}'),
                    selected: _years[i] == _year,
                    showCheckmark: false,
                    onSelected: (_) => _pick(_years[i]),
                  ),
                ),
        ),
        Expanded(
          child: FutureBuilder<List<Album>>(
            key: ValueKey(_year),
            future: _albums,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final albums = snap.data ?? const <Album>[];
              if (snap.hasError || albums.isEmpty) {
                return EmptyView(
                  icon: Icons.album_outlined,
                  message: snap.hasError ? 'ما قدرنا نجيب ألبومات $_year. جرّب كمان شوي' : 'ما في ألبومات لسنة $_year',
                );
              }
              return LayoutBuilder(builder: (context, c) {
                final cols = (c.maxWidth / 140).floor().clamp(2, 6);
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 12,
                    mainAxisExtent: 180,
                  ),
                  itemCount: albums.length + 1,
                  itemBuilder: (context, i) {
                    if (i == albums.length) {
                      return Center(
                        child: Text('${albums.length} ألبوم', style: TextStyle(color: t.muted, fontSize: 12)),
                      );
                    }
                    final a = albums[i];
                    return Center(
                      child: AlbumCard(
                        album: a,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AlbumScreen(albumId: a.id, initialTitle: a.title),
                        )),
                      ),
                    );
                  },
                );
              });
            },
          ),
        ),
      ]),
    );
  }
}

/// A row of recent years (and «كل السنوات») for the discovery page.
class YearsRow extends StatelessWidget {
  const YearsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final now = DateTime.now().year;
    final years = [for (var y = now; y > now - 8; y--) y];
    void open(int? y) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => YearsScreen(year: y)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader('ألبومات حسب السنة', actionLabel: 'كل السنوات', onAction: () => open(null)),
      SizedBox(
        height: 64,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: years.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => Material(
            color: i == 0 ? t.accent : t.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => open(years[i]),
              child: SizedBox(
                width: 96,
                child: Center(
                  child: Text('${years[i]}',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: i == 0 ? Colors.black : t.text)),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
