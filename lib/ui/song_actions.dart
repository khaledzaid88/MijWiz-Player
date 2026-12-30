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
import 'edit_song.dart';
import 'nav.dart';
import 'screens/album_screen.dart';
import 'screens/singer_screen.dart';
import '../data/catalog_api.dart';
import 'tag_editor.dart';
import 'widgets/artwork.dart';
import 'widgets/common.dart';

/// [fromPlayer]: opened from the full-screen player, which closes first when
/// a page opens (so the page sits in the tab, with the mini player under it).
Future<void> showSongActions(BuildContext context, Song song, {String? playlistId, bool fromPlayer = false}) async {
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
      // As Khaled named it (his own title, singer, picture).
      final shown = library.display(song);
      final mine = LibraryStore.isMine(song.id);
      final onPhone = song.audioUrl?.startsWith('content:') == true;
      void close() => Navigator.of(sheetContext).pop();
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Artwork(url: sheetContext.read<CatalogStore>().imageForSong(shown), size: 52, label: shown.title),
              title: Text(shown.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(shown.singer, style: TextStyle(color: t.muted)),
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
            if (!onPhone) Builder(builder: (_) {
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
            if (!mine) ListTile(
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
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PosterScreen(song: shown)));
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
              leading: const Icon(Icons.edit_outlined),
              title: const Text('تعديل الاسم والمطرب والصورة'),
              subtitle: library.isEdited(song.id) ? Text('معدّلة', style: TextStyle(color: t.accent, fontSize: 12)) : null,
              onTap: () {
                close();
                showEditSong(context, song);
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
            if (!mine) ListTile(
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
            ListTile(
              leading: Icon(Icons.thumb_down_alt_outlined),
              title: Text(library.isSuppressed(song) ? 'مخفية من الاقتراحات' : 'مش عاجبتني'),
              subtitle: Text('ما تطلع بالاقتراحات والإلهام والمكسات', style: TextStyle(color: t.muted, fontSize: 12)),
              onTap: () {
                close();
                showNotForMe(context, song);
              },
            ),
            if (song.singerId != null)
              ListTile(
                leading: Icon(MijIcons.person),
                title: Text('الذهاب إلى ${song.singer.isEmpty ? 'الفنان' : song.singer}'),
                onTap: () {
                  close();
                  if (fromPlayer) Navigator.of(context).pop();
                  MijNav.open(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => SingerScreen(singerId: song.singerId!, initialName: song.singer),
                      ));
                },
              ),
            if (!song.id.startsWith('u:'))
              ListTile(
                leading: Icon(MijIcons.album),
                title: Text(song.album == null || song.album!.isEmpty ? 'الذهاب للألبوم' : 'الذهاب لـ${song.album}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () async {
                  final api = context.read<CatalogApi>();
                  close();
                  (String, String)? album;
                  try {
                    album = await api.albumOfSong(song);
                  } catch (_) {}
                  if (!context.mounted) return;
                  final found = album;
                  if (found == null) {
                    showMessage(context, 'ما لقيت ألبوم لهاي الأغنية');
                    return;
                  }
                  if (fromPlayer) Navigator.of(context).pop();
                  MijNav.open(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => AlbumScreen(albumId: found.$1, initialTitle: found.$2),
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

/// «مش عاجبتني»: hide a song (for good or 30 days) or a singer from every
/// suggestion. Lists and albums you open yourself still play them.
Future<void> showNotForMe(BuildContext context, Song song) async {
  final library = context.read<LibraryStore>();
  final singer = song.singer.split(' - ').first;
  final choice = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (library.isSuppressed(song))
          ListTile(
            leading: const Icon(Icons.undo),
            title: const Text('رجّعها للاقتراحات'),
            onTap: () => Navigator.pop(ctx, 0),
          ),
        ListTile(
          leading: const Icon(Icons.snooze),
          title: const Text('ما تقترحها لمدة 30 يوم'),
          onTap: () => Navigator.pop(ctx, 1),
        ),
        ListTile(
          leading: const Icon(Icons.block),
          title: const Text('ما تقترح هالأغنية أبداً'),
          onTap: () => Navigator.pop(ctx, 2),
        ),
        if (singer.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.person_off_outlined),
            title: Text('ما تقترح أغاني $singer'),
            onTap: () => Navigator.pop(ctx, 3),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 0:
      library.unhideSong(song.id);
      library.unhideSinger(LibraryStore.singerKey(song));
      showMessage(context, 'رجعت للاقتراحات');
    case 1:
      library.hideSong(song, forHowLong: const Duration(days: 30));
      showMessage(context, 'ما رح تطلع بالاقتراحات لمدة 30 يوم');
    case 2:
      library.hideSong(song);
      showMessage(context, 'ما رح تطلع بالاقتراحات بعد اليوم');
    case 3:
      library.hideSinger(song);
      showMessage(context, 'ما رح نقترح أغاني $singer');
  }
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
