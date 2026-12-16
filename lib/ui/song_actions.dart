import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../catalog/catalog_store.dart';
import '../audio/audio_handler.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../data/download_store.dart';
import 'screens/poster_screen.dart';
import 'screens/video_export_screen.dart';
import 'screens/singer_screen.dart';
import 'tag_editor.dart';
import 'widgets/artwork.dart';
import 'widgets/common.dart';

Future<void> showSongActions(BuildContext context, Song song, {String? playlistId}) async {
  if (song.isRadio) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final library = sheetContext.watch<LibraryStore>();
      final handler = sheetContext.read<MijwizAudioHandler>();
      final t = sheetContext.mij;
      final liked = library.isLiked(song.id);
      void close() => Navigator.of(sheetContext).pop();
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Artwork(url: sheetContext.read<CatalogStore>().imageForSong(song), size: 52, label: song.title),
              title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(song.singer, style: TextStyle(color: t.muted)),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(liked ? MijIcons.favorite : MijIcons.favoriteBorder,
                  color: liked ? t.accent : null),
              title: Text(liked ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة'),
              onTap: () {
                library.toggleLike(song);
                close();
              },
            ),
            Builder(builder: (_) {
              final dl = sheetContext.watch<DownloadStore>();
              if (dl.isDownloaded(song.id)) {
                return ListTile(
                  leading: Icon(MijIcons.downloadDone, color: t.accent),
                  title: const Text('حذف من التنزيلات'),
                  onTap: () {
                    dl.remove(song.id);
                    close();
                  },
                );
              }
              final p = dl.progress[song.id];
              return ListTile(
                leading: Icon(MijIcons.download),
                title: Text(dl.isQueued(song.id)
                    ? 'جاري التنزيل${p == null ? '…' : ' ${(p * 100).round()}%'}'
                    : 'تنزيل للاستماع دون إنترنت'),
                onTap: dl.isQueued(song.id)
                    ? null
                    : () {
                        dl.enqueue([song]);
                        close();
                      },
              );
            }),
            ListTile(
              leading: Icon(MijIcons.share),
              title: const Text('مشاركة'),
              onTap: () {
                close();
                shareSongText(song);
              },
            ),
            ListTile(
              leading: Icon(MijIcons.image),
              title: const Text('صورة للمشاركة (ستوري)'),
              onTap: () {
                close();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PosterScreen(song: song)));
              },
            ),
            ListTile(
              leading: Icon(MijIcons.movie),
              title: const Text('فيديو للسوشيال ميديا'),
              onTap: () {
                close();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VideoExportScreen(song: song)));
              },
            ),
            ListTile(
              leading: Icon(MijIcons.playlistPlay),
              title: const Text('تشغيل التالي'),
              onTap: () {
                handler.playNext(song);
                close();
                showMessage(context, 'ستُشغَّل بعد الأغنية الحالية');
              },
            ),
            ListTile(
              leading: Icon(MijIcons.queueMusic),
              title: const Text('إضافة إلى قائمة الانتظار'),
              onTap: () {
                handler.addToQueue(song);
                close();
                showMessage(context, 'أُضيفت إلى قائمة الانتظار');
              },
            ),
            ListTile(
              leading: Icon(MijIcons.playlistAdd),
              title: const Text('إضافة إلى قائمة تشغيل'),
              onTap: () {
                close();
                showAddToPlaylist(context, song);
              },
            ),
            ListTile(
              leading: Icon(MijIcons.sell),
              title: const Text('تعديل التصنيف (المزاج، النوع…)'),
              onTap: () {
                close();
                showSongTagEditor(context, song);
              },
            ),
            if (playlistId != null)
              ListTile(
                leading: Icon(MijIcons.removeCircleOutline),
                title: const Text('إزالة من هذه القائمة'),
                onTap: () {
                  library.removeFromPlaylist(playlistId, song.id);
                  close();
                },
              ),
            if (song.singerId != null)
              ListTile(
                leading: Icon(MijIcons.person),
                title: Text('الذهاب إلى ${song.singer.isEmpty ? 'الفنان' : song.singer}'),
                onTap: () {
                  close();
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SingerScreen(singerId: song.singerId!, initialName: song.singer),
                  ));
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
        ),
      );
    },
  );
}

Future<String?> askForName(BuildContext context, {String title = 'قائمة تشغيل جديدة', String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'اسم القائمة'),
        onSubmitted: (v) => Navigator.of(ctx).pop(v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final v = controller.text.trim();
            Navigator.of(ctx).pop(v.isEmpty ? null : v);
          },
          child: const Text('حفظ'),
        ),
      ],
    ),
  );
}

Future<void> showAddToPlaylist(BuildContext context, Song song) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final library = sheetContext.watch<LibraryStore>();
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: Icon(MijIcons.add),
              title: const Text('قائمة تشغيل جديدة'),
              onTap: () async {
                final name = await askForName(sheetContext);
                if (name == null) return;
                final p = library.createPlaylist(name);
                library.addToPlaylist(p.id, song);
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                if (context.mounted) showMessage(context, 'أُضيفت إلى "$name"');
              },
            ),
            for (final p in library.playlists)
              ListTile(
                leading: Icon(MijIcons.queueMusic),
                title: Text(p.name),
                subtitle: Text('${p.songs.length} أغنية'),
                onTap: () {
                  final added = library.addToPlaylist(p.id, song);
                  Navigator.of(sheetContext).pop();
                  showMessage(context, added ? 'أُضيفت إلى "${p.name}"' : 'الأغنية موجودة في "${p.name}"');
                },
              ),
          ],
        ),
      );
    },
  );
}
