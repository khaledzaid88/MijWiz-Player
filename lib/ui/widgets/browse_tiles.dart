import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../catalog/catalog_store.dart';
import '../../catalog/taxonomy.dart';
import '../../theme/themes.dart';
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
    final t = context.mij;
    // Each theme has its own colours; a category keeps its place in the list.
    final i = allCategories.indexOf(category);
    final color = t.palette.isEmpty || i < 0 ? category.color : t.palette[i % t.palette.length];
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(t.cardRadius),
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
              PositionedDirectional(
                end: 8,
                top: 8,
                child: CustomPaint(size: const Size(22, 22), painter: _TileMark(t.id)),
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

/// A small mark from the theme's drawings in the tile's corner.
class _TileMark extends CustomPainter {
  _TileMark(this.themeId);

  final String themeId;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withAlpha(82);
    final c = size.center(Offset.zero);
    switch (themeId) {
      case 'calm':
        canvas.drawArc(Rect.fromCircle(center: c, radius: 9), -math.pi / 2, math.pi * 1.3, false, p);
        canvas.drawArc(Rect.fromCircle(center: c + const Offset(4, -3), radius: 7), math.pi * .3, math.pi * .9, false, p);
      case 'morning':
        canvas.drawCircle(c, 4.5, p);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawLine(c + Offset(7 * math.cos(a), 7 * math.sin(a)), c + Offset(10 * math.cos(a), 10 * math.sin(a)), p);
        }
      case 'nineties':
        final z = Path()..moveTo(c.dx - 11, c.dy + 4);
        for (var i = 1; i <= 4; i++) {
          z.lineTo(c.dx - 11 + i * 5.5, c.dy + (i.isOdd ? -5 : 4));
        }
        canvas.drawPath(z, p);
      case 'tarab':
        canvas.drawPath(
            Path()
              ..moveTo(c.dx, c.dy - 9)
              ..quadraticBezierTo(c.dx, c.dy, c.dx + 9, c.dy)
              ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + 9)
              ..quadraticBezierTo(c.dx, c.dy, c.dx - 9, c.dy)
              ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - 9),
            p);
      case 'andalus':
        final r = Rect.fromCenter(center: c, width: 13, height: 13);
        canvas.drawRect(r, p);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(math.pi / 4);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 13, height: 13), p);
        canvas.restore();
      case 'dusk':
        canvas.drawArc(Rect.fromCircle(center: c + const Offset(0, 4), radius: 8), math.pi, math.pi, false, p);
        canvas.drawLine(c + const Offset(-8, 8), c + const Offset(8, 8), p);
      case 'oud':
        canvas.drawCircle(c, 8, p);
        canvas.drawCircle(c, 4, p);
      default:
        canvas.drawPath(
            Path()
              ..moveTo(c.dx - 10, c.dy)
              ..cubicTo(c.dx - 6, c.dy - 7, c.dx - 2, c.dy - 7, c.dx, c.dy)
              ..cubicTo(c.dx + 2, c.dy + 7, c.dx + 6, c.dy + 7, c.dx + 10, c.dy),
            p);
    }
  }

  @override
  bool shouldRepaint(covariant _TileMark old) => old.themeId != themeId;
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

/// One «تصفّح» section: mood, dialect, era and style behind small tabs.
class BrowseTabs extends StatefulWidget {
  const BrowseTabs({super.key});

  @override
  State<BrowseTabs> createState() => _BrowseTabsState();
}

class _BrowseTabsState extends State<BrowseTabs> {
  static const _tabs = <(Dimension, String)>[
    (Dimension.mood, 'المزاج'),
    (Dimension.region, 'اللهجة'),
    (Dimension.era, 'الزمن'),
    (Dimension.style, 'النوع'),
  ];
  Dimension _dim = Dimension.mood;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final (d, label) in _tabs)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: _dim == d,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _dim = d),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      CategoryRow(key: ValueKey(_dim), dimension: _dim),
    ]);
  }
}
