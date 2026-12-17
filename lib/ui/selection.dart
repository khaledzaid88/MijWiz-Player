import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../data/download_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import 'song_actions.dart';
import 'widgets/common.dart';

/// Adds several songs to a playlist (or a new one).
Future<void> showAddManyToPlaylist(BuildContext context, List<Song> songs) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final library = sheetContext.watch<LibraryStore>();
      int addAll(String id) => songs.where((s) => library.addToPlaylist(id, s)).length;
      return SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: Icon(MijIcons.add),
            title: const Text('قائمة تشغيل جديدة'),
            onTap: () async {
              final name = await askForName(sheetContext);
              if (name == null) return;
              final p = library.createPlaylist(name);
              final n = addAll(p.id);
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              if (context.mounted) showMessage(context, 'أُضيفت $n أغنية إلى "$name"');
            },
          ),
          for (final p in library.playlists)
            ListTile(
              leading: Icon(MijIcons.queueMusic),
              title: Text(p.name),
              subtitle: Text('${p.songs.length} أغنية'),
              onTap: () {
                final n = addAll(p.id);
                Navigator.of(sheetContext).pop();
                showMessage(context, n == 0 ? 'كلها موجودة في "${p.name}"' : 'أُضيفت $n أغنية إلى "${p.name}"');
              },
            ),
        ]),
      );
    },
  );
}

/// The bar of actions for selected songs (bottom of a list).
class SelectionBar extends StatelessWidget {
  const SelectionBar({
    super.key,
    required this.selected,
    required this.onDone,
    this.onRemove,
    this.removeLabel = 'إزالة من القائمة',
    this.showPlayNext = true,
  });

  final bool showPlayNext;

  final List<Song> selected;
  final VoidCallback onDone;
  final VoidCallback? onRemove;
  final String removeLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final handler = context.read<MijwizAudioHandler>();
    final library = context.read<LibraryStore>();
    final none = selected.isEmpty;
    Widget act(IconData icon, String label, VoidCallback? onTap) => Expanded(
          child: InkWell(
            onTap: none ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: none ? t.muted : t.text),
                const SizedBox(height: 2),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: none ? t.muted : t.text)),
              ]),
            ),
          ),
        );
    return Material(
      color: t.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Row(children: [
          act(MijIcons.playlistAdd, 'لقائمة', () => showAddManyToPlaylist(context, selected)),
          if (showPlayNext)
          act(MijIcons.queueMusic, 'التالي', () {
            for (final s in selected.reversed) {
              handler.playNext(s);
            }
            showMessage(context, '${selected.length} أغنية بعد اللي شغّالة');
            onDone();
          }),
          act(MijIcons.favoriteBorder, 'إعجاب', () {
            var n = 0;
            for (final s in selected) {
              if (!library.isLiked(s.id)) {
                library.toggleLike(s);
                n++;
              }
            }
            showMessage(context, n == 0 ? 'كلها بالمفضلة' : 'انضافت $n أغنية للمفضلة');
            onDone();
          }),
          act(MijIcons.download, 'تنزيل', () {
            final n = context.read<DownloadStore>().enqueue(selected);
            showMessage(context, n == 0 ? 'كلها منزّلة' : 'جاري تنزيل $n أغنية…');
            onDone();
          }),
          if (onRemove != null) act(MijIcons.removeCircleOutline, removeLabel, onRemove),
        ]),
      ),
    );
  }
}
