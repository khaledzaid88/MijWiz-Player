import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../catalog/catalog_store.dart';
import '../catalog/taxonomy.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import 'widgets/common.dart';

/// Lets the listener correct a song's mood, region, style and era.
Future<void> showSongTagEditor(BuildContext context, Song song) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (ctx, scroll) {
        final catalog = ctx.watch<CatalogStore>();
        final t = ctx.mij;
        final tags = catalog.tagsOfSong(song.id);
        Widget section(Dimension d) {
          final cats = editableCategories(d);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(dimensionTitle(d), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in cats)
                      FilterChip(
                        label: Text(c.nameAr),
                        selected: tags.contains(c.tag),
                        selectedColor: t.accent.withAlpha(60),
                        checkmarkColor: t.accent,
                        onSelected: (on) => catalog.setSongTag(song.id, c.tag, on),
                      ),
                  ],
                ),
              ),
            ],
          );
        }

        return ListView(
          controller: scroll,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('تصنيف "${song.title}"',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text('اختياراتك تُحفظ وتتغلب دائماً على التصنيف التلقائي.',
                  style: TextStyle(color: t.muted, fontSize: 13)),
            ),
            section(Dimension.mood),
            section(Dimension.style),
            section(Dimension.region),
            section(Dimension.era),
            const SizedBox(height: 24),
          ],
        );
      },
    ),
  );
}

/// Lets the listener set a singer's region, style and era.
Future<void> showSingerProfileEditor(BuildContext context, String singerId, String singerName) async {
  final catalog = context.read<CatalogStore>();
  final current = catalog.profileOf(singerId) ?? const SingerProfile();
  final regions = current.regions.toSet();
  final styles = current.styles.toSet();
  final eras = current.eras.toSet();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final t = ctx.mij;
        Widget section(Dimension d, Set<String> selected, String prefix) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(dimensionTitle(d), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in editableCategories(d).where((c) => c.tag.startsWith(prefix)))
                      FilterChip(
                        label: Text(c.nameAr),
                        selected: selected.contains(c.tag.substring(2)),
                        selectedColor: t.accent.withAlpha(60),
                        checkmarkColor: t.accent,
                        onSelected: (on) => setState(() {
                          final v = c.tag.substring(2);
                          on ? selected.add(v) : selected.remove(v);
                        }),
                      ),
                  ],
                ),
              ),
            ],
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('تصنيف $singerName',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text('ينطبق على كل أغاني الفنان.', style: TextStyle(color: t.muted, fontSize: 13)),
                ),
                section(Dimension.region, regions, 'r:'),
                section(Dimension.style, styles, 's:'),
                section(Dimension.era, eras, 'e:'),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('حفظ'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (saved != true) return;
  await catalog.setSingerProfile(
    singerId,
    SingerProfile(regions: regions.toList(), styles: styles.toList(), eras: eras.toList(), source: 'mine'),
  );
  if (context.mounted) showMessage(context, 'تم حفظ تصنيف $singerName');
}
