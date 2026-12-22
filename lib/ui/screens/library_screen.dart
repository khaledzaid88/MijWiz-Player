import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../song_actions.dart';
import '../widgets/common.dart';
import '../widgets/pinned_grid.dart';
import 'import_screen.dart';
import 'settings_screen.dart';
import 'my_songs_screen.dart';
import 'song_list_screen.dart';

enum _PlaylistSort { recent, alphabetical, size }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _PlaylistSort _sort = _PlaylistSort.recent;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final t = context.mij;
    final playlists = List<Playlist>.of(library.playlists);
    switch (_sort) {
      case _PlaylistSort.recent:
        playlists.sort((a, b) => b.created.compareTo(a.created));
        break;
      case _PlaylistSort.alphabetical:
        playlists.sort((a, b) => a.name.compareTo(b.name));
        break;
      case _PlaylistSort.size:
        playlists.sort((a, b) => b.songs.length.compareTo(a.songs.length));
        break;
    }

    void pin(String kind, String id, String title) {
      final was = library.isPinned(kind, id);
      if (!library.togglePin(kind, id, title)) {
        showMessage(context, 'في ${LibraryStore.maxPins} مثبّتين. شيل واحد أول (ضغطة مطوّلة عليه)');
      } else {
        showMessage(context, was ? 'انشال التثبيت' : 'تثبّتت فوق');
      }
    }

    Widget tile(
        {required Widget leading,
        required String title,
        required String subtitle,
        required VoidCallback onTap,
        VoidCallback? onLongPress,
        bool pinned = false}) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: SizedBox(width: 56, height: 56, child: leading),
        title: Row(children: [
          Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (pinned) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.push_pin, size: 14, color: t.accent)),
        ]),
        subtitle: Text(subtitle, style: TextStyle(color: t.muted, fontSize: 12.5)),
        onTap: onTap,
        onLongPress: onLongPress,
      );
    }

    Widget box(IconData icon, {bool filled = false}) => Container(
          decoration: BoxDecoration(
            color: filled ? t.accent : t.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: filled ? t.onAccent : t.accent, size: 28),
        );

    Widget playlistTile(Playlist p) => tile(
          leading: box(MijIcons.queueMusic),
          title: p.name,
          subtitle: '${p.songs.length} أغنية${library.isExcluded(p.id) ? ' · خارج ذوقك' : ''}',
          pinned: library.isPinned('playlist', p.id),
          onLongPress: () => pin('playlist', p.id, p.name),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => SongListScreen.playlist(playlistId: p.id))),
        );

    return SafeArea(
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text('مكتبتك', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                ),
                IconButton(
                  tooltip: 'الإعدادات',
                  icon: Icon(MijIcons.settings),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
                ),
                PopupMenuButton<_PlaylistSort>(
                  tooltip: 'ترتيب القوائم',
                  icon: Icon(MijIcons.sort),
                  initialValue: _sort,
                  onSelected: (s) => setState(() => _sort = s),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: _PlaylistSort.recent, child: Text('الأحدث')),
                    PopupMenuItem(value: _PlaylistSort.alphabetical, child: Text('أبجدي')),
                    PopupMenuItem(value: _PlaylistSort.size, child: Text('الأكثر أغانٍ')),
                  ],
                ),
                IconButton(
                  tooltip: 'قائمة جديدة',
                  icon: Icon(MijIcons.add),
                  onPressed: () async {
                    final name = await askForName(context);
                    if (name != null) library.createPlaylist(name);
                  },
                ),
              ],
            ),
          ),
          const PinnedGrid(),
          tile(
            leading: box(MijIcons.favorite, filled: true),
            title: 'الأغاني المفضلة',
            subtitle: '${library.liked.length} أغنية',
            pinned: library.isPinned('liked', 'liked'),
            onLongPress: () => pin('liked', 'liked', 'الأغاني المفضلة'),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.liked())),
          ),
          tile(
            leading: box(Icons.library_music_outlined),
            title: 'أغانيي',
            subtitle: library.mySongs.isEmpty ? 'أغاني من تلفونك أو من رابط' : '${library.mySongs.length} أغنية',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MySongsScreen())),
          ),
          tile(
            leading: box(MijIcons.history),
            title: 'استمعت مؤخراً',
            subtitle: '${library.recent.length} أغنية',
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.recent())),
          ),
          Builder(builder: (context) {
            final dl = context.watch<DownloadStore>();
            return tile(
              leading: box(MijIcons.downloadForOffline),
              title: 'التنزيلات',
              pinned: library.isPinned('downloads', 'downloads'),
              onLongPress: () => pin('downloads', 'downloads', 'التنزيلات'),
              subtitle: dl.count == 0
                  ? 'استمع دون إنترنت'
                  : '${dl.count} أغنية • ${formatBytes(dl.totalBytes)}${dl.busy ? ' • جاري التنزيل' : ''}',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.downloads())),
            );
          }),
          tile(
            leading: box(MijIcons.playlistAdd),
            title: 'استيراد قائمة',
            subtitle: 'من أنغامي، سبوتيفاي، يوتيوب وغيرها',
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportScreen())),
          ),
          if (playlists.isNotEmpty || library.folders.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
              child: Row(children: [
                Expanded(child: Text('قوائم التشغيل', style: TextStyle(color: t.muted, fontWeight: FontWeight.w600))),
                TextButton.icon(
                  onPressed: () async {
                    final name = await askForName(context, title: 'مجلد جديد');
                    if (name != null && name.trim().isNotEmpty) library.createFolder(name.trim());
                  },
                  icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                  label: const Text('مجلد'),
                ),
              ]),
            ),
          for (final f in library.folders)
            Builder(builder: (context) {
              final inside = [
                for (final p in playlists)
                  if ((f['p'] as List? ?? const []).contains(p.id)) p
              ];
              return ExpansionTile(
                key: PageStorageKey('folder-${f['id']}'),
                leading: Icon(Icons.folder, color: t.accent, size: 30),
                title: Text('${f['n']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${inside.length} قائمة', style: TextStyle(color: t.muted, fontSize: 12.5)),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'rename') {
                      final name = await askForName(context, title: 'إعادة تسمية', initial: '${f['n']}');
                      if (name != null && name.trim().isNotEmpty) library.renameFolder('${f['id']}', name.trim());
                    } else if (v == 'delete') {
                      library.deleteFolder('${f['id']}');
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
                    PopupMenuItem(value: 'delete', child: Text('حذف المجلد (القوائم بتضل)')),
                  ],
                ),
                childrenPadding: const EdgeInsetsDirectional.only(start: 16),
                children: [
                  if (inside.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text('من قائمة أي قائمة تشغيل: «نقل إلى مجلد»', style: TextStyle(color: t.muted)),
                    ),
                  for (final p in inside) playlistTile(p),
                ],
              );
            }),
          for (final p in playlists)
            if (library.folderOf(p.id) == null) playlistTile(p),
          if (playlists.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'أنشئ قائمة تشغيل بالضغط على + في الأعلى، أو من خيارات أي أغنية.',
                textAlign: TextAlign.center,
                style: TextStyle(color: t.muted),
              ),
            ),
        ],
      ),
    );
  }
}
