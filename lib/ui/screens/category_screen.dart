import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../data/arabic_search.dart';
import '../../data/catalog_api.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import 'singer_screen.dart';

class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, required this.category});

  final Category category;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  late Future<List<Singer>> _future;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _future = context.read<CatalogApi>().categorySingers(widget.category.id);
  }

  void _reload() => setState(() {
        _future = context.read<CatalogApi>().categorySingers(widget.category.id, refresh: true);
      });

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return PageScaffold(
      title: widget.category.name,
      body: FutureBuilder<List<Singer>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingView();
          if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _reload);
          final all = snap.data!;
          final list = _filter.isEmpty ? all : all.where((s) => matchScore(_filter, s.name) > 0).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'ابحث عن فنان في ${widget.category.name}',
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onChanged: (v) => setState(() => _filter = v.trim()),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const EmptyView(icon: Icons.person_search_rounded, message: 'لا توجد نتائج')
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final s = list[i];
                          return ListTile(
                            leading: Artwork(
                                url: s.image ?? context.watch<CatalogStore>().singerImage(singerId: s.id, singerName: s.name),
                                size: 48,
                                circle: true,
                                label: s.name),
                            title: Text(s.name),
                            trailing: Icon(Icons.chevron_left_rounded, color: t.muted),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SingerScreen(singerId: s.id, initialName: s.name),
                            )),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
