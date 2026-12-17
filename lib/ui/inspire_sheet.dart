import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../catalog/catalog_store.dart';
import '../catalog/taxonomy.dart';
import '../data/models.dart';
import '../theme/mij_icons.dart';
import '../theme/themes.dart';

/// «إلهام»: replace what comes after the playing song with a list it
/// inspires — the same mood, more of the singer, or one of its categories.
Future<void> showInspireSheet(BuildContext context, MijwizAudioHandler handler, Song song) async {
  final messenger = ScaffoldMessenger.of(context);
  final tags = context.read<CatalogStore>().tagsOfSong(song);
  final choice = await showModalBottomSheet<(InspireMode, String?, String)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final t = ctx.mij;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(MijIcons.autoAwesome, color: t.accent),
                const SizedBox(width: 8),
                const Text('إلهام', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 4),
              Text('قائمة جديدة مستوحاة من «${song.title}». الأغنية الحالية تكمل، وكل ما بعدها يتبدّل.',
                  style: TextStyle(color: t.muted, fontSize: 13)),
              const SizedBox(height: 12),
              _Option(
                icon: MijIcons.autoAwesome,
                title: 'أغانٍ بنفس الجو',
                sub: 'مزيج من مطربين مختلفين، بنفس المزاج والنوع',
                onTap: () => Navigator.pop(ctx, (InspireMode.mix, null, 'أغانٍ تشبه «${song.title}»')),
              ),
              if (song.singer.isNotEmpty)
                _Option(
                  icon: MijIcons.micExternalOn,
                  title: 'أكثر من ${song.singer.split(' - ').first}',
                  sub: 'مفضّلاتك منه أولاً، ثم الأشهر',
                  onTap: () => Navigator.pop(ctx, (InspireMode.singer, null, 'أغانٍ أكثر من ${song.singer}')),
                ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('أو قائمة من طابع واحد:', style: TextStyle(color: t.muted, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in tags)
                      ActionChip(
                        avatar: Icon(c.icon, size: 18, color: c.color),
                        label: Text(c.nameAr),
                        onPressed: () => Navigator.pop(ctx, (InspireMode.tag, c.tag, '«${c.nameAr}» بروح «${song.title}»')),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
  if (choice == null) return;
  final (mode, tag, label) = choice;
  final n = await handler.inspire(mode: mode, tag: tag);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(n > 0 ? 'إلهام: $label • $n أغنية' : 'ما لقينا أغاني كافية لهذا الاختيار'),
    duration: const Duration(seconds: 10),
    action: n > 0 ? SnackBarAction(label: 'تراجع', onPressed: handler.undoInspire) : null,
  ));
}

class _Option extends StatelessWidget {
  const _Option({required this.icon, required this.title, required this.sub, required this.onTap});

  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.cardRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(t.cardRadius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(t.buttonRadius)),
                child: Icon(icon, color: t.onAccent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text(sub, style: TextStyle(color: t.muted, fontSize: 12)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
