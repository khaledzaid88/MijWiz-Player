import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../screens/tag_screen.dart';
import 'common.dart';

void openCategory(BuildContext context, TagCategory c) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TagScreen(category: c)));
}

/// A coloured Spotify-style tile.
class CategoryTile extends StatelessWidget {
  const CategoryTile({super.key, required this.category, this.width, this.height = 84});

  final TagCategory category;
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: category.color,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openCategory(context, category),
          child: Stack(
            children: [
              PositionedDirectional(
                end: -10,
                bottom: -12,
                child: Transform.rotate(
                  angle: -0.35,
                  child: Icon(category.icon, size: 64, color: Colors.white.withAlpha(60)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  category.nameAr,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16, height: 1.3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// All browse sections: mood, region, style, era and charts.
class BrowseSections extends StatelessWidget {
  const BrowseSections({super.key, this.dimensions = const [
    Dimension.chart,
    Dimension.mood,
    Dimension.region,
    Dimension.style,
    Dimension.era,
  ]});

  final List<Dimension> dimensions;

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogStore>();
    final children = <Widget>[];
    for (final d in dimensions) {
      final cats = allCategories
          .where((c) => c.dimension == d && (!catalog.ready || catalog.countFor(c.tag) > 0))
          .toList();
      if (cats.isEmpty) continue;
      children.add(SectionHeader(dimensionTitle(d)));
      children.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.1,
          children: [for (final c in cats) CategoryTile(category: c)],
        ),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

/// A horizontal row of tiles (used on the home screen).
class CategoryRow extends StatelessWidget {
  const CategoryRow({super.key, required this.dimension});

  final Dimension dimension;

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogStore>();
    final cats = allCategories
        .where((c) => c.dimension == dimension && (!catalog.ready || catalog.countFor(c.tag) > 0))
        .toList();
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) => CategoryTile(category: cats[i], width: 150),
      ),
    );
  }
}
