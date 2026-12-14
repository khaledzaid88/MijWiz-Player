import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../song_actions.dart';
import 'import_screen.dart';
import 'settings_screen.dart';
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

    Widget tile({required Widget leading, required String title, required String subtitle, required VoidCallback onTap}) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: SizedBox(width: 56, height: 56, child: leading),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: TextStyle(color: t.muted, fontSize: 12.5)),
        onTap: onTap,
      );
    }

    Widget box(IconData icon, {bool filled = false}) => Container(
          decoration: BoxDecoration(
            color: filled ? t.accent : t.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: filled ? t.onAccent : t.accent, size: 28),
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
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
                ),
                PopupMenuButton<_PlaylistSort>(
                  tooltip: 'ترتيب القوائم',
                  icon: const Icon(Icons.sort_rounded),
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
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () async {
                    final name = await askForName(context);
                    if (name != null) library.createPlaylist(name);
                  },
                ),
              ],
            ),
          ),
          tile(
            leading: box(Icons.favorite_rounded, filled: true),
            title: 'الأغاني المفضلة',
            subtitle: '${library.liked.length} أغنية',
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.liked())),
          ),
          tile(
            leading: box(Icons.history_rounded),
            title: 'استمعت مؤخراً',
            subtitle: '${library.recent.length} أغنية',
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.recent())),
          ),
          Builder(builder: (context) {
            final dl = context.watch<DownloadStore>();
            return tile(
              leading: box(Icons.download_for_offline_rounded),
              title: 'التنزيلات',
              subtitle: dl.count == 0
                  ? 'استمع دون إنترنت'
                  : '${dl.count} أغنية • ${formatBytes(dl.totalBytes)}${dl.busy ? ' • جاري التنزيل' : ''}',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.downloads())),
            );
          }),
          tile(
            leading: box(Icons.playlist_add_rounded),
            title: 'استيراد قائمة',
            subtitle: 'من أنغامي، سبوتيفاي، يوتيوب وغيرها',
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportScreen())),
          ),
          if (playlists.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('قوائم التشغيل', style: TextStyle(color: t.muted, fontWeight: FontWeight.w600)),
            ),
          for (final p in playlists)
            tile(
              leading: box(Icons.queue_music_rounded),
              title: p.name,
              subtitle: '${p.songs.length} أغنية',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => SongListScreen.playlist(playlistId: p.id))),
            ),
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
